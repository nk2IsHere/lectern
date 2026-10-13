import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart' show InputEvent;

import 'input_map.dart';
import 'run_trace.dart';
import 'session.dart';
import 'viewport.dart';

/// Real-time mode: the game session at wall-clock time in a window, with
/// player input, the overlay and the latest events as a debug strip.
class PlayerApp extends StatefulWidget {
  const PlayerApp(this.session, {super.key, this.until, this.log});
  final Session session;
  final double? until;
  final void Function(String)? log;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

/// The macOS runner's pointer warp (MainFlutterWindow.swift).
const _cursorChannel = MethodChannel('mcsm/cursor');

class _PlayerAppState extends State<PlayerApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  /// The frame dt is real elapsed time (the exe's QPC), not the Ticker's
  /// frame timestamps, which fall behind real time when frames are slow.
  final _clock = Stopwatch()..start();
  int? _lastUs;
  Camera? _camera;
  bool _busy = false;
  bool _reported = false;

  /// The run's diagnosis record (trace.jsonl + events.jsonl).
  late final RunTrace? _trace = RunTrace.open(log: widget.log);

  /// The debug event list (F3).
  bool _showLog = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    WidgetsBinding.instance.addObserver(this);
    final g = widget.session.game;
    {
      widget.session.showCursor = true;
      final state = WidgetsBinding.instance.lifecycleState;
      _windowFocused = state == null || state == AppLifecycleState.resumed;
      // A scripted run plays as a focused window whatever the desktop's
      // focus (as capture runs do): the input gate would drop its events.
      g.focused = _windowFocused || widget.session.script != null;
      // Lua moved the cursor (CursorSetPos, the reticle's re-centring every
      // frame): as the exe's SetCursorPos, the OS pointer is warped there
      // while the window has focus, so it never pins at the window edge.
      // Unfocused, the drawn cursor jumps and follows the pointer from
      // there.
      g.onCursorSet = (x, y) {
        if (_windowFocused && _size != Size.zero) {
          final at = viewPoint(x, y, viewport169(_size));
          _cursorChannel.invokeMethod('warp', [at.dx, at.dy]);
          _trace?.note({
            'warp': [x, y],
            'view': [at.dx, at.dy],
          });
          _point = (x, y);
          _offset = (0, 0);
          return;
        }
        final p = _point;
        if (p != null) _offset = (x - p.$1, y - p.$2);
      };
    }
  }

  /// The input gate follows the window's focus (REPORT-input headline 8).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _windowFocused = state == AppLifecycleState.resumed;
    widget.session.game.focused =
        _windowFocused || widget.session.script != null;
  }

  /// The window has focus (the pointer warp needs it; scripted runs pass
  /// the input gate regardless).
  bool _windowFocused = true;

  // --- Input: Flutter events → the exe's engine events (REPORT-input Q2) ---
  Size _size = Size.zero;
  final _buttons = ButtonTracker();

  /// The pointer in the render area, and the virtual cursor's offset from it.
  (double, double)? _point;
  (double, double) _offset = (0, 0);

  (double, double)? _cursorAt(Offset p) {
    final q = renderAreaPoint(p, viewport169(_size));
    if (q == null) return null;
    _point = q;
    final x = (q.$1 + _offset.$1).clamp(0.0, 1.0);
    final y = (q.$2 + _offset.$2).clamp(0.0, 1.0);
    widget.session.game.hostCursor = (x: x, y: y);
    return (x, y);
  }

  void _pointer(PointerEvent e) {
    final g = widget.session.game;
    final at = _cursorAt(e.localPosition);
    // Button state follows every event (held VKs too); events are posted
    // only inside the render area.
    final changes = e is PointerDownEvent || e is PointerUpEvent
        ? _buttons.update(e.buttons)
        : const <({int code, int type})>[];
    for (final c in changes) {
      final vk = vkOfButton(c.code);
      c.type == 0 ? g.keysDown.add(vk) : g.keysDown.remove(vk);
    }
    if (at == null) return;
    final (x, y) = at;
    if (e is PointerMoveEvent || e is PointerHoverEvent) {
      g.post(InputEvent(0x310, 0, x: x, y: y));
    }
    if (e is PointerScrollEvent) {
      final code = wheelCode(e.scrollDelta.dy);
      if (code != null) {
        g.post(InputEvent(code, 1, x: x, y: y, agent: g.pick(x, y)));
      }
    }
    for (final c in changes) {
      g.post(InputEvent(c.code, c.type, x: x, y: y, agent: g.pick(x, y)));
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final g = widget.session.game;
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.f3) {
      setState(() => _showLog = !_showLog);
      return KeyEventResult.handled;
    }
    final vk = vkOf(e.logicalKey);
    _trace?.note({
      'key': e.logicalKey.keyLabel,
      'vk': vk,
      'kind': e.runtimeType.toString(),
    });
    if (vk == null) return KeyEventResult.ignored;
    // Auto-repeat is dropped (0x9f1b72).
    if (e is KeyDownEvent) {
      g.keysDown.add(vk);
      g.post(InputEvent(vk, 0));
    } else if (e is KeyUpEvent) {
      g.keysDown.remove(vk);
      g.post(InputEvent(vk, 1));
    }
    return KeyEventResult.handled;
  }

  /// Wall-clock gaps between ticks (ms): the UI isolate's frame times.
  final _gaps = <double>[];

  Future<void> _tick(Duration now) async {
    if (_busy) return;
    final s = widget.session;
    final us = _clock.elapsedMicroseconds;
    final last = _lastUs;
    _lastUs = us;
    if (last != null) _gaps.add((us - last) / 1000);
    final wall = frameDt(last == null ? 0 : (us - last) / 1e6);
    // The exe's frame dt from the wall clock (0x5ab110); the audio follows
    // the game, never the other way round (REPORT-engine).
    final audible = s.audioTime;
    final dt = wall;
    final until = widget.until;
    if (s.finished || (until != null && s.runtime.time >= until)) {
      if (!_reported) {
        _reported = true;
        widget.log?.call(
          'stopped at ${s.runtime.time.toStringAsFixed(2)} s runtime; '
          'audio consumed ${s.output?.consumed().toStringAsFixed(2) ?? '-'} s; '
          '${s.runtime.log.lines.where((l) => l['type'] == 'warning').length} warnings',
        );
        if (_gaps.isNotEmpty) {
          final g = [..._gaps]..sort();
          String pct(double p) =>
              g[((g.length - 1) * p).round()].toStringAsFixed(1);
          widget.log?.call(
            'frame gaps: ${g.length} frames, median ${pct(0.5)} ms, p95 ${pct(0.95)} ms, '
            'max ${g.last.toStringAsFixed(1)} ms, >40 ms: ${g.where((x) => x > 40).length}',
          );
        }
        if (s.look?.shadows case final sh? when sh.timedFrames > 0) {
          widget.log?.call(
            'shadow pass CPU per frame: '
            '${(sh.timedUs / sh.timedFrames / 1000).toStringAsFixed(2)} ms '
            '(${sh.casters} casters)',
          );
        }
        if (s.look case final l? when l.timedFrames > 0) {
          widget.log?.call(
            'look update per frame (refresh, lights, solve, apply): '
            '${[for (final t in l.timing) (t / l.timedFrames / 1000).toStringAsFixed(2)].join(' / ')} ms',
          );
        }
      }
      return;
    }
    _busy = true;
    await s.step(dt);
    _trace?.tick(
      g: s.game,
      wall: wall,
      dt: dt,
      audible: audible,
      windowFocused: _windowFocused,
      window: (_size.width, _size.height),
    );
    final camera = s.apply();
    _busy = false;
    // A held frame (RenderDelay) is not presented: no repaint, so the
    // previous frame stays on screen as in the exe.
    if (!s.presenting) return;
    _camera = camera;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _trace?.close(widget.session.game);
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final recent = s.runtime.log.lines.reversed
        .where((l) => l['type'] != 'sound')
        .take(8)
        .map(
          (l) =>
              '${(l['t'] as double).toStringAsFixed(2)} ${l['type']} '
              '${l['text'] ?? l['name'] ?? l['file'] ?? ''}',
        )
        .toList();
    final scene = Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _ScenePainter(
                s.scene,
                _camera,
                beforeRender: s.beforeRender,
                onSize: s.setScreen,
                afterRender: s.drawOverlay,
              ),
            ),
          ),
          if (_showLog)
            Positioned(
              left: 8,
              bottom: 8,
              child: Text(
                recent.join('\n'),
                style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12),
              ),
            ),
        ],
      ),
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.none,
        onExit: (_) => s.game.post(InputEvent(0x310, 1)),
        child: Listener(
          onPointerDown: _pointer,
          onPointerUp: _pointer,
          onPointerMove: _pointer,
          onPointerHover: _pointer,
          onPointerSignal: _pointer,
          child: LayoutBuilder(
            builder: (context, c) {
              _size = c.biggest;
              return scene;
            },
          ),
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(
    this.scene,
    this.camera, {
    this.beforeRender,
    this.onSize,
    this.afterRender,
  });
  final Scene scene;
  final Camera? camera;

  /// Runs after this frame's scene tick and before its render (the look's
  /// per-caster shadow maps).
  final void Function()? beforeRender;

  /// The paint size in pixels, each frame (the receivers' sRandomLookup scale).
  final void Function(double width, double height)? onSize;

  /// Draws over the rendered scene in its viewport (the UI overlay).
  final void Function(Canvas canvas, Rect viewport)? afterRender;

  @override
  void paint(Canvas canvas, Size size) {
    final c = camera;
    if (c == null) return;
    // Tick first so the shadow maps see this frame's transforms and joints;
    // render then skips its own tick.
    scene.update(1 / 60);
    final ratio =
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    // S1's forced 16:9 viewport, with black bars around it.
    final vp = viewport169(size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );
    onSize?.call(vp.width * ratio, vp.height * ratio);
    beforeRender?.call();
    scene.render(c, canvas, viewport: vp);
    afterRender?.call(canvas, vp);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

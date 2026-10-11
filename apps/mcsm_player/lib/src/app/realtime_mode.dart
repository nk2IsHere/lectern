import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import 'session.dart';
import 'viewport.dart';

/// Real-time mode: the D1 target at wall-clock time in a window, with the
/// latest events (choices, lines, cuts) as a debug overlay.
class PlayerApp extends StatefulWidget {
  const PlayerApp(this.session, {super.key, this.until, this.log});
  final Session session;
  final double? until;
  final void Function(String)? log;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

class _PlayerAppState extends State<PlayerApp>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  Camera? _camera;
  bool _busy = false;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  /// Wall-clock gaps between ticks (ms): the UI isolate's frame times.
  final _gaps = <double>[];

  Future<void> _tick(Duration now) async {
    if (_busy) return;
    final s = widget.session;
    if (_last != Duration.zero) _gaps.add((now - _last).inMicroseconds / 1000);
    final wall = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _last = now;
    // With audio the runtime follows the audible time; it never runs back.
    final audible = s.audioTime;
    final dt = audible == null
        ? wall
        : (audible - s.runtime.time).clamp(0.0, 0.1).toDouble();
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
    return Directionality(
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

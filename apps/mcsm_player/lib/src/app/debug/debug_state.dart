// The debug panel's model: pause, step and speed
// over the exe's frame dt, per-frame timings folded into graph groups, and
// the tracer's ring of log lines.
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import 'profiler.dart';

/// A player key while the game has the keyboard: P toggles pause, [ steps
/// one frame (while paused), 1–8 set the speed to n×. No S1 input map binds
/// them.
class PlayerKey {
  const PlayerKey.pause() : speed = null, step = false;
  const PlayerKey.step() : speed = null, step = true;
  const PlayerKey.speed(double this.speed) : step = false;

  /// The speed to set, or null for pause or step.
  final double? speed;
  final bool step;

  @override
  bool operator ==(Object other) =>
      other is PlayerKey && other.speed == speed && other.step == step;

  @override
  int get hashCode => Object.hash(speed, step);
}

PlayerKey? playerKeyOf(LogicalKeyboardKey key, {bool panelOpen = true}) {
  if (key == LogicalKeyboardKey.keyP) return const PlayerKey.pause();
  if (key == LogicalKeyboardKey.bracketLeft) return const PlayerKey.step();
  const digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
  ];
  // The speed keys only while the panel is open, so a finger slipping from
  // W/A/S/D onto a digit can't change speed in play; with the panel closed
  // digits go to the game, which binds none (as the exe).
  final i = panelOpen ? digits.indexOf(key) : -1;
  return i < 0 ? null : PlayerKey.speed(i + 1.0);
}

/// The player's function keys, handled even while a panel field has the
/// keyboard (no S1 input map binds them: Debug.imap and UI.imap bind F1/F2,
/// which the player takes over): F1 the panel, F5 a debug save, F6 the
/// frame recorder, F7 the review of the last frames, F12 a dump.
enum DebugKey { panel, save, recordFrames, review, dump }

DebugKey? debugKeyOf(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.f1 => DebugKey.panel,
  LogicalKeyboardKey.f5 => DebugKey.save,
  LogicalKeyboardKey.f6 => DebugKey.recordFrames,
  LogicalKeyboardKey.f7 => DebugKey.review,
  LogicalKeyboardKey.f12 => DebugKey.dump,
  _ => null,
};

/// The frame graph's stacked groups, bottom to top: the game's phases (on
/// the sim isolate in real time), then the UI isolate's tick, its paint,
/// pipeline builds and the time no section accounts for.
enum FrameGroup {
  input('input'),
  scenes('scenes'),
  scripts('scripts'),
  chores('chores'),
  gameOther('game other'),
  audio('audio'),

  /// The slice's lazy loads (`load.chore`, `load.clip`, …; taken out of the
  /// game phase they ran in) and a 3D scene host's load at a switch.
  load('loads'),

  /// The UI isolate waiting for the sim's frame.
  simWait('sim wait'),
  particles('particles'),
  binding('binding'),
  look('look'),

  /// The UI tick's time outside its timed sections (applying the frame,
  /// syncing the hosts, the run trace).
  uiOther('ui other'),
  sceneUpdate('scene update'),
  shadows('shadows'),

  /// `paint.sceneRender` without the glow pass.
  sceneRender('scene render'),
  glow('glow'),

  /// The UI scenes (their state in the tick, `ui.apply`, and their paint),
  /// the overlay, and the debug panel's build and this graph's paint.
  overlay('overlay'),

  /// First-use pipeline builds (`load.pipe.build`, `load.pipe.draw`: taken
  /// out of the paint pass they stalled) and a host's warm-up frame
  /// (`load.prewarm`).
  pipelines('pipelines'),

  /// The UI isolate held outside every timed section ([LoopMonitor]): a GC
  /// pause of the isolate group, Flutter's own build and layout (the panel's
  /// rebuilds), timers, port messages, or the OS not running the thread.
  /// The rest of a frame's gap past its bars is idle: waiting for the sim,
  /// the display's next refresh or the GPU.
  unaccounted('unaccounted');

  const FrameGroup(this.label);
  final String label;
}

/// A game phase (`GameSession.onPhase`) → its group.
FrameGroup groupOf(String phase) => switch (phase) {
  'game:input' || 'game:flush1' || 'game:flush2' => FrameGroup.input,
  'game:scenes' || 'game:agentSetup' || 'game:triggers' => FrameGroup.scenes,
  'game:scripts' || 'game:flush3' || 'game:flush4' => FrameGroup.scripts,
  'game:chores' || 'game:apply' || 'game:controllers' => FrameGroup.chores,
  _ => FrameGroup.gameOther,
};

/// One frame's time per group (ms), its raster time, its wall gap to the
/// next frame and the timed sections it was made of (the graph's hover).
class FrameSample {
  /// Per group, by [FrameGroup.index] (0: none).
  final ms = Float64List(FrameGroup.values.length);
  double raster = 0;
  double dt = 0;

  /// The wall time to the next frame's tick (ms; 0 until it starts).
  double gap = 0;

  /// The UI tick's wall time (ms).
  double tick = 0;

  /// Every section as reported, in order: its name and ms at the same
  /// place, [sectionCount] of them (perf: a record per section a frame).
  final sectionNames = KeptList<String>();
  var sectionMs = Float64List(64);
  int get sectionCount => sectionNames.length;

  double _uiTimed = 0, _pipePending = 0;

  /// The sample for another frame (DebugState reuses the one its history
  /// drops).
  void reset() {
    ms.fillRange(0, ms.length, 0);
    raster = dt = gap = tick = 0;
    sectionNames.clear();
    _uiTimed = _pipePending = 0;
  }

  void _put(FrameGroup g, double v) => ms[g.index] += v;

  /// A paint pass or warm-up that may hold pipeline builds: those already
  /// went to [FrameGroup.pipelines].
  double _lessPipes(double v) {
    final p = _pipePending < v ? _pipePending : v;
    _pipePending = 0;
    return v - p;
  }

  void add(String section, double v) {
    final n = sectionNames.length;
    if (n == sectionMs.length) {
      sectionMs = Float64List(n * 2)..setRange(0, n, sectionMs);
    }
    sectionMs[n] = v;
    sectionNames.add(section);
    switch (section) {
      case 'sim.wait':
        _put(FrameGroup.simWait, v);
        _uiTimed += v;
      case 'particles' || 'binding' || 'look':
        _put(FrameGroup.values.byName(section), v);
        _uiTimed += v;
      case 'worldText':
        // The world texts' binding.
        _put(FrameGroup.binding, v);
        _uiTimed += v;
      case 'ui.apply':
        // The UI scenes' state, in the tick.
        _put(FrameGroup.overlay, v);
        _uiTimed += v;
      case 'bridge' || 'audio.preload':
        _put(FrameGroup.audio, v);
      case 'sim.extract':
        _put(FrameGroup.gameOther, v);
      case 'load.prewarm':
        _put(FrameGroup.pipelines, _lessPipes(v));
        _uiTimed += v;
      case 'load.host' || 'load.warm':
        _put(FrameGroup.load, v);
        _uiTimed += v;
      case 'paint.sceneUpdate':
        _put(FrameGroup.sceneUpdate, _lessPipes(v));
      case 'paint.shadows':
        _put(FrameGroup.shadows, _lessPipes(v));
      case 'paint.sceneRender':
        _put(FrameGroup.sceneRender, _lessPipes(v));
      case 'r.TtGlow':
        // Encoded inside paint.sceneRender.
        _put(FrameGroup.glow, v);
        _put(FrameGroup.sceneRender, -v);
      case 'paint.overlay':
        _put(FrameGroup.overlay, _lessPipes(v));
      case 'panel.graph' || 'panel.build':
        // This graph's paint and the panel's build (their layout and paint
        // are Flutter's: unaccounted).
        _put(FrameGroup.overlay, v);
      case _ when section.startsWith('load.pipe'):
        _put(FrameGroup.pipelines, v);
        _pipePending += v;
      case _ when section.startsWith('phase.loads.'):
        // The sim's loads inside a game phase: shown as loads.
        _put(groupOf('game:${section.substring(12)}'), -v);
      case _ when section.startsWith('load.'):
        _put(FrameGroup.load, v);
      case _ when section.startsWith('game:'):
        _put(groupOf(section), v);
      // The rest are parts of time counted above (look.*, shadows.*, r.*,
      // sim.tick: the sum of the game phases) or not times (draws.*,
      // count.*, paced.*): the hover lists them.
    }
  }

  /// Closes the frame once the next one starts: [gap] its wall time,
  /// [untimed] the time the event loop was held outside our timed work
  /// ([LoopMonitor]); [inline] when the game ran on the UI isolate (its
  /// phases are inside the tick).
  void finish({
    required double gap,
    required double untimed,
    bool inline = false,
  }) {
    this.gap = gap;
    var timed = _uiTimed;
    if (inline) {
      for (final g in FrameGroup.values) {
        if (g.index <= FrameGroup.load.index) timed += ms[g.index];
      }
    }
    if (tick > timed) _put(FrameGroup.uiOther, tick - timed);
    final u = untimed < gap ? untimed : gap;
    if (u > 0) _put(FrameGroup.unaccounted, u);
  }

  double get total {
    var sum = 0.0;
    for (var i = 0; i < ms.length; i++) {
      sum += ms[i];
    }
    return sum + raster;
  }
}

class TraceLine {
  TraceLine(this.t, this.kind, this.text);
  final double t;
  final String kind, text;
}

class DebugState {
  /// `--profile`'s recorder (null without it).
  FrameProfiler? profiler;

  bool paused = false;
  bool _step = false;
  double _speed = 1;

  /// 0.1–8 (R2).
  double get speed => _speed;
  set speed(double v) => _speed = v.clamp(0.1, 8).toDouble();

  /// Advances one 1/30 s frame while paused.
  void step() => _step = true;

  /// This frame's game dt from the exe's clamped frame dt (R2, R3).
  double dt(double frameDt) {
    if (paused) {
      if (!_step) return 0;
      _step = false;
      return 1 / 30;
    }
    return frameDt * _speed;
  }

  static const _frames = 240;
  final frames = ListQueue<FrameSample>();

  /// Bumped when a frame closes: the frame graph repaints on it (every
  /// frame) while the rest of the panel rebuilds at most every 250 ms.
  final graph = ValueNotifier<int>(0);

  /// Whether the game runs on the UI isolate (`--sim=inline`).
  bool simInline = false;

  FrameSample? _open, _spare;
  int _openUs = 0;
  final _wall = Stopwatch()..start();

  /// Starts a frame: the previous one closes with its wall gap and lag.
  FrameSample beginFrame() {
    final now = _wall.elapsedMicroseconds;
    if (_open case final f?) {
      f.finish(
        gap: (now - _openUs) / 1000,
        untimed: _loop?.take().$2 ?? 0,
        inline: simInline,
      );
      _push(f);
    }
    _openUs = now;
    // The sample the history dropped again, while the panel is hidden (it
    // may hold a hovered one; perf: a sample and its lists per frame).
    final spare = _spare;
    _spare = null;
    return _open = spare == null || _loop != null
        ? FrameSample()
        : (spare..reset());
  }

  /// The frame's tick ended: it closes now, or with [keepOpen] (real time)
  /// takes its paint's sections until the next [beginFrame] closes it.
  void endFrame(FrameSample f, {double raster = 0, bool keepOpen = false}) {
    f.raster = raster;
    if (!keepOpen || !identical(f, _open)) {
      _push(f);
      if (identical(f, _open)) _open = null;
    }
  }

  /// The frame sections arrive in until the next tick (the paint's).
  FrameSample? get openFrame => _open;

  void _push(FrameSample f) {
    frames.addLast(f);
    while (frames.length > _frames) {
      _spare = frames.removeFirst();
    }
    graph.value++;
  }

  // The event loop held outside our timed work (as the profiler's), only
  // while the panel shows.
  LoopMonitor? _loop;

  void measureLag(bool on) {
    if (on == (_loop != null)) return;
    _loop?.cancel();
    _loop = on ? LoopMonitor() : null;
  }

  static const _lines = 2000;
  final tracer = ListQueue<TraceLine>();

  void trace(double t, String kind, String text) {
    tracer.addLast(TraceLine(t, kind, text));
    while (tracer.length > _lines) {
      tracer.removeFirst();
    }
  }

  /// Lines whose kind or text contains every word of [query] (any case).
  List<TraceLine> filtered(String query) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return tracer.toList();
    return [
      for (final l in tracer)
        if (words.every(
          (w) =>
              l.kind.toLowerCase().contains(w) ||
              l.text.toLowerCase().contains(w),
        ))
          l,
    ];
  }
}

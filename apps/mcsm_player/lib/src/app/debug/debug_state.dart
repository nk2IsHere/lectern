// The debug panel's model: pause, step and speed
// over the exe's frame dt, per-frame timings folded into graph groups, and
// the tracer's ring of log lines.
import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:prismarine_debug/prismarine_debug.dart';

import '../platform/bindings.dart' show InputBindings;

/// The speed that a digit key sets while the F1 panel is open, 1× to 8×,
/// or null. The digits act only while the panel is open. A finger slipping
/// from W, A, S or D onto a digit cannot change the speed in play then.
/// With the panel closed the digits go to the game, which binds none.
double? speedKeyOf(LogicalKeyboardKey key, {bool panelOpen = true}) {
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
  final i = panelOpen ? digits.indexOf(key) : -1;
  return i < 0 ? null : i + 1.0;
}

/// The developer tools' keys, bound by the player ([developerActions]).
enum DebugKey {
  panel,
  free,
  log,
  look,
  save,
  recordFrames,
  review,
  dump,
  hold,
  step,
}

/// The developer key that [key] is bound to in [bindings], or null.
DebugKey? debugKeyOf(InputBindings bindings, LogicalKeyboardKey key) =>
    switch (bindings.developerAction(key.keyId)) {
      'panel' => DebugKey.panel,
      'free' => DebugKey.free,
      'log' => DebugKey.log,
      'look' => DebugKey.look,
      'debugSave' => DebugKey.save,
      'record' => DebugKey.recordFrames,
      'review' => DebugKey.review,
      'dump' => DebugKey.dump,
      'hold' => DebugKey.hold,
      'step' => DebugKey.step,
      _ => null,
    };

/// Whether [key] types a character, as a text field of the panel takes it.
bool typesCharacter(LogicalKeyboardKey key) =>
    key.keyId & LogicalKeyboardKey.planeMask == LogicalKeyboardKey.unicodePlane;

/// The frame graph's stacked groups, bottom to top: the game's phases (on
/// the sim isolate in real time), then the UI isolate's tick, its paint,
/// pipeline builds and the time no section accounts for.
enum FrameGroup {
  input('input'),
  scenes('scenes'),
  scripts('scripts'),
  chores('chores'),
  gameOther('other game work'),
  audio('audio'),

  /// The slice's lazy loads (`load.chore`, `load.clip`, …; taken out of the
  /// game phase they ran in) and a 3D scene host's load at a switch.
  load('loads'),

  /// The UI isolate waiting for the sim's frame.
  simWait('waiting for the game'),
  particles('particles'),
  binding('binding'),
  look('look'),

  /// The UI tick's time outside its timed sections (applying the frame,
  /// syncing the hosts, the run trace).
  uiOther('other UI work'),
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

Color groupColor(FrameGroup g) => switch (g) {
  FrameGroup.input => const Color(0xFF8E44AD),
  FrameGroup.scenes => const Color(0xFF2980B9),
  FrameGroup.scripts => const Color(0xFF27AE60),
  FrameGroup.chores => const Color(0xFF16A085),
  FrameGroup.gameOther => const Color(0xFF7F8C8D),
  FrameGroup.audio => const Color(0xFFD35400),
  FrameGroup.load => const Color(0xFFFF4D8D),
  FrameGroup.simWait => const Color(0xFF3B4A5C),
  FrameGroup.particles => const Color(0xFFE67E22),
  FrameGroup.binding => const Color(0xFFC0392B),
  FrameGroup.look => const Color(0xFFF1C40F),
  FrameGroup.uiOther => const Color(0xFF5D6D7E),
  FrameGroup.sceneUpdate => const Color(0xFF85C1E9),
  FrameGroup.shadows => const Color(0xFF5B5FD6),
  FrameGroup.sceneRender => const Color(0xFF48C9B0),
  FrameGroup.glow => const Color(0xFFF7DC6F),
  FrameGroup.overlay => const Color(0xFFBB8FCE),
  FrameGroup.pipelines => const Color(0xFFFF2020),
  FrameGroup.unaccounted => const Color(0xFFE8E8E8),
};

/// The frame graph's groups, by [FrameGroup.index].
final frameGroupStyles = [
  for (final g in FrameGroup.values) FrameGroupStyle(g.label, groupColor(g)),
];

/// A frame's sample with the game's sections put into [FrameGroup]s.
class GameFrameSample extends FrameSample {
  GameFrameSample() : super(FrameGroup.values.length);

  double _uiTimed = 0, _pipePending = 0;

  @override
  void reset() {
    super.reset();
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

  @override
  void sort(String section, double v) {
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

  @override
  void finish({
    required double gap,
    required double untimed,
    bool inline = false,
  }) {
    super.finish(gap: gap, untimed: untimed, inline: inline);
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
}

class TraceLine {
  TraceLine(this.t, this.kind, this.text);
  final double t;
  final String kind, text;
}

class DebugState extends FrameSamples {
  DebugState() : super(frameGroupStyles);

  @override
  GameFrameSample newSample() => GameFrameSample();

  /// True while frames are sampled for the frame graph and log lines are
  /// kept for the tracer. While it is false [beginFrame] returns one reused
  /// sample that no graph keeps and [trace] keeps nothing.
  bool sampling = true;
  final _idle = GameFrameSample();

  @override
  FrameSample beginFrame() => sampling ? super.beginFrame() : (_idle..reset());

  @override
  FrameSample? get openFrame => sampling ? super.openFrame : null;

  @override
  void endFrame(FrameSample f, {double raster = 0, bool keepOpen = false}) {
    if (identical(f, _idle)) return;
    super.endFrame(f, raster: raster, keepOpen: keepOpen);
  }

  bool paused = false;
  int _steps = 0;
  double _speed = 1;

  /// 0.1–8 (R2).
  double get speed => _speed;
  set speed(double v) => _speed = v.clamp(0.1, 8).toDouble();

  /// The speed that a mod's player script set, and whether one stopped the
  /// game's clock.
  double modSpeed = 1;
  bool modHold = false;

  /// The game's clock stands, by the developer key or by a mod.
  bool get halted => paused || modHold;

  /// Advances [frames] frames of 1/30 s while paused.
  void step([int frames = 1]) => _steps = frames;

  /// This frame's game dt from the exe's clamped frame dt (R2, R3).
  double dt(double frameDt) {
    if (paused) {
      if (_steps == 0) return 0;
      _steps--;
      return 1 / 30;
    }
    if (modHold) return 0;
    return modSpeed == 1
        ? frameDt * _speed
        : frameDt * (_speed * modSpeed).clamp(0.1, 8);
  }

  static const _lines = 2000;
  final tracer = ListQueue<TraceLine>();

  void trace(double t, String kind, String text) {
    if (!sampling) return;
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

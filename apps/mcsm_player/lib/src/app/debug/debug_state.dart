// The debug panel's model (docs/superpowers/specs/
// 2026-10-13-player-debug-tools-design.md R2, R3, R9): pause, step and speed
// over the exe's frame dt, per-frame timings folded into graph groups, and
// the tracer's ring of log lines.
import 'dart:collection';
import 'profiler.dart';

/// The frame graph's stacked groups.
enum FrameGroup {
  input,
  scenes,
  scripts,
  chores,
  gameOther,
  audio,
  particles,
  binding,
  look,
  other,
}

/// A game phase (`GameSession.onPhase`) or host step → its group.
FrameGroup groupOf(String phase) => switch (phase) {
  'game:input' || 'game:flush1' || 'game:flush2' => FrameGroup.input,
  'game:scenes' || 'game:agentSetup' || 'game:triggers' => FrameGroup.scenes,
  'game:scripts' || 'game:flush3' || 'game:flush4' => FrameGroup.scripts,
  'game:chores' || 'game:apply' || 'game:controllers' => FrameGroup.chores,
  'bridge' => FrameGroup.audio,
  'particles' => FrameGroup.particles,
  'binding' => FrameGroup.binding,
  'look' => FrameGroup.look,
  _ when phase.startsWith('game:') => FrameGroup.gameOther,
  _ => FrameGroup.other,
};

/// One frame's CPU time per group (ms) and its raster time.
class FrameSample {
  final ms = <FrameGroup, double>{};
  double raster = 0;
  double dt = 0;

  void add(String phase, double ms) {
    // Sub-sections of time already counted (the look's laps inside "look",
    // lazy loads inside the game phases): the profiler keeps them.
    if (phase.startsWith('look.') ||
        phase.startsWith('load.') ||
        phase.startsWith('hitch.') ||
        phase.startsWith('job.')) {
      return;
    }
    final g = groupOf(phase);
    this.ms[g] = (this.ms[g] ?? 0) + ms;
  }

  double get total => ms.values.fold(0.0, (a, b) => a + b) + raster;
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

  FrameSample beginFrame() => FrameSample();

  void endFrame(FrameSample f, {double raster = 0}) {
    f.raster = raster;
    frames.addLast(f);
    while (frames.length > _frames) {
      frames.removeFirst();
    }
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

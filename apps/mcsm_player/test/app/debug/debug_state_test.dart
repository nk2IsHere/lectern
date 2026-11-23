import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';

/// The debug panel's model: pause, step, speed, timings and the tracer.
void main() {
  test('speed scales the clamped frame dt (the exe\'s global time scale)', () {
    final d = DebugState()..speed = 4;
    expect(d.dt(0.1), closeTo(0.4, 1e-12));
    d.speed = 20;
    expect(d.speed, 8);
    d.speed = 0;
    expect(d.speed, 0.1);
  });

  test('paused: dt 0; a step is one 1/30 s frame, then paused again', () {
    final d = DebugState()..paused = true;
    expect(d.dt(0.016), 0);
    d.step();
    expect(d.dt(0.016), closeTo(1 / 30, 1e-12));
    expect(d.dt(0.016), 0);
  });

  test('phases fold into the graph groups; a frame keeps its samples', () {
    final d = DebugState();
    final f = d.beginFrame();
    f.add('game:input', 1.5);
    f.add('game:flush2', 0.5);
    f.add('game:scripts', 3);
    f.add('bridge', 2);
    d.endFrame(f, raster: 4);
    final s = d.frames.last;
    expect(s.ms[FrameGroup.input.index], 2.0);
    expect(s.ms[FrameGroup.scripts.index], 3);
    expect(s.ms[FrameGroup.audio.index], 2);
    expect(s.raster, 4);
    expect(s.total, 11);
  });

  // Review minor 2: look.* laps are inside "look": the profiler keeps them,
  // the graph must not add them again. A load inside a game phase moves
  // from the phase to "loads".
  test('sub-sections do not add to the frame total; loads show apart', () {
    final f = GameFrameSample()
      ..add('look', 5)
      ..add('look.solve', 3)
      ..add('game:chores', 4)
      ..add('load.clip', 2)
      ..add('phase.loads.chores', 2)
      ..add('sim.tick', 4);
    expect(f.total, 9);
    expect(f.ms[FrameGroup.chores.index], 2);
    expect(f.ms[FrameGroup.load.index], 2);
  });

  test('the paint passes, glow and pipeline builds split "other"', () {
    final f = GameFrameSample()
      ..add('sim.wait', 3)
      ..add('look', 2)
      ..add('load.prewarm', 6)
      ..add('paint.sceneUpdate', 0.5)
      ..add('load.pipe', 4)
      ..add('paint.shadows', 10)
      ..add('shadows.maps', 5)
      ..add('paint.sceneRender', 8)
      ..add('r.TtGlow', 3)
      ..add('draws.r.TtGlow', 900)
      ..add('paint.overlay', 1)
      ..tick = 12;
    f.finish(gap: 40, untimed: 8.5);
    expect(f.ms[FrameGroup.simWait.index], 3);
    expect(
      f.ms[FrameGroup.pipelines.index],
      10,
    ); // 6 warm-up + 4 in the shadows
    expect(f.ms[FrameGroup.shadows.index], 6);
    expect(f.ms[FrameGroup.sceneRender.index], 5);
    expect(f.ms[FrameGroup.glow.index], 3);
    expect(f.ms[FrameGroup.overlay.index], 1);
    expect(f.ms[FrameGroup.uiOther.index], 1); // 12 − (3 + 2 + 6)
    // The event loop held outside our timed work (LoopMonitor's untimed
    // time), at most the gap.
    expect(f.ms[FrameGroup.unaccounted.index], 8.5);
    expect(f.total, closeTo(12 + 19.5 + 8.5, 1e-9));
  });

  test('a real-time frame stays open for its paint until the next tick', () {
    final d = DebugState();
    final f = d.beginFrame()..add('look', 1);
    d.endFrame(f, keepOpen: true);
    expect(d.frames, isEmpty);
    d.openFrame!.add('paint.shadows', 2);
    var bumps = 0;
    d.graph.addListener(() => bumps++);
    d.beginFrame();
    expect(d.frames.single.ms[FrameGroup.shadows.index], 2);
    expect(d.frames.single.gap, greaterThanOrEqualTo(0));
    expect(bumps, 1);
  });

  test('the frame ring keeps the last 240', () {
    final d = DebugState();
    for (var i = 0; i < 300; i++) {
      d.endFrame(d.beginFrame()..add('look', i.toDouble()));
    }
    expect(d.frames, hasLength(240));
    expect(d.frames.first.ms[FrameGroup.look.index], 60);
  });

  test(
    'the tracer keeps 2000 lines; the filter matches any word, any case',
    () {
      final d = DebugState();
      for (var i = 0; i < 2100; i++) {
        d.trace(i.toDouble(), 'chore_start', 'c$i.chore');
      }
      d.trace(9000, 'line_start', 'Hello Reuben');
      expect(d.tracer, hasLength(2000));
      expect(d.filtered('reuben').single.text, 'Hello Reuben');
      expect(d.filtered('line_start'), hasLength(1));
    },
  );

  test('player keys while the game has the keyboard: P pauses, [ steps, '
      '1–8 set the speed to n× (no S1 input map binds them)', () {
    expect(playerKeyOf(LogicalKeyboardKey.keyP), const PlayerKey.pause());
    expect(playerKeyOf(LogicalKeyboardKey.bracketLeft), const PlayerKey.step());
    expect(const PlayerKey.step(), isNot(const PlayerKey.pause()));
    expect(playerKeyOf(LogicalKeyboardKey.digit1), const PlayerKey.speed(1));
    expect(playerKeyOf(LogicalKeyboardKey.digit8), const PlayerKey.speed(8));
    expect(playerKeyOf(LogicalKeyboardKey.digit9), isNull);
    expect(playerKeyOf(LogicalKeyboardKey.digit0), isNull);
    expect(playerKeyOf(LogicalKeyboardKey.keyW), isNull);
    // With the panel closed, digits are the game's (no speed change).
    expect(playerKeyOf(LogicalKeyboardKey.digit3, panelOpen: false), isNull);
    expect(
      playerKeyOf(LogicalKeyboardKey.keyP, panelOpen: false),
      const PlayerKey.pause(),
    );
  });
}

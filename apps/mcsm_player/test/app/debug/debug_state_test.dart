import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';

/// docs/superpowers/specs/2026-10-13-player-debug-tools-design.md R2, R3, R9.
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
    expect(s.ms[FrameGroup.input], 2.0);
    expect(s.ms[FrameGroup.scripts], 3);
    expect(s.ms[FrameGroup.audio], 2);
    expect(s.raster, 4);
    expect(s.total, 11);
  });

  // Review minor 2: look.* laps and load.* times are inside sections the
  // graph already counts ("look", the game phases): the profiler keeps them,
  // the graph must not add them again.
  test('look.* and load.* sub-sections do not add to the frame total', () {
    final f = FrameSample()
      ..add('look', 5)
      ..add('look.solve', 3)
      ..add('game:chores', 4)
      ..add('load.clip', 2);
    expect(f.total, 9);
  });

  test('the frame ring keeps the last 240', () {
    final d = DebugState();
    for (var i = 0; i < 300; i++) {
      d.endFrame(d.beginFrame()..add('look', i.toDouble()));
    }
    expect(d.frames, hasLength(240));
    expect(d.frames.first.ms[FrameGroup.look], 60);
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
  });
}

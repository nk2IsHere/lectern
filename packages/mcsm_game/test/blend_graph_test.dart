// S2's blend graphs (formats/s2/walk-animator.md): weights between keys,
// the phase mapped through correspondence points, ease windows and the
// manager's start → loop hand-over.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/src/walk/blend_graph.dart';
import 'package:mcsm_game/src/walk/blend_graph_data.dart';
import 'package:mcsm_game/src/walk/blend_graph_manager.dart';
import 'package:test/test.dart';

CorrPoint cp(
  double t, {
  int flags = 0,
  int eoS = 0,
  int eoE = 0,
  int eiS = 0,
  int eiE = 0,
  int steer = 0,
}) => CorrPoint(
  flags: flags,
  easeOutStart: eoS,
  easeOutEnd: eoE,
  easeInStart: eiS,
  easeInEnd: eiE,
  steering: steer,
  transition: 0,
  time: t,
);

BlendGraph graph(
  List<BlendEntry> entries,
  List<(double, int)> keys, {
  bool looping = false,
}) => BlendGraph(
  name: 'g',
  parameter: 1,
  looping: looping,
  dampen: false,
  timeScale: 1,
  damping: const [],
  entries: entries,
  keys: keys,
);

void main() {
  test('the parameter weights the two entries around it', () {
    var p = 0.5;
    final g = graph(
      [
        for (final len in [1.0, 2.0, 1.0])
          BlendEntry('a.anm', null, len, [cp(0), cp(len)]),
      ],
      [(-1, 1), (0, 0), (1, 2)],
    );
    final gi = BlendGraphInst(g, kindStart, Controller(length: 1), (_) => p);
    gi.update(0.1);
    expect(gi.entryCtrls[0].ownContribution, closeTo(0.5, 1e-6));
    expect(gi.entryCtrls[2].ownContribution, closeTo(0.5, 1e-6));
    expect(gi.entryCtrls[1].ownContribution, 0);
    // The master points are the weighted means: entry 0's 1 s and entry 2's
    // 1 s, so the phase maps 1:1.
    expect(gi.times[0], closeTo(0.1, 1e-6));
    // A non-looping graph reads its parameter once.
    p = -2;
    gi.update(0.1);
    expect(gi.entryCtrls[0].ownContribution, closeTo(0.5, 1e-6));
  });

  test('a hold point holds the phase and ends the graph', () {
    final g = graph(
      [
        BlendEntry('s.anm', null, 1, [cp(0), cp(0.3, flags: 8), cp(1)]),
      ],
      [(0, 0)],
    );
    final gi = BlendGraphInst(g, kindStop, Controller(length: 1), (_) => 0);
    expect(gi.update(0.2), isFalse);
    expect(gi.update(0.2), isTrue);
    expect(gi.phase, closeTo(0.3, 1e-6));
    expect(gi.update(0.2), isTrue);
    expect(gi.phase, closeTo(0.3, 1e-6));
  });

  test('the start hands over to the loop at a shared window', () {
    final start = graph(
      [
        BlendEntry('start.anm', null, 1.6, [
          cp(0),
          cp(0.133, steer: 1),
          cp(0.9, eoS: 1),
          cp(1.1, eoE: 1),
          cp(1.6),
        ]),
      ],
      [(0, 0)],
    );
    final loop = graph(
      [
        BlendEntry('walk.anm', null, 0.8, [
          cp(0),
          cp(0.067, eiS: 1),
          cp(0.267, eiE: 1),
          cp(0.8),
        ]),
      ],
      [(0, 0)],
      looping: true,
    );
    final bgm = BlendGraphManager(
      transitionTime: 0.1,
      idleAnm: null,
      start: start,
      loop: loop,
      stop: null,
      headTurn: false,
      maxSteer: 700,
      minSteer: 100,
      maxLean: 100,
      minLean: 50,
      walkScale: 1.333,
      runScale: 1.8,
    );
    final m = BlendGraphManagerInst(bgm, Controller(length: 1), (_) => 0)
      ..requestStart();
    m.update(0.05);
    expect(m.state, bgmStarting);
    var frames = 1;
    while (m.state == bgmStarting && frames < 100) {
      m.update(0.05);
      frames++;
    }
    // The window opens once the phase passes 0.9.
    expect(frames, 18);
    expect(m.next!.kind, kindLoop);
    expect(m.steering, isTrue);
    // The incoming loop is pinned at the window's fraction: 0.067 + 0.2 ×
    // (0.9 − 0.9) / 0.2.
    expect(m.next!.phase, closeTo(0.067, 1e-5));
    m.update(0.05);
    expect(m.next!.ctrl.ownContribution, closeTo(0.5, 1e-5));
    // The start keeps playing, so the loop's pin follows it.
    expect(m.next!.phase, closeTo(0.117, 1e-5));
    // 0.1 − 0.05 − 0.05 in float is a little over 0: one more frame.
    m
      ..update(0.05)
      ..update(0.05);
    expect(m.state, bgmLooping);
    expect(m.current!.kind, kindLoop);
  });
}

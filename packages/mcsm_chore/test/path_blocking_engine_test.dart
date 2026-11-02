import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/src/clip/quat.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// Walk paths (`CompressedPathBlockingValue`) in the engine: their own
/// per-name mixer, which meets `absoluteNode` in the Mover at the chore's
/// priority; evaluated at the owning chore's time; damped from the Mover's
/// rotation. Expected values from research/2026-10-14/cpbv/ref.py.
void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());
  List<double> yaw(double a) => [0, math.sin(a / 2), 0, math.cos(a / 2)];

  /// Reuben's path blocking resource (mFlags 0x800, priority 90000).
  Map<String, Object?> pathRes(
    List<(double, List<double>, List<double>, int)> samples, {
    int flags = 0x800,
  }) => resource(
    resName: symbolOf('Reuben path blocking'),
    agentResource: true,
    flags: flags,
    priority: 90000,
    resLength: 2,
    values: [
      kv('float', 'contribution', [sample(-1, 1.0, 1)]),
      pathBlocking('Reuben', samples),
    ],
  );

  /// Reuben's blocking resource holding him at [x].
  Map<String, Object?> block(double x) => resource(
    resName: symbolOf('Reuben blocking'),
    agentResource: true,
    flags: 0x10,
    priority: 100000,
    resLength: 2,
    values: [
      kv('float', 'contribution', [sample(-1, 1.0, 1)]),
      kv('Transform', 'absoluteNode', [
        sample(0, {
          r'$type': 'Transform',
          'mRot': [0.0, 0.0, 0.0, 1.0],
          'mTrans': [x, 0.0, 0.0],
        }, 1),
      ], flags: 0x4080100),
    ],
  );

  /// Plays [c] at 30 fps to chore time [frames]/30, evaluating each frame.
  (ChoreEngine, AgentState) play(String c, int frames, {PathWorld? world}) {
    final e = ChoreEngine(SliceIndex(fx.path))..pathWorld = world;
    e.play(c);
    late Map<String, AgentState> s;
    // The first step after play only starts the controller (0x5fdc61).
    for (var i = 0; i <= frames; i++) {
      e.advance(1 / 30);
      s = e.evaluate();
    }
    return (e, s['Reuben']!);
  }

  void expectMover(AgentState s, List<double> q, List<double> t) {
    final m = s.mover!;
    final got = [m.rotation.x, m.rotation.y, m.rotation.z, m.rotation.w];
    final d = [
      for (var k = 0; k < 4; k++) got[k] * q[k],
    ].reduce((a, b) => a + b);
    for (var k = 0; k < 4; k++) {
      expect(got[k] * d.sign, closeTo(q[k], 1e-6), reason: 'q[$k] $got');
    }
    final gt = [m.translation.x, m.translation.y, m.translation.z];
    for (var k = 0; k < 3; k++) {
      expect(gt[k], closeTo(t[k], 1e-6), reason: 't[$k] $gt');
    }
  }

  test('a path blocking resource drives the mover along the path, its turn '
      'damped frame to frame', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          pathRes([
            (0, yaw(0), [0, 0, 0], 2),
            (1, yaw(math.pi / 2), [1, 0, 2], 2),
          ]),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final (e, s) = play('c.chore', 6);
    expect(s.moverWeight, closeTo(1, 1e-9));
    expectMover(s, [0, 0.121570, 0, 0.992583], [0.2, 0, 0.4]);
    expect(e.problems, isEmpty);
  });

  test('it mixes apart from absoluteNode: the two meet at the chore\'s '
      'priority as a weighted mean (0x7da8a6), whatever their resource '
      'priorities', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          block(2),
          pathRes([
            (0, yaw(0), [0, 0, 0], 2),
          ]),
        ],
        [
          ('Reuben', [0, 1]),
        ],
      ),
    );
    final (_, s) = play('c.chore', 3);
    expectMover(s, [0, 0, 0, 1], [1, 0, 0]);
  });

  test('on a chore resource (an empty Loco chore, empty Time track) it runs '
      'at the owning chore\'s time', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          resource(
            resName: '5d3562c2c843e5e0',
            typeCrc: TypeCrc.chore,
            priority: 1,
            embedded: true,
            embeddedChore: chore('c_Reuben_Loco.chore', 1, const [], [
              ('Reuben', const []),
            ]),
            values: [
              kv('float', 'Time', const []),
              kv('float', 'contribution', [sample(-1, 1.0, 1)]),
              pathBlocking('Reuben', [
                (0, yaw(0), [0, 0, 0], 2),
                (1, yaw(0), [1, 0, 0], 2),
              ]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final (_, s) = play('c.chore', 15);
    expectMover(s, [0, 0, 0, 1], [0.5, 0, 0]);
  });

  test('resource mFlags & 1 drops it with the other kind-4 values', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          pathRes([
            (0, yaw(0), [3, 0, 0], 2),
          ], flags: 0x801),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final (_, s) = play('c.chore', 3);
    expect(s.mover, isNull);
  });

  test('pathWorld supplies the node (parent correction) and the Mover\'s '
      'rotation', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          pathRes([
            (0, yaw(0), [0, 0, 0], 2),
            (1, yaw(0), [1, 0, 0], 2),
          ]),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final world = _World();
    final (_, s) = play('c.chore', 15, world: world);
    // T = (0.5, 0, 0) + Q'·conj(Qw)·(Tl − Tw) = (0.5, 0, 0) + (−5, 0, 0);
    // Q = slerp(yaw 90°, identity, 12.5/30).
    expectMover(s, qslerp(yaw(math.pi / 2), [0, 0, 0, 1], 12.5 / 30), [
      -4.5,
      0,
      0,
    ]);
    expect(world.asked, contains('Reuben'));
  });
}

class _World implements PathWorld {
  final asked = <String>{};
  @override
  (PathTransform, PathTransform)? node(String agent) {
    asked.add(agent);
    const local = (
      rotation: [0.0, 0.0, 0.0, 1.0],
      translation: [0.0, 0.0, 0.0],
    );
    const world = (
      rotation: [0.0, 0.0, 0.0, 1.0],
      translation: [5.0, 0.0, 0.0],
    );
    return (local, world);
  }

  @override
  List<double>? moverRotation(String agent) => [
    0,
    math.sin(math.pi / 4),
    0,
    math.cos(math.pi / 4),
  ];

  @override
  PathTransform? focus(String agent, String? bone) => null;
}

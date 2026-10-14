import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// `CompressedPathBlockingValue` (0x84f9b0). Expected values come from the
/// independent Python reference (research/2026-10-14/cpbv/ref.py).
void main() {
  final s45 = math.sqrt(0.5);
  List<double> yaw(double a) => [0, math.sin(a / 2), 0, math.cos(a / 2)];

  /// The reference path: identity at the origin (t 0) to yaw 90° at
  /// (1, 0, 2) (t 1), linear.
  PathBlockingControl path({
    List<(double, String?, double, int)> keys = const [(-1, null, 12.5, 1)],
  }) => PathBlockingControl.fromJson(
    pathBlocking('Reuben', [
      (0, yaw(0), [0, 0, 0], 2),
      (1, yaw(math.pi / 2), [1, 0, 2], 2),
    ], keys: keys),
  );

  const id = (rotation: [0.0, 0.0, 0.0, 1.0], translation: [0.0, 0.0, 0.0]);
  const unparented = (id, id);

  void expectQ(List<double> got, List<double> want) {
    // q and −q are one rotation.
    final d = [
      for (var k = 0; k < 4; k++) got[k] * want[k],
    ].reduce((a, b) => a + b);
    final s = d < 0 ? -1.0 : 1.0;
    for (var k = 0; k < 4; k++) {
      expect(got[k] * s, closeTo(want[k], 1e-6), reason: 'q[$k] $got');
    }
  }

  void expectT(List<double> got, List<double> want) {
    for (var k = 0; k < 3; k++) {
      expect(got[k], closeTo(want[k], 1e-6), reason: 't[$k] $got');
    }
  }

  test('parses the path, its info keys and agent; kept apart from '
      'controls, on a path blocking resource', () {
    final c = ChoreData.fromJson(
      chore(
        'c.chore',
        2,
        [
          resource(
            resName: symbolOf('Reuben path blocking'),
            agentResource: true,
            flags: 0x800,
            priority: 90000,
            values: [
              kv('float', 'contribution', [sample(-1, 1.0, 1)]),
              pathBlocking('Reuben', [
                (0, yaw(0), [0, 0, 0], 2),
              ]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final r = c.resources.single;
    expect(r.kind, ResourceKind.pathBlocking);
    expect(r.controls.keys, ['contribution']);
    final p = r.paths.single;
    expect(p.name, 'pathDistanceNode');
    expect(p.kind, 4);
    expect(p.flags, 0x4080100);
    expect(p.agent, 'Reuben');
    expect(p.path.values.keys, hasLength(1));
    final k = p.keys.single;
    expect(k.time, -1);
    expect(k.focusAgent, isNull);
    expect(k.focusBone, isNull);
    expect(k.damping, 12.5);
  });

  test('lookRotation (0x677d10): yaw atan2(x, z), pitch −asin(y), no roll; '
      'off-unit directions are refused', () {
    expectQ(PathBlockingControl.lookRotation([1, 0, 0])!, [0, s45, 0, s45]);
    final r3 = 1 / math.sqrt(3);
    expectQ(PathBlockingControl.lookRotation([r3, r3, r3])!, [
      -0.279848,
      0.364705,
      0.115917,
      0.880476,
    ]);
    expectQ(PathBlockingControl.lookRotation([0, 0, -1])!, [0, 1, 0, 0]);
    expect(PathBlockingControl.lookRotation([0, 0, 1.01]), isNull);
  });

  test('the facing is the look rotation of the path\'s forward', () {
    final p = path();
    final (q, damping) = p.facing(
      0.25,
      [0.25, 0, 0.5],
      [math.sin(math.pi / 8), 0, math.cos(math.pi / 8)],
    );
    expectQ(q, [0, 0.195090, 0, 0.980785]);
    expect(damping, 12.5);
  });

  test('the turn is damped from the Mover\'s rotation by dt·D per frame', () {
    final p = path();
    var prev = [0.0, 0.0, 0.0, 1.0];
    const want = [
      ([0.0, 0.081721, 0.0, 0.996655], [0.25, 0.0, 0.5]),
      ([0.0, 0.209779, 0.0, 0.977749], [0.5, 0.0, 1.0]),
      ([0.0, 0.360425, 0.0, 0.932788], [0.75, 0.0, 1.5]),
    ];
    for (final (i, (q, t)) in want.indexed) {
      final v = p.evaluate(
        (i + 1) * 0.25,
        node: unparented,
        previous: prev,
        dt: 1 / 30,
      )!;
      expectQ(v.rotation, q);
      expectT(v.translation, t);
      prev = v.rotation;
    }
  });

  test('dt·D above 1 snaps to the facing; dt 0 keeps the Mover\'s', () {
    final p = path();
    expectQ(
      p
          .evaluate(0.5, node: unparented, previous: [0, 0, 0, 1], dt: 0.1)!
          .rotation,
      [0, 0.382683, 0, 0.923880],
    );
    final held = p.evaluate(
      0.5,
      node: unparented,
      previous: [0, 0, 0, 1],
      dt: 0,
    )!;
    expectQ(held.rotation, [0, 0, 0, 1]);
    expectT(held.translation, [0.5, 0, 1]);
  });

  test('without info keys it faces the same way, damping 12.5', () {
    final a = path().evaluate(
      0.5,
      node: unparented,
      previous: [0, 0, 0, 1],
      dt: 1 / 30,
    )!;
    final b = path(
      keys: const [],
    ).evaluate(0.5, node: unparented, previous: [0, 0, 0, 1], dt: 1 / 30)!;
    expectQ(b.rotation, a.rotation);
  });

  test('the parent correction adds Q\'·conj(Qw)·(Tl − Tw)', () {
    final v = path().evaluate(
      0,
      node: (id, (rotation: yaw(math.pi / 2), translation: [5.0, 0.0, 0.0])),
      previous: [0, 0, 0, 1],
      dt: 1,
    )!;
    expectT(v.translation, [0, 0, -5]);
  });

  test('no path samples or no agent node: no output', () {
    final empty = PathBlockingControl.fromJson(pathBlocking('Reuben', []));
    expect(empty.isEmpty, isTrue);
    expect(empty.evaluate(0, node: unparented, previous: null, dt: 0), isNull);
    expect(path().evaluate(0, node: null, previous: null, dt: 0), isNull);
  });

  test('a focus agent turns the walker toward it (0x84ee80); its key\'s '
      'damping applies', () {
    final p = path(keys: const [(-1, 'Jesse', 30, 1)]);
    final v = p.evaluate(
      0,
      node: unparented,
      previous: [0, 0, 0, 1],
      dt: 1 / 30,
      focus: (agent, bone) => agent == 'Jesse'
          ? (rotation: [0.0, 0.0, 0.0, 1.0], translation: [0.0, 0.0, -10.0])
          : null,
    )!;
    // f = 30/30 = 1: straight onto the facing (yaw 180°).
    expectQ(v.rotation, [0, 1, 0, 0]);
    // An unresolved focus faces along the path.
    final u = p.evaluate(0.25, node: unparented, previous: null, dt: 1)!;
    expectQ(u.rotation, [0, 0.195090, 0, 0.980785]);
  });
}

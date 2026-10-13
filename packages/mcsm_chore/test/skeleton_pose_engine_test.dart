import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// Chore SkeletonPoseValues in the engine: the fixture's Jesse has `root`
/// (rest (0, 1, 0), S = 1) and `head` (rest (0, 0.5, 0), S = 0.5).
void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());
  final s45 = math.sqrt(0.5);

  /// Jesse's blocking resource posing [bones] with one constant sample.
  Map<String, Object?> pose(
    List<String> bones,
    List<double> q,
    List<double> t, {
    List<Map<String, Object?>>? contribution,
  }) => resource(
    resName: symbolOf('Jesse'),
    agentResource: true,
    flags: 0x10,
    priority: 100000,
    resLength: 2,
    values: [
      kv('float', 'contribution', contribution ?? [sample(-1, 1.0, 1)]),
      skeletonPose(bones, [
        (0.5, [for (final _ in bones) (q, t)], [for (final _ in bones) 1]),
      ]),
    ],
  );

  Map<String, Object?> anm(String clip, int priority) => resource(
    file: '$clip.anm',
    typeCrc: TypeCrc.animation,
    resLength: 4,
    priority: priority,
    values: [
      kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
    ],
  );

  Map<String, AgentState> playTo(String c, double t) {
    final e = ChoreEngine(SliceIndex(fx.path));
    e.play(c);
    e.advance(1 / 30);
    var s = e.evaluate();
    var now = 0.0;
    while (now < t - 1e-9) {
      final dt = (t - now).clamp(0.0, 1 / 30);
      e.advance(dt);
      now += dt;
      s = e.evaluate();
    }
    return s;
  }

  test('a SkeletonPose bone is absolute: Q replaces, T = S·Ts', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          pose(['head'], [s45, 0, 0, s45], [0, 0, 1]),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final head = playTo('c.chore', 1)['Jesse']!.pose['head']!;
    expect(head.rotation.x, closeTo(s45, 1e-6));
    expect(head.rotation.w, closeTo(s45, 1e-6));
    expect(head.translation.z, closeTo(0.5, 1e-6));
    expect(head.translation.y, closeTo(0, 1e-6));
  });

  test('at priority 100000 it beats the chore\'s animation on its bones '
      'only', () {
    fx
      ..clip('walk', x: 7)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('walk', 100),
            pose(['head'], [0, 0, 0, 1], [0, 1, 0]),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final p = playTo('c.chore', 1)['Jesse']!.pose;
    expect(p['root']!.translation.x, closeTo(7, 1e-6));
    expect(p['head']!.translation.x, closeTo(0, 1e-6));
    expect(p['head']!.translation.y, closeTo(0.5, 1e-6));
  });

  test('its contribution blends it over the layers below', () {
    fx
      ..clip('walk', x: 7)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('walk', 100),
            pose(
              ['head'],
              [0, 0, 0, 1],
              [0, 0, 1],
              contribution: [sample(-1, 0.5, 1)],
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final head = playTo('c.chore', 1)['Jesse']!.pose['head']!;
    expect(head.translation.x, closeTo(3.5, 1e-6));
    expect(head.translation.z, closeTo(0.25, 1e-6));
  });

  test('bones the skeleton lacks are skipped (0x83c37c)', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        2,
        [
          pose(['lid', 'head'], [0, 0, 0, 1], [0, 0, 1]),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final p = playTo('c.chore', 1)['Jesse']!.pose;
    expect(p.keys, unorderedEquals(['root', 'head']));
    expect(p['head']!.translation.z, closeTo(0.5, 1e-6));
  });
}

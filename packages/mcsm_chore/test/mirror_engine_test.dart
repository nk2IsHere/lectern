import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// Mirrored chore resources (mFlags & 0x10000) in the engine. Jesse here has
/// `root` (S 1, its own mirror), `arm_L` (S 0.2) ↔ `arm_R` (S 0.25) and
/// `tail` (S 0.3, no mirror bone: −1).
void main() {
  late SliceFixture fx;
  final s22 = math.sin(math.pi / 8), c22 = math.cos(math.pi / 8);
  final s15 = math.sin(math.pi / 12), c15 = math.cos(math.pi / 12);

  void skeleton({bool mirror = true}) => fx.json('skeletons/skM1_jesse.json', {
    'joints': [
      for (final (name, parent, pos, m, group) in [
        ('root', -1, [0.0, 1.0, 0.0], 0, 'AG_Root'),
        ('arm_L', 0, [0.2, 0.0, 0.0], 2, 'AG_ArmLeft'),
        ('arm_R', 0, [-0.25, 0.0, 0.0], 1, 'AG_ArmRight'),
        ('tail', 0, [0.0, 0.0, -0.3], -1, 'AG_Root'),
      ])
        {
          'name': name,
          'parent': parent,
          'localPos': pos,
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'animTranslationScale': [1.0, 1.0, 1.0],
          'resourceGroups': {group: 1.0},
          'mirror': ?(mirror ? m : null),
        },
    ],
  });

  /// `wave`: root at local (0.5, 1, 0) turned 30° about Y, arm_L at
  /// (0.2, 0.1, 0) = stored (1, 0.5, 0) turned 45° about Y, tail at
  /// (0, 0, −0.6); [extra] joins the pose layer's extras.
  void wave({Map<String, Object?> extra = const {}}) =>
      File('${fx.path}/animations/skM1_jesse/wave.glb')
        ..createSync(recursive: true)
        ..writeAsBytesSync(
          glbBytes(
            nodes: ['root', 'arm_L', 'arm_R', 'tail'],
            extras: {
              'length': 4,
              'boneScale': [1, 0.2, 0.25, 0.3],
              'boneRotationAdjust': [
                for (var i = 0; i < 4; i++) [0, 0, 0, 1],
              ],
              'boneAnimScale': [
                for (var i = 0; i < 4; i++) [1, 1, 1],
              ],
            },
            animations: [
              (
                'wave',
                {'layer': 'pose', 'additive': false, ...extra},
                [
                  (0, 'translation', [0.0], [0.5, 1.0, 0.0], 'LINEAR'),
                  (0, 'rotation', [0.0], [0.0, s15, 0.0, c15], 'LINEAR'),
                  (1, 'translation', [0.0], [0.2, 0.1, 0.0], 'LINEAR'),
                  (1, 'rotation', [0.0], [0.0, s22, 0.0, c22], 'LINEAR'),
                  (3, 'translation', [0.0], [0.0, 0.0, -0.6], 'LINEAR'),
                  (3, 'rotation', [0.0], [0.0, 0.0, 0.0, 1.0], 'LINEAR'),
                ],
              ),
            ],
          ),
        );

  setUp(() {
    fx = SliceFixture();
    skeleton();
    wave();
  });
  tearDown(() => fx.close());

  void expectJoint(JointValue v, List<double> q, List<double> t) {
    final r = v.rotation;
    final d = r.x * q[0] + r.y * q[1] + r.z * q[2] + r.w * q[3];
    final g = d < 0 ? -1 : 1;
    expect(
      [r.x * g, r.y * g, r.z * g, r.w * g],
      [for (final x in q) closeTo(x, 1e-6)],
      reason: 'q',
    );
    expect(v.translation.storage, [
      for (final x in t) closeTo(x, 1e-6),
    ], reason: 't');
  }

  Map<String, Object?> anm({
    int flags = 0x10000,
    List<(String, double)> groups = const [],
  }) => resource(
    file: 'wave.anm',
    typeCrc: TypeCrc.animation,
    resLength: 4,
    flags: flags,
    groups: groups,
    values: [
      kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
    ],
  );

  (Map<String, JointValue>, Set<String>) play(List<Map<String, Object?>> rs) {
    fx.chore(
      'c.chore',
      chore('c.chore', 4, rs, [
        ('Jesse', [for (var i = 0; i < rs.length; i++) i]),
      ]),
    );
    final e = ChoreEngine(SliceIndex(fx.path));
    e.play('c.chore');
    e.advance(1 / 30);
    return (e.evaluate()['Jesse']!.pose, e.problems);
  }

  test('a mirrored clip writes each joint to its mirror joint, reflected in '
      "stored space under that joint's S; −1 drops the value", () {
    final (pose, problems) = play([anm()]);
    expect(problems, isEmpty);
    // Root onto itself: (0.5, 1, 0) → (−0.5, 1, 0), 30° → −30° about Y.
    expectJoint(pose['root']!, [0, -s15, 0, c15], [-0.5, 1, 0]);
    // arm_L's value lands on arm_R: stored (−1, 0.5, 0) × 0.25.
    expectJoint(pose['arm_R']!, [0, -s22, 0, c22], [-0.25, 0.125, 0]);
    // Nothing animates arm_R, so arm_L keeps its rest.
    expectJoint(pose['arm_L']!, [0, 0, 0, 1], [0.2, 0, 0]);
    // tail has no mirror bone: its value is dropped, it keeps its rest.
    expectJoint(pose['tail']!, [0, 0, 0, 1], [0, 0, -0.3]);
  });

  test('unmirrored, the same clip plays as converted', () {
    final (pose, _) = play([anm(flags: 0)]);
    expectJoint(pose['root']!, [0, s15, 0, c15], [0.5, 1, 0]);
    expectJoint(pose['arm_L']!, [0, s22, 0, c22], [0.2, 0.1, 0]);
    expectJoint(pose['arm_R']!, [0, 0, 0, 1], [-0.25, 0, 0]);
    expectJoint(pose['tail']!, [0, 0, 0, 1], [0, 0, -0.6]);
  });

  test('the group mask applies at the joint written (0x843600)', () {
    final (pose, _) = play([
      anm(groups: [('AG_ArmRight', 1)]),
    ]);
    expectJoint(pose['arm_R']!, [0, -s22, 0, c22], [-0.25, 0.125, 0]);
    expectJoint(pose['root']!, [0, 0, 0, 1], [0, 1, 0]);
    // The include of arm_L's own group keeps nothing: arm_R is not animated.
    final (left, _) = play([
      anm(groups: [('AG_ArmLeft', 1)]),
    ]);
    expectJoint(left['arm_L']!, [0, 0, 0, 1], [0.2, 0, 0]);
    expectJoint(left['arm_R']!, [0, 0, 0, 1], [-0.25, 0, 0]);
  });

  test('kind-3 joints (boneValues) play unmirrored on their own joint', () {
    wave(
      extra: {
        'boneValues': ['tail'],
      },
    );
    final (pose, _) = play([anm()]);
    expectJoint(pose['tail']!, [0, 0, 0, 1], [0, 0, -0.6]);
    expectJoint(pose['arm_R']!, [0, -s22, 0, c22], [-0.25, 0.125, 0]);
  });

  test('a skeleton sliced without mirror indices plays it unmirrored and '
      'says so', () {
    skeleton(mirror: false);
    final (pose, problems) = play([anm()]);
    expect(problems, {'mirrored resource wave.anm played unmirrored'});
    expectJoint(pose['arm_L']!, [0, s22, 0, c22], [0.2, 0.1, 0]);
  });

  test('a mirrored SkeletonPose maps its bones the same way (0x83c200)', () {
    final (pose, problems) = play([
      resource(
        resName: symbolOf('Jesse'),
        agentResource: true,
        flags: 0x10010,
        priority: 100000,
        resLength: 4,
        values: [
          kv('float', 'contribution', [sample(-1, 1.0, 1)]),
          skeletonPose(
            ['arm_L'],
            [
              (
                0.0,
                [
                  ([0.0, s22, 0.0, c22], [1.0, 0.5, 0.0]),
                ],
                [1],
              ),
            ],
          ),
        ],
      ),
    ]);
    expect(problems, isEmpty);
    expectJoint(pose['arm_R']!, [0, -s22, 0, c22], [-0.25, 0.125, 0]);
    expectJoint(pose['arm_L']!, [0, 0, 0, 1], [0.2, 0, 0]);
  });
}

import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Mirrored playback's math (research/2026-10-14/REPORT-mirror.md): the
/// stored-space reflection (0x83c310, 0x843910) and the bone rule around it.
void main() {
  final s45 = math.sqrt(0.5);
  final c22 = math.cos(math.pi / 8), s22 = math.sin(math.pi / 8);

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

  test('the stored-space reflection negates T.x, Q.y and Q.z', () {
    final m = mirrorStored(
      JointValue(Quaternion(0.1, 0.2, 0.3, 0.927362), Vector3(1, 2, 3)),
    );
    expectJoint(m, [0.1, -0.2, -0.3, 0.927362], [-1, 2, 3]);
  });

  test('the bone rule and its inverse: R·(S·Ts), or A ⊙ Ts', () {
    final ops = JointOps(scale: 0.5, adjust: Quaternion(0, 0, s45, s45));
    final local = storedToLocal(
      JointValue(Quaternion.identity(), Vector3(1, 0, 0)),
      ops,
    );
    expectJoint(local, [0, 0, 0, 1], [0, 0.5, 0]);
    expectJoint(localToStored(local, ops), [0, 0, 0, 1], [1, 0, 0]);
    final a = Vector3(2, 1, 0);
    final nh = storedToLocal(
      JointValue(Quaternion.identity(), Vector3(1, 3, 5)),
      ops,
      nonHomogeneous: a,
    );
    expectJoint(nh, [0, 0, 0, 1], [2, 3, 0]);
    // An axis with A = 0 inverts to 0.
    expectJoint(
      localToStored(nh, ops, nonHomogeneous: a),
      [0, 0, 0, 1],
      [1, 3, 0],
    );
  });

  /// A three-joint clip: `root`, `arm_L` (S 0.2), `arm_R` (S 0.25, R 90°
  /// about Z). arm_L is at local (0.2, 0.1, 0) = stored (1, 0.5, 0) and
  /// turned 45° about Y; `extra` is merged into the pose layer's extras.
  Clip clip({Map<String, Object?> extra = const {}, bool additive = false}) =>
      Clip.parse(
        glbBytes(
          nodes: ['root', 'arm_L', 'arm_R'],
          extras: {
            'length': 1,
            'boneScale': [1, 0.2, 0.25],
            'boneRotationAdjust': [
              [0, 0, 0, 1],
              [0, 0, 0, 1],
              [0, 0, s45, s45],
            ],
            'boneAnimScale': [
              [1, 1, 1],
              [2, 1, 1],
              [1, 1, 1],
            ],
          },
          animations: [
            (
              additive ? 'c#additive' : 'c',
              {'layer': 'pose', 'additive': additive, ...extra},
              [
                (1, 'translation', [0.0], [0.2, 0.1, 0.0], 'LINEAR'),
                (1, 'rotation', [0.0], [0.0, s22, 0.0, c22], 'LINEAR'),
              ],
            ),
          ],
        ),
        name: 'c',
      );

  test('a pose value goes to the mirror joint: stored, reflected, then the '
      "mirror joint's S and R", () {
    final c = clip();
    expect(c.mirrors('arm_L'), isTrue);
    // Stored (1, 0.5, 0) → (−1, 0.5, 0) → R90z·(0.25·…) = (−0.125, −0.25, 0).
    expectJoint(
      c.sampleMirrored('arm_L', 'arm_R', 0)!,
      [0, -s22, 0, c22],
      [-0.125, -0.25, 0],
    );
    // Onto itself (a centre bone): its own S.
    expectJoint(
      c.sampleMirrored('arm_L', 'arm_L', 0)!,
      [0, -s22, 0, c22],
      [-0.2, 0.1, 0],
    );
    expect(c.sampleMirrored('arm_R', 'arm_L', 0), isNull);
    expect(c.sampleMirrored('arm_L', 'nope', 0), isNull);
  });

  test('a non-homogeneous joint is undone with A and redone by its mirror '
      'joint (A when listed, else S and R)', () {
    final c = clip(
      extra: {
        'nonHomogeneous': ['arm_L'],
      },
    );
    // Stored = (0.2/2, 0.1, 0) = (0.1, 0.1, 0) → (−0.1, 0.1, 0).
    expectJoint(
      c.sampleMirrored('arm_L', 'arm_L', 0)!,
      [0, -s22, 0, c22],
      [-0.2, 0.1, 0],
    );
    expectJoint(
      c.sampleMirrored('arm_L', 'arm_R', 0)!,
      [0, -s22, 0, c22],
      [-0.025, -0.025, 0],
    );
  });

  test('additive deltas are stored space: reflected as they are', () {
    final c = clip(additive: true);
    expect(c.mirrors('arm_L', additive: true), isTrue);
    expectJoint(
      c.sampleMirrored('arm_L', 'arm_R', 0, additive: true)!,
      [0, -s22, 0, c22],
      [-0.2, 0.1, 0],
    );
  });

  test('joints a kind-3 value drives (boneValues) are not mirrored', () {
    final c = clip(
      extra: {
        'boneValues': ['arm_L'],
      },
    );
    expect(c.mirrors('arm_L'), isFalse);
    expect(c.mirrors('arm_L', additive: true), isTrue);
    expect(clip().mirrors('arm_L'), isTrue);
  });
}

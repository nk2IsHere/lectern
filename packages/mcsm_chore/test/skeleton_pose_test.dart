import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// SkeletonPoseValue evaluation (see formats/telltale/chore-values.md,
/// "Chore `SkeletonPoseValue`"); expected values from an independent Python
/// reference.
void main() {
  final s45 = math.sqrt(0.5);
  final a = (<double>[0, 0, 0, 1], <double>[0, 1, 0]);
  final b = (<double>[s45, 0, 0, s45], <double>[0, 0, 1]);

  SkeletonPoseControl two(int ta, int tb) => SkeletonPoseControl.fromJson(
    skeletonPose(
      ['head'],
      [
        (0, [a], [ta]),
        (1, [b], [tb]),
      ],
    ),
  );

  void expectPose(
    SkeletonPoseControl p,
    double t,
    List<double> q,
    List<double> tr,
  ) {
    final v = p.sample(t)!.single;
    for (var k = 0; k < 4; k++) {
      expect(v.rotation[k], closeTo(q[k], 1e-6), reason: 'q[$k] at $t');
    }
    for (var k = 0; k < 3; k++) {
      expect(v.translation[k], closeTo(tr[k], 1e-6), reason: 't[$k] at $t');
    }
  }

  test(
    'parses the slice JSON: kind 8, homogeneous bones, per-bone tangents',
    () {
      final p = two(2, 2);
      expect(p.kind, 8);
      expect(p.name, 'SkeletonPose');
      expect(p.additive, isFalse);
      expect(p.bones.single.crc, symbolOf('head'));
      expect(p.bones.single.homogeneous, isTrue);
      expect(p.samples.map((s) => s.recip), [1.0, 1.0]);
    },
  );

  test('ends hold: the first sample before it, the last at or after it', () {
    expectPose(two(2, 2), -5, a.$1, a.$2);
    expectPose(two(2, 2), 1, b.$1, b.$2);
    expectPose(two(2, 2), 9, b.$1, b.$2);
  });

  test('linear only when both tangents are 2: lerp T, slerp Q', () {
    expectPose(two(2, 2), 0.25, [0.195090, 0, 0, 0.980785], [0, 0.75, 0.25]);
  });

  test('a stepped (1) lo sample holds whatever hi is', () {
    expectPose(two(1, 2), 0.9, a.$1, a.$2);
    expectPose(two(1, 4), 0.9, a.$1, a.$2);
  });

  test('flat (4/4) eases: zero tangents on T, the nlerp pyramid on Q', () {
    expectPose(
      two(4, 4),
      0.25,
      [0.117312, 0, 0, 0.993095],
      [0, 0.84375, 0.15625],
    );
  });

  test('linear lo, stepped hi is a spline with reflected ends (not the '
      'KeyframedValue<Transform> slerp): T linear, Q off the slerp', () {
    expectPose(two(2, 1), 0.25, [0.186106, 0, 0, 0.982530], [0, 0.75, 0.25]);
  });

  test('linear lo, flat hi', () {
    expectPose(
      two(2, 4),
      0.25,
      [0.207762, 0, 0, 0.978179],
      [0, 0.703125, 0.296875],
    );
  });

  test(
    'smooth (3) takes the neighbouring samples (own sample at the ends)',
    () {
      final c = (<double>[0, s45, 0, s45], <double>[1, 0, 0]);
      final p = SkeletonPoseControl.fromJson(
        skeletonPose(
          ['head'],
          [
            (0, [a], [3]),
            (1, [b], [3]),
            (3, [c], [3]),
          ],
        ),
      );
      expectPose(
        p,
        0.5,
        [0.402049, -0.034998, 0, 0.914949],
        [-0.0625, 0.5, 0.5625],
      );
      expectPose(
        p,
        2,
        [0.439380, 0.413518, 0, 0.797464],
        [0.5, -0.0625, 0.5625],
      );
    },
  );

  test('duplicate sample times: recip 0, the later sample from its time', () {
    final c = (<double>[0, 0, 0, 1], <double>[5, 5, 5]);
    final p = SkeletonPoseControl.fromJson(
      skeletonPose(
        ['head'],
        [
          (0, [a], [2]),
          (1, [b], [2]),
          (1, [c], [2]),
          (2, [a], [2]),
        ],
      ),
    );
    expect(p.samples[1].recip, 0);
    expectPose(p, 1, c.$1, c.$2);
  });

  test('rotations are normalised on output', () {
    final p = SkeletonPoseControl.fromJson(
      skeletonPose(
        ['head'],
        [
          (
            0,
            [
              (<double>[0, 0, 0, 2], <double>[0, 0, 0]),
            ],
            [1],
          ),
        ],
      ),
    );
    expectPose(p, 0, [0, 0, 0, 1], [0, 0, 0]);
  });

  test('a resource keeps its SkeletonPose apart from its controls', () {
    final c = ChoreData.fromJson(
      chore(
        'c.chore',
        2,
        [
          resource(
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('float', 'contribution', [sample(-1, 1.0, 1)]),
              skeletonPose(
                ['head'],
                [
                  (0, [b], [1]),
                ],
              ),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final r = c.resources.single;
    expect(r.kind, ResourceKind.blocking);
    expect(r.controls.keys, ['contribution']);
    expect(r.poses.single.bones.single.crc, symbolOf('head'));
  });
}

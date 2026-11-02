import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('nested additive masks (out.additiveMix, REPORT-transform-values)', () {
    // A low root chore's additive gesture (+2 on both joints) under a higher
    // root chore that nests an additive blocker (additive(t) = 1), keyed on
    // the blocker's own resource or on the nested chore resource.
    void setUpMask({required bool onNestedResource}) {
      final masking = kv('float', 'additive', [sample(0, 1.0), sample(4, 1.0)]);
      Map<String, Object?> res(String file, String type, {bool mask = false}) =>
          resource(
            file: file,
            typeCrc: type,
            resLength: 4,
            priority: 1,
            values: [
              kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
              if (mask) masking,
            ],
          );
      fx
        ..clip('gesture', x: 2, additive: true)
        ..clip('blocker', x: 0, additive: true)
        ..chore(
          'gesture.chore',
          chore(
            'gesture.chore',
            4,
            [anm('gesture', 1)],
            [
              ('Jesse', [0]),
            ],
          ),
        )
        ..chore(
          'off.chore',
          chore(
            'off.chore',
            4,
            [res('blocker.anm', TypeCrc.animation, mask: !onNestedResource)],
            [
              ('Jesse', [0]),
            ],
          ),
        )
        ..chore(
          'slot.chore',
          chore(
            'slot.chore',
            4,
            [res('off.chore', TypeCrc.chore, mask: onNestedResource)],
            [
              ('Jesse', [0]),
            ],
          ),
        );
    }

    double headDelta(AgentState s) =>
        s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x;

    for (final onNested in [false, true]) {
      test(
        'a blocker nested in a higher root chore masks a lower root chore\'s '
        'additive layer (${onNested ? 'the nested chore resource\'s' : 'its own'} '
        'additive curve)',
        () {
          setUpMask(onNestedResource: onNested);
          final e = engine()..play('gesture.chore', priority: -1000);
          expect(
            headDelta(playTo(e, 'slot.chore', 1, priority: -499)['Jesse']!),
            closeTo(0, 1e-9),
          );
          // Without the blocker the gesture shows (+2 through the head's
          // bone scale S = 0.5).
          final bare = engine();
          expect(
            headDelta(playTo(bare, 'gesture.chore', 1)['Jesse']!),
            closeTo(1, 1e-6),
          );
        },
      );
    }
  });

  // 0x9e7da6: the mask's w[bone] is the bone mask · contribution, so a
  // resource with additive(t) = 1 masks the lower additives on bones its
  // clip doesn't animate too (Ep105 skM1_idle_reggieSurpriseA, a face-only
  // style idle, hides a body gesture of the guards idle [ORACLE]).
  test('a masking resource masks lower additives on bones its clip lacks', () {
    fx
      ..clip('gesture', x: 2, additive: true)
      ..clip('face', joints: [0], length: 4, keys: [(0, 0.0), (4, 0.0)])
      ..chore(
        'gesture.chore',
        chore(
          'gesture.chore',
          4,
          [anm('gesture', 1)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'mood.chore',
        chore(
          'mood.chore',
          4,
          [
            resource(
              file: 'face.anm',
              typeCrc: TypeCrc.animation,
              resLength: 4,
              priority: 1,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
                kv('float', 'additive', [sample(0, 1.0), sample(4, 1.0)]),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine()..play('gesture.chore', priority: -1000);
    final s = playTo(e, 'mood.chore', 1, priority: -600)['Jesse']!;
    expect(
      s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x,
      closeTo(0, 1e-9),
    );
  });

  // The ChoreAgentInst's pose mixer composes the additive layers of one
  // priority in its list order (0x6b3710): a chore's resources go in at
  // once in reverse resource order, and one that becomes active later goes
  // after those already active [ORACLE 2026-10-29, Ep105 cs_freeFalling_8:
  // Isa's lookRight (31) composes under her lookUpNoEyes (28, 30)].
  group('equal-priority additives compose in the pose mixer order', () {
    final s30 = math.sin(math.pi / 12), c30 = math.cos(math.pi / 12);
    Quaternion mul(Quaternion a, Quaternion b) => Quaternion(
      a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
      a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
      a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
      a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    );
    final yaw = Quaternion(0, s30, 0, c30), pitch = Quaternion(s30, 0, 0, c30);
    final late = [sample(0, 0.0), sample(1, 0.0), sample(1.01, 1.0)];
    // The head's additive part: absolute⁻¹ · pose.
    Quaternion added(AgentState s) {
      final a = s.absolutePose['head']!.rotation, p = s.pose['head']!.rotation;
      return mul(a.conjugated(), p);
    }

    void expectQ(Quaternion got, Quaternion want) {
      final d =
          (got.x * want.x + got.y * want.y + got.z * want.z + got.w * want.w)
              .abs();
      expect(d, closeTo(1, 1e-6), reason: '$got vs $want');
    }

    void setUpChore({required bool yawLate}) {
      fx
        ..clip(
          'yaw',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [yaw.x, yaw.y, yaw.z, yaw.w],
        )
        ..clip(
          'pitch',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [pitch.x, pitch.y, pitch.z, pitch.w],
        )
        ..chore(
          'g.chore',
          chore(
            'g.chore',
            4,
            [
              anm('yaw', 340, contribution: yawLate ? late : const []),
              anm('pitch', 340, contribution: yawLate ? const [] : late),
            ],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
    }

    test('both from the start: reverse resource order', () {
      fx
        ..clip(
          'yaw',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [yaw.x, yaw.y, yaw.z, yaw.w],
        )
        ..clip(
          'pitch',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [pitch.x, pitch.y, pitch.z, pitch.w],
        )
        ..chore(
          'g.chore',
          chore(
            'g.chore',
            4,
            [anm('yaw', 340), anm('pitch', 340)],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(pitch, yaw));
    });

    test('the first resource active later goes after the second', () {
      setUpChore(yawLate: true);
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(pitch, yaw));
    });

    test('the second resource active later goes after the first', () {
      setUpChore(yawLate: false);
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(yaw, pitch));
    });
  });
}

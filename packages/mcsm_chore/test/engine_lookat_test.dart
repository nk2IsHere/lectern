import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('look-at resources (Procedural_LookAt, REPORT-lookat §2.3)', () {
    // An additive head clip: +1 at t = 0 → 0 at t = 1 (length 1), played by
    // the X axis chore; the eyes chore holds the look-at (LR ±45).
    // The target is a slice agent: a look-at whose target names no agent
    // when its chore plays never aims (see 'a target missing at the play').
    void setUpLookAt({
      String host = 'head',
      bool rotateHost = false,
      bool privateNode = true,
      String target = 'Reuben',
    }) {
      fx.clip(
        'look',
        additive: true,
        joints: [1],
        length: 1,
        keys: [(0, 1.0), (1, 0.0)],
      );
      fx.chore(
        'axisx.chore',
        chore(
          'axisx.chore',
          1,
          [
            resource(
              file: 'look.anm',
              typeCrc: TypeCrc.animation,
              resLength: 1,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
              ],
            ),
          ],
          [
            ('default', [0]),
          ],
        ),
      );
      Map<String, Object?> prop(String name, String type, Object? v) => {
        'type': type,
        'key': sym(symbolOf(name), name),
        'value': v,
      };
      fx.chore(
        'eyes.chore',
        chore(
          'eyes.chore',
          1,
          [
            resource(
              resName: '7777777777777777',
              typeCrc: TypeCrc.lookAt,
              resLength: 1,
              priority: 2,
              props: [
                prop('Target Agent', 'String', target),
                prop('Host Agent Node', 'String', host),
                prop('Maximum Per Second Angle Increment', 'float', 0.0),
                prop('Rotate Host Node', 'bool', rotateHost),
                prop('Use Private Node', 'bool', privateNode),
                prop(
                  'Compute Stage',
                  'Procedural_LookAt::EnumLookAtComputeStage',
                  {'mVal': 2},
                ),
                prop('Constraints', 'DCArray<Procedural_LookAt::Constraint>', [
                  {
                    'mMaxLeftRight': 45.0,
                    'mMinLeftRight': -45.0,
                    'mMaxUp': 20.0,
                    'mMinUp': -20.0,
                  },
                ]),
                prop('X Axis Chore', 'AnimOrChore', {
                  'mhAnim': {r'$handle': '0000000000000000'},
                  'mhChore': {r'$handle': '1234', 'file': 'axisx.chore'},
                }),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    }

    /// The head's additive offset (pose − absolute pose) along x.
    double headDelta(AgentState s) =>
        s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x;

    test('the solver steers the axis chore: 45° left (x = 1) plays the clip '
        'at its end (0), 45° right (x = −1) at its start (+1)', () {
      setUpLookAt();
      final left = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
      expect(
        headDelta(playTo(left, 'eyes.chore', 0.1)['Jesse']!),
        closeTo(0, 1e-6),
      );
      final right = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      expect(
        headDelta(playTo(right, 'eyes.chore', 0.1)['Jesse']!),
        greaterThan(0.1),
      );
    });

    // The look-at's Target Agent goes through the chore's remap, as the
    // eyes chores' generic targets become the owner's look-at target.
    test('the look-at target resolves through the play remap', () {
      setUpLookAt(target: 'T');
      final targets = <String>[];
      final e = engine()
        ..lookAtInput = (_, spec) {
          targets.add(spec.targetAgent);
          return Vector3(1, 0, 1);
        };
      e.play('eyes.chore', priority: 100, remap: {'T': 'Reuben'});
      e.advance(1 / 30);
      e.evaluate();
      expect(targets.toSet(), {'Reuben'});
    });

    // A look-at whose remapped target names no agent when its chore plays
    // stays inert for the controller's life, even when the world can answer
    // for that name [ORACLE ep107 BadlandsTownExcavatedDawn].
    test(
      'a target missing at the play never aims, whatever the world says',
      () {
        setUpLookAt(target: 'T');
        final asked = <String>[];
        final e = engine()
          ..lookAtInput = (_, spec) {
            asked.add(spec.targetAgent);
            return Vector3(1, 0, 1);
          };
        final s = playTo(e, 'eyes.chore', 0.2)['Jesse']!;
        expect(asked, isEmpty);
        expect(e.lookAtSolutions['Jesse'], isNull);
        // Never solved, the axis chore adds nothing to the head.
        expect(headDelta(s), closeTo(0, 1e-9));
        expect(e.problems.where((p) => p.contains('look-at target')), isEmpty);
      },
    );

    test('a missing target keeps the last axis times (Review Focus 1)', () {
      setUpLookAt();
      Vector3? input = Vector3(-1, 0, 1);
      final e = engine()..lookAtInput = (_, _) => input;
      final before = headDelta(playTo(e, 'eyes.chore', 0.1)['Jesse']!);
      input = null;
      e.advance(1 / 30);
      expect(headDelta(e.evaluate()['Jesse']!), closeTo(before, 1e-9));
    });

    test(
      'a host without the head node is skipped and named (Review Focus 2)',
      () {
        setUpLookAt(host: 'jaw');
        final e = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
        final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
        expect(headDelta(s), closeTo(0, 1e-9));
        expect(e.problems.where((p) => p.contains('jaw')), hasLength(1));
      },
    );

    test('each solution is kept per agent and Compute Stage', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
      playTo(e, 'eyes.chore', 0.1);
      final s = e.lookAtSolutions['Jesse']![2]!;
      expect(s.yawC, closeTo(45, 1e-4));
      expect(s.x, closeTo(1, 1e-6));
    });

    test('a target that doesn\'t resolve is named once (Review Focus 1; '
        'final review I2)', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => null;
      playTo(e, 'eyes.chore', 0.2);
      expect(
        e.problems.where((p) => p.contains('look-at target Reuben')),
        hasLength(1),
      );
    });

    // Rotate Host Node with Use Private Node: the host
    // turns under a private node by qY(yawC)·qX(−pitchC); the axis chores
    // still play; the absolute pose (stage 0's source) doesn't see it.
    test('Rotate Host Node turns the host under its private node', () {
      setUpLookAt();
      final plain = playTo(
        engine()..lookAtInput = (_, _) => Vector3(-1, 0.5, 1),
        'eyes.chore',
        0.1,
      )['Jesse']!;
      setUpLookAt(rotateHost: true);
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0.5, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(e.problems.where((p) => p.contains('Rotate Host')), isEmpty);
      final sol = e.lookAtSolutions['Jesse']![2]!;
      expect(sol.yawC, closeTo(-45, 1e-4));
      expect(sol.pitchC, closeTo(19.4712, 1e-3));
      final q = lookAtHostRotation(sol);
      final p = Quaternion(q[0], q[1], q[2], q[3]);
      final want = p * plain.pose['head']!.rotation;
      final got = s.pose['head']!.rotation;
      for (final (a, b) in [
        (got.x, want.x),
        (got.y, want.y),
        (got.z, want.z),
        (got.w, want.w),
      ]) {
        expect(a, closeTo(b, 1e-6));
      }
      final t = JointOps.rotate(p, plain.pose['head']!.translation);
      expect((s.pose['head']!.translation - t).length, closeTo(0, 1e-6));
      expect(
        s.absolutePose['head']!.rotation.w,
        plain.absolutePose['head']!.rotation.w,
      );
    });

    test('a private node blends from rest by the contribution and is at '
        'rest once its look-at ends (Lluna in tunnelTalk2_9)', () {
      setUpLookAt(rotateHost: true);
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      e.play('eyes.chore', priority: 100);
      e.advance(1 / 30);
      final c = e.playing.single.controller;
      var s = e.evaluate()['Jesse']!;
      final full = s.pose['head']!.rotation.y;
      expect(full.abs(), greaterThan(0.1));
      c.ownContribution = 0.5;
      e.advance(1 / 30);
      s = e.evaluate()['Jesse']!;
      final half = s.pose['head']!.rotation.y;
      expect(half.abs(), greaterThan(0.05));
      expect(half.abs(), lessThan(full.abs() - 0.05));
      c.kill();
      e.advance(1 / 30);
      s = e.evaluate()['Jesse']!;
      expect(s.pose['head']!.rotation.y, closeTo(0, 1e-9));
    });

    test('a Rotate Host Node look-at that fails to solve posts identity', () {
      setUpLookAt(rotateHost: true);
      Vector3? input = Vector3(-1, 0, 1);
      final e = engine()..lookAtInput = (_, _) => input;
      final turned = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(turned.pose['head']!.rotation.y, isNot(closeTo(0, 1e-3)));
      input = null;
      e.advance(1 / 30);
      final s = e.evaluate()['Jesse']!;
      expect(s.pose['head']!.rotation.y, closeTo(0, 1e-9));
    });

    test('the private rotation is qY(yaw)·qX(−pitch) (SetEuler)', () {
      final q = lookAtHostRotation(LookAtSolution(0, 0, 90, 0, 1, 0));
      expect(q[1], closeTo(math.sqrt1_2, 1e-7));
      expect(q[3], closeTo(math.sqrt1_2, 1e-7));
      final up = lookAtHostRotation(LookAtSolution(0, 0, 0, 90, 0, 1));
      // Pitching up turns +Z toward +Y: a rotation about −X.
      expect(up[0], closeTo(-math.sqrt1_2, 1e-7));
    });

    test('Rotate Host Node without a private node is named as unsupported; '
        'the axis chores still play', () {
      setUpLookAt(rotateHost: true, privateNode: false);
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(
        e.problems.where((p) => p.contains('Rotate Host Node')),
        hasLength(1),
      );
      expect(headDelta(s), greaterThan(0.1));
    });

    test('the absolute pose leaves additive layers out', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(s.absolutePose['head']!.translation.x, closeTo(0, 1e-9));
    });
  });
}

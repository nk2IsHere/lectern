import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  _singleEntryFastPath();
  MixEntry<double> e(
    double v, {
    int priority = 0,
    double weight = 1,
    double additiveMix = 1,
    bool additive = false,
  }) => MixEntry(
    v,
    priority: priority,
    weight: weight,
    additiveMix: additiveMix,
    additive: additive,
  );
  double mix(List<MixEntry<double>> es, [double base = 0]) =>
      mixValues(es, base, const FloatOps());

  test('equal priorities average by weight', () {
    expect(mix([e(2), e(4)]), 3);
    expect(mix([e(2, weight: 0.5), e(4, weight: 0.5)], 10), closeTo(6.5, 1e-9));
  });

  test('a full-weight higher priority replaces the lower', () {
    expect(mix([e(1, priority: 1), e(5, priority: 10)]), 5);
  });

  test('a partial higher priority lerps over the lower', () {
    expect(
      mix([e(1, priority: 1), e(5, priority: 10, weight: 0.25)]),
      closeTo(0.25 * 5 + 0.75 * 1, 1e-9),
    );
  });

  test('a zero-weight entry is ignored; nothing left gives the base', () {
    expect(mix([e(7, weight: 0), e(1)]), 1);
    expect(mix([e(7, weight: 1e-6)], 3), 3);
  });

  test('additive layers add their weighted delta after the pose', () {
    expect(mix([e(1), e(2, additive: true, weight: 0.5)]), 2);
  });

  test(
    'an additive blocker (mask 1, weight 1) hides lower additive layers',
    () {
      expect(
        mix([
          e(1),
          e(0, priority: 50, additiveMix: 0, additive: true),
          e(2, priority: 10, additive: true),
        ]),
        1,
      );
      // At weight 0.5 it lets half the lower delta through: 1 + 0.5·2.
      expect(
        mix([
          e(1),
          e(0, priority: 50, additiveMix: 0, weight: 0.5, additive: true),
          e(2, priority: 10, additive: true),
        ]),
        closeTo(2, 1e-9),
      );
    },
  );

  test('strings: the highest priority with weight wins', () {
    final es = [
      MixEntry('low', priority: 1),
      MixEntry('high', priority: 9),
      MixEntry('muted', priority: 20, weight: 0),
    ];
    expect(mixValues(es, 'base', const StepOps<String>()), 'high');
    expect(mixValues(<MixEntry<String>>[], 'base', const StepOps()), 'base');
  });

  test('quaternions: q and −q at equal weight give q (sign alignment)', () {
    final q = Quaternion.axisAngle(Vector3(0, 0, 1), 0.7);
    final r = mixValues(
      [
        MixEntry(JointValue(q, Vector3.zero())),
        MixEntry(JointValue(-q, Vector3.zero())),
      ],
      JointValue.identity(),
      const JointOps(),
    );
    expect(r.rotation.w, closeTo(q.w, 1e-6));
    expect(r.rotation.z, closeTo(q.z, 1e-6));
  });

  test('a zero rotation leaves the mixer as identity, its translation kept '
      '(0x9ed610; ORACLE 2026-10-18)', () {
    for (final w in [1.0, 0.5]) {
      final r = mixValues(
        [
          MixEntry(
            JointValue(Quaternion(0, 0, 0, 0), Vector3(1, 2, 3)),
            weight: w,
          ),
        ],
        JointValue.identity(),
        const JointOps(),
      );
      expect(
        [r.rotation.x, r.rotation.y, r.rotation.z, r.rotation.w],
        [0, 0, 0, 1],
      );
      expect(r.translation.x, isNot(isNaN));
    }
  });

  test('an additive zero rotation adds no rotation at any weight (0x83c310; '
      'cam_camCutscene_driveSlow_add, ORACLE 2026-11-01)', () {
    final q = Quaternion.axisAngle(Vector3(0, 1, 0), 0.47);
    for (final w in [1.0, 0.6]) {
      final r = mixValues(
        [
          MixEntry(JointValue(q, Vector3.zero())),
          MixEntry(
            JointValue(Quaternion(0, 0, 0, 0), Vector3(0.001, 0, 0)),
            weight: w,
            additive: true,
          ),
        ],
        JointValue.identity(),
        const JointOps(),
      );
      for (final (a, b) in [
        (r.rotation.x, q.x),
        (r.rotation.y, q.y),
        (r.rotation.z, q.z),
        (r.rotation.w, q.w),
      ]) {
        expect(a, closeTo(b, 1e-6));
      }
    }
  });

  test('additive joints compose in stored space: T + Q·Ta, Q ⊗ Qa', () {
    final q = Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2);
    final qa = Quaternion.axisAngle(Vector3(1, 0, 0), 0.4);
    final r = mixValues(
      [
        MixEntry(JointValue(q, Vector3(1, 0, 0))),
        MixEntry(JointValue(qa, Vector3(1, 0, 0)), additive: true),
      ],
      JointValue.identity(),
      const JointOps(),
    );
    // Q·(1,0,0) with Q = 90° about z is (0,1,0).
    expect(r.translation.x, closeTo(1, 1e-6));
    expect(r.translation.y, closeTo(1, 1e-6));
    final want = JointOps.mul(q, qa);
    expect(r.rotation.x, closeTo(want.x, 1e-6));
    expect(r.rotation.w, closeTo(want.w, 1e-6));
  });

  test('pose: a bone mask of 0 on joint 0 leaves the lower layer there', () {
    JointValue at(double x) =>
        JointValue(Quaternion.identity(), Vector3(x, 0, 0));
    final low = PoseEntry([at(1), at(1)], priority: 1);
    final high = PoseEntry([at(9), at(9)], priority: 10, boneMask: [0, 1]);
    final p = mixPose([low, high], [at(0), at(0)]);
    expect(p[0].translation.x, 1);
    expect(p[1].translation.x, 9);
  });

  test('pose: joints an entry has no value for fall through', () {
    final p = mixPose(
      [
        PoseEntry([null, JointValue(Quaternion.identity(), Vector3(5, 0, 0))]),
      ],
      [JointValue.identity(), JointValue.identity()],
    );
    expect(p[0].translation.x, 0);
    expect(p[1].translation.x, 5);
  });

  group('parts: a mixer that enters another mixer', () {
    // combine (0x9ed2d0; the float mixer 0x926aa0 alike): the lowest group
    // is the base, each higher group lerps in by its weight / the maximum
    // weight, and the output weight is that maximum (REPORT-transform-
    // values §3).
    test('main lerps the groups bottom-up by w / maxW; coverage is maxW', () {
      final p = mixParts([e(2, weight: 0.5)], const FloatOps());
      expect((p.main, p.coverage), (2.0, 0.5));
      expect(finishMix(p, 10.0, const FloatOps()), 6);
      final two = mixParts([
        e(4, priority: 9, weight: 0.5),
        e(2, weight: 0.5),
      ], const FloatOps());
      expect(two.coverage, 0.5);
      expect(two.main, closeTo(4, 1e-9));
    });

    // A chore faded to w: its high-priority blocking (w) and a low clip
    // mover (w·c) inside it — the chore's contribution cancels within, and
    // only scales the output (Zombie06 in cs_reubenChoice_6's crossfade was
    // dragged towards the clip mover's origin).
    test('a faded chore\'s groups keep their relative order: the top group '
        'at the maximum weight wins outright', () {
      final p = mixParts([
        e(211, priority: 100000, weight: 0.5),
        e(0, priority: 1, weight: 0.35),
      ], const FloatOps());
      expect(p.main, closeTo(211, 1e-9));
      expect(p.coverage, 0.5);
    });

    test('a nested result is one entry at the outer priority', () {
      final inner = mixParts([e(5, weight: 0.5)], const FloatOps());
      final outer = mixValues(
        [e(1, priority: 1), ...inner.entries(priority: 10)],
        0.0,
        const FloatOps(),
      );
      expect(outer, closeTo(0.5 * 5 + 0.5 * 1, 1e-9));
    });

    test('nested additive deltas pass through, masked', () {
      final inner = mixParts([
        e(2, additive: true, weight: 0.5),
      ], const FloatOps());
      expect(inner.main, isNull);
      final outer = mixValues(
        [e(1), ...inner.entries(priority: 10, mask: 0.5)],
        0.0,
        const FloatOps(),
      );
      expect(outer, closeTo(1 + 0.5 * 2 * 0.5, 1e-9));
    });

    test('a nested mixer\'s mask reaches the outer mixer\'s lower additive '
        'layers: out.additiveMix = Π group minima (REPORT-transform-values, '
        '0x9ed2d0)', () {
      final blocker = mixParts([
        e(0, priority: 5, additiveMix: 0, additive: true),
      ], const FloatOps());
      expect(blocker.additiveMix, 0);
      expect(
        mix([e(1), ...blocker.entries(priority: 10), e(2, additive: true)]),
        1,
      );
      // Under a half bone mask it lets half the lower delta through.
      expect(
        mix([
          e(1),
          ...blocker.entries(priority: 10, mask: 0.5),
          e(2, additive: true),
        ]),
        closeTo(2, 1e-9),
      );
    });

    test('the outer resource\'s own additiveMix multiplies the nested one '
        '(r.additiveMix · ctrl.additiveMix)', () {
      final plain = mixParts([
        e(0, priority: 5, additive: true),
      ], const FloatOps());
      expect(plain.additiveMix, 1);
      expect(
        mix([
          e(1),
          ...plain.entries(priority: 10, additiveMix: 0),
          e(2, additive: true),
        ]),
        1,
      );
    });

    test('a nested non-additive mask at weight 0.5 halves a lower additive: '
        'the group minimum uses the entry\'s weight, not coverage × mask '
        '(final review I1)', () {
      final mood = mixParts([
        e(3, priority: 5, weight: 0.5, additiveMix: 0),
      ], const FloatOps());
      expect(mood.additiveMix, 0.5);
      // Main: lerp(1, 3, 0.5) = 2; the lower +2 additive × 0.5 = 1.
      expect(
        mix([e(1), ...mood.entries(priority: 10), e(2, additive: true)]),
        closeTo(3, 1e-9),
      );
    });

    test('a fading nested chore masks the lower additive layers at its '
        'resource controller\'s contribution (0x9ed610 w = mask · '
        'contribution · wParent): Gabriel\'s look-at shows through the '
        'fading sword lunge', () {
      final lunge = mixParts([e(3, priority: 5)], const FloatOps());
      // The outer resource's additive(t) = 1 (ctrl.additiveMix 0) at 0.45
      // contribution: the main lerps in at 0.45, the lower +2 additive
      // keeps 1 − 0.45 of itself.
      expect(
        mix([
          e(1),
          ...lunge.entries(priority: 10, mask: 0.45, additiveMix: 0),
          e(2, additive: true),
        ]),
        closeTo(1 + 0.45 * 2 + 2 * 0.55, 1e-9),
      );
      // The mask scale is the controller's own weight; the bone mask stays
      // 1, so the main lerps in fully while the mask follows the fade.
      expect(
        mix([
          e(1),
          ...lunge.entries(priority: 10, additiveMix: 0, maskScale: 0.45),
          e(2, additive: true),
        ]),
        closeTo(3 + 2 * 0.55, 1e-9),
      );
    });

    test('nothing live: no parts', () {
      final p = mixParts([e(3, weight: 0)], const FloatOps());
      expect((p.main, p.coverage, p.additive), (null, 0.0, null));
      expect(p.entries(priority: 1), isEmpty);
    });
  });

  group('strings and bools (0x92c5d0 / 0x9253d0)', () {
    String pick(List<MixEntry<String>> es) =>
        mixValues(es, 'base', const StepOps<String>());

    test('within a priority the last kept entry wins', () {
      expect(
        pick([MixEntry('a', priority: 5), MixEntry('b', priority: 5)]),
        'b',
      );
    });

    test('the highest group with weight ≥ 0.5 × the largest wins', () {
      expect(
        pick([
          MixEntry('hi', priority: 9, weight: 0.6),
          MixEntry('lo', priority: 1),
        ]),
        'hi',
      );
      expect(
        pick([
          MixEntry('hi', priority: 9, weight: 0.4),
          MixEntry('lo', priority: 1),
        ]),
        'lo',
      );
    });

    test('weights compare with the largest group (here the middle one)', () {
      expect(
        pick([
          MixEntry('top', priority: 9, weight: 0.1),
          MixEntry('mid', priority: 5, weight: 0.3),
          MixEntry('low', priority: 1, weight: 0.05),
        ]),
        'mid',
      );
    });

    test(
      'a full-weight group stops processing; additive strings never show',
      () {
        final p = mixParts([
          MixEntry('add', priority: 20, additive: true),
          MixEntry('full', priority: 10),
          MixEntry('below', priority: 1, weight: 0.9),
        ], const StepOps<String>());
        expect((p.main, p.coverage), ('full', 1.0));
      },
    );

    test('coverage is the largest group weight', () {
      final p = mixParts([
        MixEntry('a', priority: 3, weight: 0.3),
      ], const StepOps<String>());
      expect((p.main, p.coverage), ('a', 0.3));
      expect(pick([MixEntry('x', weight: 0)]), 'base');
    });
  });

  group('handles (AnimationMixer<Handle<T>>, 0x8f16b0)', () {
    String pick(List<MixEntry<String>> es) =>
        mixValues(es, 'base', const StepOps<String>(topGroup: true));

    test('the highest live group wins at any weight', () {
      expect(
        pick([
          MixEntry('lens_100mm', priority: 1000, weight: 0.1),
          MixEntry('lens_70mm', priority: 10),
        ]),
        'lens_100mm',
      );
      expect(
        pick([
          MixEntry('dead', priority: 1000, weight: 0.000001),
          MixEntry('lens_70mm', priority: 10),
        ]),
        'lens_70mm',
      );
    });

    test('within a priority the last kept entry wins; coverage is the '
        'largest group weight', () {
      final p = mixParts([
        MixEntry('a', priority: 5, weight: 0.2),
        MixEntry('b', priority: 5, weight: 0.1),
        MixEntry('low', priority: 1, weight: 0.6),
      ], const StepOps<String>(topGroup: true));
      expect((p.main, p.coverage), ('b', 0.6));
    });
  });

  group('Location Info (AnimationMixer<LocationInfo>, 0x92d470)', () {
    Object? pick(List<MixEntry<Object?>> es) =>
        mixParts(es, const LocationOps()).main;

    test('a higher group takes the attachment only at full weight '
        '(exe: the gladiator idle over the Slab book idle)', () {
      for (final w in [0.1, 0.49, 0.51, 0.9]) {
        expect(
          pick([
            MixEntry<Object?>('slab', priority: 0),
            MixEntry<Object?>('gladiator', priority: 5, weight: w),
          ]),
          'slab',
        );
      }
      expect(
        pick([
          MixEntry<Object?>('slab', priority: 0),
          MixEntry<Object?>('gladiator', priority: 5),
        ]),
        'gladiator',
      );
    });

    test('a full group that masks the additive (additive curve 1) ends the '
        'walk: the chores above it give nothing', () {
      expect(
        pick([
          MixEntry<Object?>('freewalk', priority: -1000, additiveMix: 0),
          MixEntry<Object?>('gladiator', priority: -999),
        ]),
        'freewalk',
      );
      // In one group the last entry is the group's value.
      expect(
        pick([
          MixEntry<Object?>('freewalk', priority: -1000, additiveMix: 0),
          MixEntry<Object?>('gladiator', priority: -1000),
        ]),
        'gladiator',
      );
    });

    test('with no full group the last group walked stands', () {
      expect(
        pick([
          MixEntry<Object?>('low', priority: 0, weight: 0.4),
          MixEntry<Object?>('high', priority: 5, weight: 0.2),
        ]),
        'high',
      );
    });
  });
}

// perf (episode): one live entry takes a fast path; it must give exactly
// what the general mix gives (the same float operations, bit for bit).
void _singleEntryFastPath() {
  test('a single entry mixes exactly as the general path', () {
    final rnd = math.Random(7);
    List<double> bits(Object? v) => switch (v) {
      final JointValue j => [...j.translation.storage, ...j.rotation.storage],
      final double d => [d],
      null => const [],
      _ => throw StateError('$v'),
    };
    void same<T>(MixEntry<T> entry, MixOps<T> ops) {
      final fast = mixParts([entry], ops);
      final general = mixPartsGeneral([entry], ops);
      expect(fast.hasMain, general.hasMain);
      expect(fast.hasAdditive, general.hasAdditive);
      expect(fast.coverage, general.coverage);
      expect(fast.additiveMix, general.additiveMix);
      if (fast.main is String || general.main is String) {
        expect(fast.main, general.main);
      } else {
        expect(bits(fast.main), bits(general.main));
        expect(bits(fast.additive), bits(general.additive));
      }
    }

    for (var i = 0; i < 2000; i++) {
      final weight = switch (i % 4) {
        0 => rnd.nextDouble() * 2,
        1 => 1.0,
        2 => rnd.nextDouble() * 1e-4,
        _ => rnd.nextDouble(),
      };
      final additive = rnd.nextBool();
      final additiveMix = rnd.nextDouble();
      final mask = rnd.nextDouble();
      final q = Quaternion(
        rnd.nextDouble() - 0.5,
        rnd.nextDouble() - 0.5,
        rnd.nextDouble() - 0.5,
        rnd.nextDouble() - 0.5,
      )..normalize();
      final t = Vector3(rnd.nextDouble(), rnd.nextDouble(), rnd.nextDouble());
      same(
        MixEntry(
          JointValue(q, t),
          priority: rnd.nextInt(5),
          weight: weight,
          additiveMix: additiveMix,
          maskWeight: mask,
          additive: additive,
        ),
        const JointOps(),
      );
      same(
        MixEntry(
          rnd.nextDouble() * 10,
          priority: rnd.nextInt(5),
          weight: weight,
          additiveMix: additiveMix,
          maskWeight: mask,
          additive: additive,
        ),
        const FloatOps(),
      );
      same(
        MixEntry(
          'v$i',
          priority: rnd.nextInt(5),
          weight: weight,
          additiveMix: additiveMix,
          maskWeight: mask,
          additive: additive,
        ),
        const StepOps<String>(),
      );
    }
  });
}

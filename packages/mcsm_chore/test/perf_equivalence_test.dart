// perf (TownFair chore phase): the allocation-light mixer, the bound clip
// joints, the joint-indexed poses and the cached chore-layer names must give
// exactly what the code they replace gave — bit for bit, in the same order.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  _mixer();
  _clips();
  _engine();
  _choreNames();
}

List<double> _bits(Object? v) => switch (v) {
  final JointValue j => [...j.translation.storage, ...j.rotation.storage],
  final double d => [d],
  null => const [],
  _ => throw StateError('$v'),
};

void _mixer() {
  test('mixParts gives the reference mix for any entries', () {
    final rnd = math.Random(11);
    void same<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
      final got = mixParts(entries, ops);
      final (hasMain, main, coverage, hasAdditive, additive, additiveMix) =
          _referenceMix(entries, ops);
      expect(got.hasMain, hasMain);
      expect(got.hasAdditive, hasAdditive);
      expect(got.coverage, coverage);
      expect(got.additiveMix, additiveMix);
      if (got.main is String || main is String) {
        expect(got.main, main);
      } else {
        expect(_bits(got.main), _bits(main));
        expect(_bits(got.additive), _bits(additive));
      }
    }

    double weight(int i) => switch (rnd.nextInt(6)) {
      0 => rnd.nextDouble() * 2,
      5 => i.isEven ? double.nan : 1e-5,
      1 => 1.0,
      2 => rnd.nextDouble() * 1e-4,
      3 => 0.0,
      _ => rnd.nextDouble(),
    };
    for (var i = 0; i < 3000; i++) {
      final n = rnd.nextInt(7);
      // Few priorities, so groups and ties are common; sometimes already
      // in mixing order.
      final sorted = rnd.nextInt(3) == 0;
      final priorities = [for (var k = 0; k < n; k++) rnd.nextInt(4) * 10]
        ..sort((a, b) => sorted ? b - a : 0);
      final joints = <MixEntry<JointValue>>[];
      final floats = <MixEntry<double>>[];
      final steps = <MixEntry<String>>[];
      for (var k = 0; k < n; k++) {
        final w = weight(i);
        final additive = rnd.nextInt(3) == 0;
        final additiveMix = rnd.nextBool() ? 1.0 : rnd.nextDouble();
        final mask = rnd.nextBool() ? w : rnd.nextDouble();
        final q = Quaternion(
          rnd.nextDouble() - 0.5,
          rnd.nextDouble() - 0.5,
          rnd.nextDouble() - 0.5,
          rnd.nextDouble() - 0.5,
        )..normalize();
        final t = Vector3(
          rnd.nextDouble(),
          rnd.nextDouble(),
          -rnd.nextDouble(),
        );
        joints.add(
          MixEntry(
            JointValue(q, t),
            priority: priorities[k],
            weight: w,
            additiveMix: additiveMix,
            maskWeight: mask,
            additive: additive,
          ),
        );
        floats.add(
          MixEntry(
            rnd.nextDouble() * 10 - 5,
            priority: priorities[k],
            weight: w,
            additiveMix: additiveMix,
            maskWeight: mask,
            additive: additive,
          ),
        );
        steps.add(
          MixEntry(
            's$k',
            priority: priorities[k],
            weight: w,
            additiveMix: additiveMix,
            maskWeight: mask,
            additive: additive,
          ),
        );
      }
      same(joints, const JointOps());
      same(joints, JointOps(scale: 2, adjust: Quaternion(0, 0, 0.6, 0.8)));
      same(floats, const FloatOps());
      same(steps, const StepOps<String>());
    }
  });

  test('entries and addEntriesTo give the same entries', () {
    final p = mixParts([
      MixEntry(1.0, weight: 0.5),
      MixEntry(2.0, weight: 0.7, additive: true),
    ], const FloatOps());
    final a = p.entries(priority: 3, mask: 0.5, additiveMix: 0.25);
    final b = p.addEntriesTo([], priority: 3, mask: 0.5, additiveMix: 0.25);
    expect(b.length, a.length);
    for (var i = 0; i < a.length; i++) {
      expect(
        (
          b[i].value,
          b[i].priority,
          b[i].weight,
          b[i].maskWeight,
          b[i].additiveMix,
          b[i].additive,
        ),
        (
          a[i].value,
          a[i].priority,
          a[i].weight,
          a[i].maskWeight,
          a[i].additiveMix,
          a[i].additive,
        ),
      );
    }
  });
}

void _clips() {
  test('a bound clip joint samples as the clip does by name', () {
    final s = math.sqrt1_2;
    final c = Clip.parse(
      glbBytes(
        nodes: ['root', 'arm', 'hand'],
        extras: {'length': 2.0},
        animations: [
          (
            'walk',
            {'layer': 'pose', 'additive': false, 'space': 'local'},
            [
              (
                1,
                'translation',
                [0, 0.5, 2],
                [0, 0, 0, 1, 2, 3, 2, 4, 6],
                'LINEAR',
              ),
              (1, 'rotation', [0, 2], [0, 0, 0, 1, 0, 0, s, s], 'LINEAR'),
              (2, 'rotation', [0, 1], [0, 0, 0, 1, 0, s, 0, -s], 'STEP'),
            ],
          ),
          (
            'walk_add',
            {'layer': 'pose', 'additive': true, 'space': 'stored'},
            [
              (0, 'translation', [0, 1], [-0.0, 0, 0, 1, 1, 1], 'LINEAR'),
            ],
          ),
        ],
      ),
      name: 'walk',
    );
    // A skeleton that lacks 'hand' and orders joints differently.
    final index = {'arm': 0, 'root': 1};
    final (pose, add) = c.bind(index, (j) => index[j]);
    expect(
      [for (final j in pose) (j.name, j.joint)],
      [
        for (final n in c.pose.keys)
          if (index[n] != null) (n, index[n]),
      ],
    );
    expect(
      [for (final j in add) j.name],
      [
        for (final n in c.additive.keys)
          if (index[n] != null) n,
      ],
    );
    expect(identical(c.bind(index, (j) => index[j]).$1, pose), isTrue);
    for (final t in [-1.0, 0.0, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0]) {
      for (final j in pose) {
        expect(_bits(c.sampleJoint(j, t)), _bits(c.sample(j.name, t)));
      }
      for (final j in add) {
        expect(
          _bits(c.sampleJoint(j, t, additive: true)),
          _bits(c.sample(j.name, t, additive: true)),
        );
      }
      // The list-free sampler against the key-list formula it replaces.
      final v = c.sample('arm', t)!;
      final keys = [0.0, 0.5, 2.0];
      final vals = [
        [0.0, 0.0, 0.0],
        [1.0, 2.0, 3.0],
        [2.0, 4.0, 6.0],
      ];
      var i = -1;
      for (var k = 0; k < keys.length; k++) {
        if (keys[k] <= t) i = k;
      }
      final (a, b, f) = i < 0
          ? (vals[0], vals[0], 0.0)
          : i >= keys.length - 1
          ? (vals[i], vals[i], 0.0)
          : (vals[i], vals[i + 1], (t - keys[i]) / (keys[i + 1] - keys[i]));
      expect(
        v.translation.storage,
        Vector3(
          a[0] + (b[0] - a[0]) * f,
          a[1] + (b[1] - a[1]) * f,
          a[2] + (b[2] - a[2]) * f,
        ).storage,
      );
    }
  });
}

void _engine() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  Map<String, Object?> anm(String clip, int priority) => resource(
    file: '$clip.anm',
    typeCrc: TypeCrc.animation,
    resLength: 4,
    priority: priority,
    values: [
      kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
    ],
  );

  test('poses read as maps in joint order; an undriven agent holds', () {
    fx
      ..clip('a', x: 1)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          1,
          [anm('a', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = ChoreEngine(SliceIndex(fx.path));
    final v0 = e.playingVersion;
    final c = e.play('c.chore');
    expect(e.playingVersion, isNot(v0));
    e.advance(1 / 30);
    final s = e.evaluate()['Jesse']!;
    final plain = {
      for (final MapEntry(:key, :value) in s.pose.entries) key: value,
    };
    expect(s.pose.keys.toList(), plain.keys.toList());
    expect(s.pose.length, plain.length);
    for (final MapEntry(:key, :value) in plain.entries) {
      expect(identical(s.pose[key], value), isTrue);
      expect(s.pose.containsKey(key), isTrue);
    }
    expect(s.pose['nope'], isNull);
    expect(s.pose.containsKey('nope'), isFalse);
    expect(
      () => s.pose['head'] = JointValue.identity(),
      throwsUnsupportedError,
    );
    // Stopped: the agent stays in the states and holds its last values,
    // frame after frame.
    final v1 = e.playingVersion;
    c.stopNow();
    expect(e.playingVersion, isNot(v1));
    final held = e.evaluate()['Jesse']!;
    final again = e.evaluate()['Jesse']!;
    for (final k in plain.keys) {
      expect(_bits(held.pose[k]), _bits(s.absolutePose[k]));
      expect(_bits(again.pose[k]), _bits(held.pose[k]));
    }
    expect(again.properties, isEmpty);
    expect(again.mover, isNull);
  });
}

void _choreNames() {
  test('hasAgentNamed sees embedded chores down to the depth bound', () {
    // A chain of embedded chores, one agent per level.
    Map<String, Object?> level(int d) => chore(
      'c$d',
      1,
      [
        if (d < 10)
          resource(
            typeCrc: TypeCrc.chore,
            embedded: true,
            embeddedChore: level(d + 1),
          ),
      ],
      [
        ('Agent$d', d < 10 ? [0] : const <int>[]),
      ],
    );
    final data = ChoreData.fromJson(level(0));
    bool reference(ChoreData d, String scene, int depth) =>
        depth < 8 &&
        (d.agents.any((a) => a.name.toLowerCase() == scene) ||
            d.resources.any(
              (r) =>
                  r.embeddedChore != null &&
                  reference(r.embeddedChore!, scene, depth + 1),
            ));
    for (var d = 0; d < 11; d++) {
      expect(data.hasAgentNamed('agent$d'), reference(data, 'agent$d', 0));
    }
    expect(data.hasAgentNamed('agent7'), isTrue);
    expect(data.hasAgentNamed('agent8'), isFalse);
    expect(data.hasAgentNamed('Agent0'), isFalse);
  });
}

/// The mixer as it was before the perf pass (mixer.dart, 2026-10-14):
/// the reference [mixParts] must match.
_Mix _referenceMix<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
  if (entries.length == 1 && entries[0].weight >= 1e-5) {
    final e = entries[0];
    if (!ops.stepped) {
      final mask = math.min(1.0, 1 - (1 - e.additiveMix) * e.maskWeight);
      if (e.additive) {
        return _parts(
          false,
          null,
          0.0,
          true,
          ops.combineAdditive(
            ops.additiveIdentity,
            ops.scaleAdditive(e.value, e.weight * 1.0),
          ),
          1.0 * mask,
        );
      }
      final sum = 0.0 + e.weight;
      final w = math.min(1.0, math.max(0.0, e.weight));
      final g = ops.weightedSum([(e.value, e.weight / sum)]);
      final coverage = 0.0 + 1.0 * w;
      return _parts(
        true,
        ops.weightedSum([(g, (1.0 * w) / coverage)]),
        coverage,
        false,
        null,
        1.0 * mask,
      );
    }
  }
  final live =
      [
        for (final (i, e) in entries.indexed)
          if (e.weight >= 1e-5) (i, e),
      ]..sort((a, b) {
        final c = b.$2.priority.compareTo(a.$2.priority);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
  final sorted = [for (final (_, e) in live) e];
  if (ops.stepped) {
    // The step mixer is unchanged: mixPartsGeneral's own.
    final p = mixPartsGeneral(sorted, ops);
    return _parts(
      p.hasMain,
      p.main,
      p.coverage,
      p.hasAdditive,
      p.additive,
      p.additiveMix,
    );
  }
  final groups = <List<MixEntry<T>>>[];
  for (final e in sorted) {
    if (groups.isEmpty || groups.last.first.priority != e.priority) {
      groups.add([e]);
    } else {
      groups.last.add(e);
    }
  }
  final shown = <(T, double)>[];
  var maxW = 0.0;
  for (final g in groups) {
    final main = [
      for (final e in g)
        if (!e.additive) e,
    ];
    if (main.isEmpty) continue;
    final sum = main.fold(0.0, (s, e) => s + e.weight);
    final w = math.min(1.0, main.fold(0.0, (m, e) => math.max(m, e.weight)));
    shown.add((
      ops.weightedSum([for (final e in main) (e.value, e.weight / sum)]),
      w,
    ));
    maxW = math.max(maxW, w);
    if (maxW > 0.99999) break;
  }
  T? mixed;
  if (shown.isNotEmpty) {
    var out = ops.weightedSum([(shown.last.$1, 1.0)]);
    for (var k = shown.length - 2; k >= 0; k--) {
      final a = shown[k].$2 / math.max(maxW, 1e-6);
      out = ops.weightedSum([(out, 1 - a), (shown[k].$1, a)]);
    }
    mixed = out;
  }
  var acc = ops.additiveIdentity;
  var any = false;
  var remA = 1.0;
  for (final g in groups) {
    var mask = 1.0;
    for (final e in g) {
      if (e.additive) {
        acc = ops.combineAdditive(
          acc,
          ops.scaleAdditive(e.value, e.weight * remA),
        );
        any = true;
      }
      mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
    }
    remA *= mask;
  }
  return _parts(shown.isNotEmpty, mixed, maxW, any, any ? acc : null, remA);
}

typedef _Mix = (bool, Object?, double, bool, Object?, double);

_Mix _parts(
  bool hasMain,
  Object? main,
  double coverage,
  bool hasAdditive,
  Object? additive,
  double additiveMix,
) => (hasMain, main, coverage, hasAdditive, additive, additiveMix);

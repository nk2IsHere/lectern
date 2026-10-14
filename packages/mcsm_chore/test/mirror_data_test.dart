@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// Mirrored chore resources on the Ep101 episode slice (`$MCSM_EP101_SLICE`,
/// or its place on the drive), which must be sliced with skeleton mirror
/// indices. Expected values from research/2026-10-14/mirror/ref.py: the
/// .anm's stored samples (telltale's decoder), reflected, then the mirror
/// bone's S and R from the .skl.
final ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

void main() {
  final hasSlice = File('$ep101/manifest.json').existsSync();
  final slice = hasSlice ? SliceIndex(ep101) : null;
  final skip = !hasSlice
      ? 'no Ep101 slice at $ep101'
      : slice!.skeleton('skM1_jesse')?.mirror == null
      ? 'the Ep101 slice predates skeleton mirror indices (reslice)'
      : false;

  void expectJoint(JointValue v, List<double> q, List<double> t) {
    final r = v.rotation;
    final d = r.x * q[0] + r.y * q[1] + r.z * q[2] + r.w * q[3];
    final g = d < 0 ? -1 : 1;
    expect(
      [r.x * g, r.y * g, r.z * g, r.w * g],
      [for (final x in q) closeTo(x, 2e-5)],
      reason: 'q $v',
    );
    expect(v.translation.storage, [
      for (final x in t) closeTo(x, 2e-5),
    ], reason: 't $v');
  }

  test('every Ep101 skeleton has a mirror map: 2,709 joints in 122 '
      'skeletons, 987 their own, 1,722 in symmetric pairs, none −1; '
      'Jesse 53 = 11 + 42', () {
    var joints = 0, own = 0, paired = 0;
    for (final f in Directory('$ep101/skeletons').listSync()) {
      final stem = f.uri.pathSegments.last.replaceAll('.json', '');
      final m = slice!.skeleton(stem)!.mirror!;
      for (final (i, j) in m.indexed) {
        joints++;
        expect(j, inInclusiveRange(0, m.length - 1), reason: '$stem $i');
        expect(m[j], i, reason: '$stem: $i ↔ $j');
        j == i ? own++ : paired++;
      }
    }
    expect((joints, own, paired), (2709, 987, 1722));
    final jesse = slice!.skeleton('skM1_jesse')!;
    expect(jesse.joints, hasLength(53));
    expect(jesse.mirror![0], 0);
    expect(jesse.mirror![27], 33);
    expect(jesse.mirror![28], 34);
  }, skip: skip);

  test(
    'clips sampled mirrored match the stored-space reference at keys '
    '(CSPK, as every Ep101 copy is; uniform and non-uniform A; additive)',
    () {
      final cases = [
        // (skeleton, clip, time, source bone, mirror bone, q, t)
        (
          'skM1_petra',
          'skM1_petraStandA_toLeftHandHip',
          0.4000000059604645,
          '1c631f00a826f4ea',
          '24ea0ee779d42942',
          [0.005731, -0.706846, 0.005736, 0.707321],
          [-0.018086, 0.190782, -0.000248],
          false,
        ),
        (
          'skM1_petra',
          'skM1_petraStandA_toLeftHandHip',
          0.4000000059604645,
          '4fd696559c243018',
          '775f87b24dd6edb0',
          [0.386924, 0.017163, -0.444172, 0.807903],
          [0.00151, -0.000431, 0.345288],
          false,
        ),
        (
          'skM1_axel',
          'skM1_action_minecraftGMEatsApple',
          0.6000000238418579,
          '4fd696559c243018',
          '775f87b24dd6edb0',
          [0.651039, -0.198568, -0.185343, 0.708779],
          [0.001761, -0.000385, 0.562927],
          false,
        ),
        (
          'skM1_axel',
          'skM1_action_minecraftGMEatsApple',
          0.6000000238418579,
          '24ea0ee779d42942',
          '1c631f00a826f4ea',
          [-4.8e-05, 0.70695, 5.1e-05, 0.707264],
          [0.029998, 0.233072, -0.000313],
          false,
        ),
        (
          'skM1_jesse',
          'skM1_action_petraOpensChest',
          0.7333333492279053,
          '4fd696559c243018',
          '775f87b24dd6edb0',
          [0.497589, -0.135714, 0.194402, 0.834383],
          [0.001586, -0.000398, 0.371131],
          false,
        ),
        (
          'skM1_jesse',
          'skM1_minecraftGM_handPointRight_add',
          0.5333333611488342,
          '775f87b24dd6edb0',
          '4fd696559c243018',
          [-0.088243, -0.733406, -0.113257, 0.664457],
          [0.0, 0.0, 3e-06],
          true,
        ),
        (
          'skM1_jesse',
          'skM1_minecraftGM_handPointRight_add',
          0.1666666716337204,
          '24ea0ee779d42942',
          '1c631f00a826f4ea',
          [-1e-06, 0.0, 0.0, 1.0],
          [0.602325, 0.166511, -0.000405],
          true,
        ),
      ];
      for (final (stem, anm, t, from, to, q, tr, additive) in cases) {
        final sk = slice!.skeleton(stem)!;
        final i = sk.indexOfSymbol(from)!, j = sk.indexOfSymbol(to)!;
        expect(sk.mirror![i], j, reason: '$stem $from');
        final clip = slice.clip(stem, '$anm.anm')!;
        expect(clip.mirrors(sk.joints[i].name, additive: additive), isTrue);
        expectJoint(
          clip.sampleMirrored(
            sk.joints[i].name,
            sk.joints[j].name,
            t,
            additive: additive,
          )!,
          q,
          tr,
        );
      }
    },
    skip: skip,
  );

  test("env_forestTreehouse_use_chestA_1: Jesse opens the chest with Petra's "
      'clip mirrored (resource 29, 0x10000, priority 246): his left arm is '
      "the clip's right arm reflected", () {
    final e = ChoreEngine(slice!);
    e.play('env_forestTreehouse_use_chestA_1.chore');
    late Map<String, AgentState> s;
    for (var i = 0; i <= 18; i++) {
      e.advance(1 / 30);
      s = e.evaluate();
    }
    expect(e.problems.where((p) => p.contains('mirror')), isEmpty);
    final sk = slice.skeleton('skM1_jesse')!;
    final from = sk.joints[sk.indexOfSymbol('4fd696559c243018')!].name;
    final to = sk.joints[sk.indexOfSymbol('775f87b24dd6edb0')!].name;
    // Chore 0.6 s → Time 0.0333 + 0.5542·(0.6 / 1.2930) of 2.3333 s.
    const tau =
        (0.03333333507180214 +
            (0.5874924659729004 - 0.03333333507180214) *
                (0.6 / 1.2930378913879395)) *
        2.3333332538604736;
    final clip = slice.clip('skM1_jesse', 'skM1_action_petraOpensChest.anm')!;
    final want = clip.sampleMirrored(from, to, tau)!;
    final got = s['Jesse']!.pose[to]!;
    final r = want.rotation, t = want.translation;
    expectJoint(got, [r.x, r.y, r.z, r.w], [t.x, t.y, t.z]);
    // Unmirrored it would be the source's own value, (−0.0016, …, 0.3723).
    expect(got.translation.x, greaterThan(0));
  }, skip: skip);

  test('all 104 mirrored resources in 73 Ep101 chores play mirrored (no '
      '"played unmirrored" problem)', () {
    var chores = 0, resources = 0;
    for (final f in Directory('$ep101/json/chore').listSync()) {
      final text = File(f.path).readAsStringSync();
      // A cheap filter before parsing: some mFlags with 0x10000.
      if (!_flags
          .allMatches(text)
          .any((m) => int.parse(m[1]!) & 0x10000 != 0)) {
        continue;
      }
      final name = f.uri.pathSegments.last.replaceAll('.json', '');
      final n = _mirrored(jsonDecode(text) as Map<String, Object?>);
      if (n == 0) continue;
      chores++;
      resources += n;
      final e = ChoreEngine(slice!);
      e.play(name);
      for (var i = 0; i < 3; i++) {
        e.advance(1 / 30);
        e.evaluate();
      }
      expect(
        e.problems.where((p) => p.contains('unmirrored')),
        isEmpty,
        reason: name,
      );
    }
    expect((chores, resources), (73, 104));
  }, skip: skip);
}

final _flags = RegExp(r'"mFlags": (\d+)');

/// Resources with mFlags & 0x10000 in [chore] (a file's JSON), nested
/// chores included.
int _mirrored(Map<String, Object?> json) {
  int count(Map c) {
    var n = 0;
    final extra = (c[r'$extra'] as Map?) ?? const {};
    for (final r in (extra['resources'] as List? ?? const []).cast<Map>()) {
      if ((r['mFlags'] as int) & 0x10000 != 0) n++;
      final e = (r[r'$extra'] as Map?)?['embedded'];
      if (e is Map && e[r'$type'] == 'Chore') n += count(e);
    }
    return n;
  }

  return count(json['root'] as Map);
}

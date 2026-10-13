@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/slice.dart';

void main() {
  final skip = File('$slicePath/manifest.json').existsSync()
      ? false
      : 'no slice at $slicePath';
  const visemes = {
    'Default',
    'EE',
    'AA',
    'MM',
    'I',
    'U',
    'LL',
    'O',
    'SH',
    'FV',
  };

  test('cs_treeHouse_1 plays its (Post Ratings) master cut: 17.95 s, the '
      'crane on cam_cutsceneChore at (7.616, 2.283, 36.716) at t = 0 '
      '(REPORT-opening §2.1)', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    expect(c.length, closeTo(17.95, 1e-3));
    expect(
      e.lastCut,
      '(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore',
    );
    e.advance(1 / 30); // the play frame
    final m = e.evaluate()['cam_cutsceneChore']!.mover!;
    expect(m.translation.x, closeTo(7.616, 1e-3));
    expect(m.translation.y, closeTo(2.2828, 1e-3));
    expect(m.translation.z, closeTo(36.7163, 1e-3));
  }, skip: skip);

  // The Exchange plays the master cut; the original runs nested from 4.5 s
  // (REPORT-opening §7.5), so its times are + 4.5 here.
  test('cs_treeHouse_1 from 0 s: camera, visibility, line, pose, mouth', () {
    final slice = SliceIndex(slicePath);
    final e = ChoreEngine(slice);
    final events = <ChoreEvent>[];
    e.events.listen(events.add);
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(1 / 30); // the play frame
    var states = e.evaluate();
    final at = <double, Map<String, AgentState>>{};
    final marks = [10.6, 11.5, 12.9, 13.7];
    final mouths = <(double, Object?)>[];
    while (c.time < 13.8) {
      e.advance(1 / 30);
      states = e.evaluate();
      for (final m in marks) {
        if (!at.containsKey(m) && c.time >= m) at[m] = states;
      }
      if (c.time >= 11.0 && c.time <= 13.5) {
        mouths.add((
          c.time,
          states['Olivia']?.properties['Speaker - Mouth Shape'],
        ));
      }
    }
    printOnFailure('problems: ${e.problems}');

    final cam =
        at[12.9]!['adv_forestTreehouse.scene']!
                .transientProperties['Active Camera']
            as String;
    expect(cam.toLowerCase(), endsWith('cam_olivia_ots'));
    final reuben = at[13.7]!['Reuben']!;
    expect(
      reuben.transientProperties['Runtime: Visible'] ??
          reuben.properties['Runtime: Visible'],
      false,
    );

    final line = events.whereType<ResourceStarted>().where(
      (ev) => ev.nameCrc == '101564a427adebbe',
    );
    expect(line, hasLength(1));
    expect(line.single.agent, 'Olivia');
    expect(line.single.choreTime, closeTo(10.53, 1 / 30 + 1e-6));

    final olivia = at[11.5]!['Olivia']!;
    final sk = slice.skeleton('skM1_olivia')!;
    var moved = 0;
    for (final j in sk.joints) {
      final p = olivia.pose[j.name]!;
      final d =
          (p.translation - j.rest.translation).length +
          (p.rotation.w - j.rest.rotation.w).abs() +
          (p.rotation.x - j.rest.rotation.x).abs() +
          (p.rotation.y - j.rest.rotation.y).abs() +
          (p.rotation.z - j.rest.rotation.z).abs();
      if (d > 1e-4) moved++;
    }
    expect(moved, greaterThanOrEqualTo(20));

    expect(visemes, contains(olivia.properties['Speaker - Mouth Shape']));
    // The mouth follows her lip-sync track through the line.
    final lip = slice
        .clip('skM1_olivia', '367345665.anm')!
        .properties['adabdb16901a7989']!
        .values;
    var agree = 0;
    for (final (t, v) in mouths) {
      if (lip.step(t - 10.53) == v) agree++;
    }
    expect(agree / mouths.length, greaterThan(0.9), reason: '$mouths');
  }, skip: skip);

  test('cs_treeHouse_1 movers: blocking tracks decide while they have weight; '
      'the stand wobbles in place between them', () {
    final slice = SliceIndex(slicePath);
    final e = ChoreEngine(slice);
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(1 / 30); // the play frame
    e.evaluate();
    final cams = <double, Vector3>{};
    var checked = 0;
    double? lastX, lastZ;
    while (c.time < 12.5) {
      e.advance(1 / 60);
      final s = e.evaluate();
      // The armour stand moves only by its own kind-4 blocking track.
      final b = _allBindings(e.playing.single).firstWhere(
        (b) =>
            b.agentInst.sceneAgent == 'obj_standArmor' &&
            b.resource.kind == ResourceKind.blocking,
      );
      final mover = s['obj_standArmor']?.mover;
      // At full weight the blocking track decides alone; a partial weight
      // mixes with the clip movers beneath it.
      if (b.contribution >= 0.99999) {
        final want = b.resource.controls.values
            .firstWhere((v) => v.kind == 4)
            .transformAt(b.time)!;
        expect(mover, isNotNull, reason: 't ${c.time}');
        expect(mover!.translation.x, closeTo(want.translation[0], 1e-4));
        expect(mover.translation.z, closeTo(want.translation[2], 1e-4));
        lastX = want.translation[0];
        lastZ = want.translation[2];
        checked++;
      } else if (mover != null && lastX != null) {
        // Between blocking keys the stand's own hit clips move it, wrapped
        // by their targeted-blocking frame (REPORT-blocking-movers): it
        // wobbles in place — never teleports.
        expect(mover.translation.x, closeTo(lastX, 0.3), reason: '${c.time}');
        expect(mover.translation.z, closeTo(lastZ!, 0.3), reason: '${c.time}');
        expect(mover.rotation.z.abs(), lessThan(0.13), reason: '${c.time}');
      }
      for (final m in [1.0, 10.5]) {
        if (!cams.containsKey(m) && c.time >= m) {
          cams[m] = s['cam_cutsceneChore']!.mover!.translation;
        }
      }
    }
    expect(checked, greaterThan(0));
    // The master cut's crane rises through the canopy (y 2.3 → 13).
    expect(cams[10.5]!.y - cams[1.0]!.y, greaterThan(5));
  }, skip: skip);

  test('cs_treeHouse_1: Jesse\'s sword lunge (an additive clip mover) '
      'reaches his mover, along his local Z', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(1 / 30); // the play frame
    e.evaluate();
    final seen = <double, double?>{};
    while (c.time < 14.15) {
      e.advance(1 / 60);
      final s = e.evaluate()['Jesse']!;
      for (final m in [9.5, 14.1]) {
        if (!seen.containsKey(m) && c.time >= m) {
          seen[m] = s.moverAdditive?.translation.z;
        }
      }
    }
    expect(seen[9.5] ?? 0, closeTo(0, 1e-6));
    expect(seen[14.1], greaterThan(0.9));
  }, skip: skip);

  // Master cuts that name a sibling cut by CRC (REPORT-montage-bugs S1).
  test('cs_punchIt_2 at 1.76 s: the (Reuben Nod Suite) cut\'s camera', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    e.play('env_forestTreehouse_cs_punchIt_2.chore', priority: 9900);
    for (var t = 0.0; t < 1.76; t += 1 / 30) {
      e.advance(1 / 30);
    }
    final out = e.evaluate();
    final m = out['cam_cutsceneChore']!.mover!;
    // Near (−13.7, 1.2, −14.2), the nod's two-shot (before the fix the
    // camera held the scrubber's last pose at the pig).
    expect(
      (m.translation - Vector3(-13.7, 1.2, -14.2)).length,
      lessThan(0.5),
    );
    expect(e.problems.where((p) => p.contains('resolves to nothing')), isEmpty);
  }, skip: skip);

  test('the sheep scrubber (collectaton2-4_1) walks Jesse and swaps wool', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    final c = e.play(
      'env_forestTreehouse_choreScrubber_collectaton2-4_1.chore',
      priority: 100,
    )..pause();
    c.setTime(0.3);
    e.advance(1 / 30);
    final a = e.evaluate()['Jesse']!.mover;
    c.setTime(1.7);
    e.advance(1 / 30);
    final out = e.evaluate();
    final b = out['Jesse']!.mover;
    expect(a, isNotNull);
    expect(b, isNotNull);
    expect((a!.translation - b!.translation).length, greaterThan(0.1));
    // The (Sheep Shearing) cut's wool → sheared mesh visibility keys
    // (`Mesh … - Visible`, names unresolved here).
    expect(out['Sheep01']!.transientProperties, hasLength(4));
  }, skip: skip);
}

/// Every binding in [inst]'s tree (the master cut nests the original).
Iterable<ResourceBinding> _allBindings(ChoreInst inst) sync* {
  for (final b in inst.bindings) {
    yield b;
    if (b.nested case final n?) yield* _allBindings(n);
  }
}

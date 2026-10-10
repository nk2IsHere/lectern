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

  test('cs_treeHouse_1 from 0 s: camera, visibility, line, pose, mouth', () {
    final slice = SliceIndex(slicePath);
    final e = ChoreEngine(slice);
    final events = <ChoreEvent>[];
    e.events.listen(events.add);
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(0);
    var states = e.evaluate();
    final at = <double, Map<String, AgentState>>{};
    final marks = [6.1, 7.0, 8.4, 9.2];
    final mouths = <(double, Object?)>[];
    while (c.time < 9.3) {
      e.advance(1 / 30);
      states = e.evaluate();
      for (final m in marks) {
        if (!at.containsKey(m) && c.time >= m) at[m] = states;
      }
      if (c.time >= 6.5 && c.time <= 9.0) {
        mouths.add((
          c.time,
          states['Olivia']?.properties['Speaker - Mouth Shape'],
        ));
      }
    }
    printOnFailure('problems: ${e.problems}');

    final cam =
        at[8.4]!['adv_forestTreehouse.scene']!.properties['Active Camera']
            as String;
    expect(cam.toLowerCase(), endsWith('cam_olivia_ots'));
    expect(at[9.2]!['Reuben']!.properties['Runtime: Visible'], false);

    final line = events.whereType<ResourceStarted>().where(
      (ev) => ev.nameCrc == '101564a427adebbe',
    );
    expect(line, hasLength(1));
    expect(line.single.agent, 'Olivia');
    expect(line.single.choreTime, closeTo(6.03, 1 / 30 + 1e-6));

    final olivia = at[7.0]!['Olivia']!;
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
      if (lip.step(t - 6.03) == v) agree++;
    }
    expect(agree / mouths.length, greaterThan(0.9), reason: '$mouths');
  }, skip: skip);

  test(
    'cs_treeHouse_1 movers: blocking tracks only (no kind-7), and they move',
    () {
      final slice = SliceIndex(slicePath);
      final e = ChoreEngine(slice);
      final c = e.play(
        'env_forestTreehouse_cs_treeHouse_1.chore',
        priority: 9900,
      );
      e.advance(0);
      e.evaluate();
      final cams = <double, Vector3>{};
      var checked = 0;
      while (c.time < 8) {
        e.advance(1 / 60);
        final s = e.evaluate();
        // The armour stand moves only by its own kind-4 blocking track.
        final b = e.playing.single.bindings.firstWhere(
          (b) =>
              b.agentInst.sceneAgent == 'obj_standArmor' &&
              b.resource.kind == ResourceKind.blocking,
        );
        final mover = s['obj_standArmor']?.mover;
        if (b.contribution > 1e-5) {
          final want = b.resource.controls.values
              .firstWhere((v) => v.kind == 4)
              .transformAt(b.time)!;
          expect(mover, isNotNull, reason: 't ${c.time}');
          expect(mover!.translation.x, closeTo(want.translation[0], 1e-4));
          expect(mover.translation.z, closeTo(want.translation[2], 1e-4));
          checked++;
        } else {
          expect(mover, isNull, reason: 'no kind-7 anchor at ${c.time}');
        }
        for (final m in [1.0, 6.0]) {
          if (!cams.containsKey(m) && c.time >= m) {
            cams[m] = s['cam_cutsceneChore']!.mover!.translation;
          }
        }
      }
      expect(checked, greaterThan(0));
      // The opening camera dollies in (a linear key at −0.23 s → 8.27 s).
      expect((cams[6.0]! - cams[1.0]!).length, greaterThan(1));
    },
    skip: skip,
  );

  test('cs_treeHouse_1: Jesse\'s sword lunge (an additive clip mover) '
      'reaches his mover, along his local Z', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(0);
    e.evaluate();
    final seen = <double, double?>{};
    while (c.time < 9.65) {
      e.advance(1 / 60);
      final s = e.evaluate()['Jesse']!;
      for (final m in [5.0, 9.6]) {
        if (!seen.containsKey(m) && c.time >= m) {
          seen[m] = s.moverAdditive?.translation.z;
        }
      }
    }
    expect(seen[5.0] ?? 0, closeTo(0, 1e-6));
    expect(seen[9.6], greaterThan(0.9));
  }, skip: skip);
}

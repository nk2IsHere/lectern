@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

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
}

@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The mod Original Game Fixes (mods/fixes) on the converted game.
void main() {
  const slices = [
    'ep101_male', 'ep101_female', 'ep102_male', 'ep102_female', //
    'ep106_male', 'ep106_female', 'ep201_male', 'ep201_female',
  ];
  String slice(String name) =>
      convertedSlice(name, season: name.startsWith('ep1') ? 's1' : 's2');
  Object skip(Iterable<String> names) =>
      names.every((n) => SliceOverlays.playable(slice(n))) ? false : 'no slice';

  late Directory player;
  setUp(() {
    player = Directory.systemTemp.createTempSync('fixes_mod');
  });
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    player.deleteSync(recursive: true);
  });

  final changes = readModChores(
    File('${mcsmRepo()}/mods/fixes/chores.yml').readAsStringSync(),
    mod: 'fixes',
  );

  /// Every key of [chore] and of the chores that it embeds, in words.
  List<String> keys(ChoreData chore) => [
    for (final r in chore.resources) ...[
      for (final c in [...r.controls.values, ?r.targetedBlocking])
        for (final k in c.values.keys)
          '${c.name} ${k.time} ${k.tangent} ${switch (k.value) {
            final Trs t => '${t.translation} ${t.rotation}',
            final v => v,
          }}',
      if (r.embeddedChore case final e?) ...keys(e),
    ],
  ];

  test('without the mods of the player the game plays its own data', () {
    for (final name in slices) {
      final index = SliceIndex(slice(name));
      for (final file in {for (final c in changes) c.chore}) {
        final f = sliceGameFile(slice(name), 'json/chore/$file.json');
        if (f == null) continue;
        expect(
          keys(index.chore(file)!),
          keys(ChoreData.load(f)),
          reason: '$file of $name',
        );
      }
    }
  }, skip: skip(slices));

  test('each record fits its chore and changes it', () {
    PlayerMods.root = player.path;
    final used = <ChoreChange>{};
    for (final name in slices) {
      final log = <String>[];
      final index = SliceIndex(slice(name))..onLeftOut = log.add;
      final names = SliceOverlays.of(slice(name)).stackNames;
      for (final file in {for (final c in changes) c.chore}) {
        final f = sliceGameFile(slice(name), 'json/chore/$file.json');
        if (f == null) continue;
        final mine = [
          for (final c in changes)
            if (c.chore == file && (c.only == null || names.contains(c.only)))
              c,
        ];
        expect(keys(index.chore(file)!), isNot(keys(ChoreData.load(f))));
        used.addAll(mine);
      }
      expect(log, isEmpty, reason: name);
    }
    expect(used, hasLength(changes.length));
    for (final c in changes) {
      expect(c.reason, isNotEmpty, reason: c.chore);
    }
  }, skip: skip(slices));

  test('the switch gives the game its own data again', () {
    PlayerMods.root = player.path;
    const file = 'env_theNetherTrainTile_cs_trackSwitch_1.chore';
    List<double> turn() =>
        (SliceIndex(slice('ep101_male'))
                    .chore(file)!
                    .resources
                    .firstWhere(
                      (r) => '${r.name}'.endsWith('_lowersCarts.chore'),
                    )
                    .targetedBlocking!
                    .values
                    .valueAt(0)!
                as Trs)
            .rotation;
    expect(turn(), [0, -0.7071068, 0, 0.7071068]);
    PlayerMods.setOn('fixes', false);
    expect(turn(), [0, 0, 0, 0]);
  }, skip: skip(['ep101_male']));
}

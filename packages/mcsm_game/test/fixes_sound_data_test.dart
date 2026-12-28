@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The lines and sounds of the mod Original Game Fixes (mods/fixes) on the
/// converted game.
void main() {
  String slice(String name) =>
      convertedSlice(name, season: name.startsWith('ep1') ? 's1' : 's2');
  Object skip(List<String> names) =>
      names.every((n) => SliceOverlays.playable(slice(n))) ? false : 'no slice';

  late Directory player;
  void on() => PlayerMods.root = player.path;
  setUp(() => player = Directory.systemTemp.createTempSync('fixes_sound'));
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    player.deleteSync(recursive: true);
  });

  test('every borrowed sound is in the bank and in none of the episode', () {
    final folders = [
      for (final d in Directory('${mcsmRepo()}/mods/fixes').listSync())
        if (File('${d.path}/${PlayerMods.borrowFile}').existsSync())
          baseNameOf(slashed(d.path)),
    ];
    expect(folders, isNotEmpty);
    for (final f in folders) {
      final name = f.contains('_') ? f : '${f}_male';
      if (!SliceOverlays.playable(slice(name))) continue;
      final own = {
        for (final b in SliceAudio.load(slice(name)).banks) ...b.byPath.keys,
      };
      on();
      final audio = SliceAudio.load(slice(name));
      final now = {for (final b in audio.banks) ...b.byPath.keys};
      for (final (b, dirs) in SliceOverlays.of(slice(name)).borrows) {
        for (final rel in b.files) {
          expect(
            dirs.any((d) => overlayGameFile(d, rel) != null),
            isTrue,
            reason: '$name $rel',
          );
        }
        for (final e in b.events) {
          expect(own, isNot(contains(e)), reason: name);
          expect(now, contains(e), reason: '$name, bank ${b.bank}');
        }
      }
      PlayerMods.root = null;
    }
  }, skip: skip(['ep106_male', 'ep204_male']));

  test("the recap of Ep106 has Jesse's line of Ep105", () {
    for (final name in ['ep106_male', 'ep106_female']) {
      expect(SliceIndex(slice(name)).lineById(367456773), isNull);
      on();
      final index = SliceIndex(slice(name));
      expect(index.lineById(367456773)?.text, contains('not what I was'));
      expect(index.hasVoice('367456773'), isTrue);
      expect(index.clip('skM1_jesse', '367456773.anm'), isNotNull);
      expect(index.lineById(367415619), isNull, reason: 'a second copy');
      PlayerMods.root = null;
    }
  }, skip: skip(['ep105_female', 'ep106_male', 'ep106_female']));

  test('the subtitles of the male Jesse follow the recordings in Ep105', () {
    final base = SliceIndex(slice('ep105_female'));
    expect(
      SliceIndex(slice('ep105_male')).lineById(367421529)?.text,
      isNot(base.lineById(367421529)?.text),
    );
    on();
    final index = SliceIndex(slice('ep105_male'));
    final b = SliceOverlays.of(
      index.root,
    ).borrows.firstWhere((b) => b.$1.lines.isNotEmpty);
    for (final id in b.$1.lines) {
      expect(index.lineById(id)?.text, base.lineById(id)?.text, reason: '$id');
    }
  }, skip: skip(['ep105_male', 'ep105_female']));

  test('a line of the male Jesse gets all of its recording', () {
    const file = 'env_templeHub_cs_mapActivated_10.chore';
    ResourceData line(SliceIndex i) => i
        .chore(file)!
        .resources
        .firstWhere(
          (r) =>
              r.kind == ResourceKind.languageRes &&
              i.line(r.nameCrc)?.id == 367162886,
        );
    expect(line(SliceIndex(slice('ep102_male'))).playsOut, isFalse);
    on();
    final male = line(SliceIndex(slice('ep102_male')));
    expect(male.playsOut, isTrue);
    expect(male.blocks.single.$2, closeTo(3.76, 0.01));
    final female = line(SliceIndex(slice('ep102_female')));
    expect(female.playsOut, isFalse, reason: 'the chore is timed for hers');
  }, skip: skip(['ep102_male', 'ep102_female']));

  test('the taunt of Ep201 is heard to its end', () {
    on();
    final chore = SliceIndex(
      slice('ep201_male'),
    ).chore('env_seaTempleInterior_escape_cs_prismarineCombat_1.chore')!;
    final cut = [
      for (final r in chore.resources)
        if (r.embeddedChore case final e?) ...e.resources,
    ].where((r) => r.playsOut);
    expect(
      cut.map((r) => r.blocks.single.$2 - r.blocks.single.$1),
      contains(closeTo(5.28, 0.01)),
    );
  }, skip: skip(['ep201_male']));
}

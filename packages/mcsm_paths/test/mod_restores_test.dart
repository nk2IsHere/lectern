import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  String wrong(String text) {
    try {
      readModRestores(text);
    } on ModRestoresError catch (e) {
      return e.message;
    }
    return 'no mistake';
  }

  test('shots and clips of the shipped game', () {
    final [shot, clip] = readModRestores(
      '- {files: [env_A_cs_b_1.chore], reason: Why.}\n'
      '- {files: [12.anm], skeleton: skM1_harper.skl}\n',
    );
    expect((shot.file, shot.skeleton), ('env_A_cs_b_1.chore', null));
    expect((clip.file, clip.skeleton), ('12.anm', 'skM1_harper.skl'));
    expect(readModRestores(''), isEmpty);
  });

  test('each mistake gives its reason', () {
    expect(wrong('a: 1'), contains('is not a list'));
    expect(wrong('- a: ['), contains('in line'));
    expect(wrong('- {file: [a]}'), contains('unknown "file"'));
    expect(wrong('- {files: a.chore}'), contains('no list of "files"'));
    expect(wrong('- {files: [../a.chore]}'), contains('not the name of a'));
    expect(wrong('- {files: [a.lua]}'), contains('.chore or a .anm'));
    expect(wrong('- {files: [a.anm]}'), contains('go together'));
    expect(
      wrong('- {files: [a.chore], skeleton: b.skl}'),
      contains('go together'),
    );
    expect(wrong('- {files: [a.anm], skeleton: b}'), contains('.skl file'));
  });

  group('an episode of the game folder', () {
    late Directory tmp;
    late String root;
    void write(String rel, String text) => (File(
      '$root/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    PlayerMod mod() => PlayerMods.all().single;
    String? shot(String ep) =>
        sliceGameFile('$root/game/$ep', 'json/chore/a.json')?.readAsString();

    setUp(() {
      PlayerMods.shipped = false;
      tmp = Directory.systemTemp.createTempSync('mod_restores');
      root = slashed(tmp.path);
      write('game/s1/metadata.yml', '');
      for (final ep in ['ep106', 'ep107']) {
        write('game/$ep/metadata.yml', 'dependencies: [s1]\noptions: [a, b]\n');
        for (final half in ['male', 'female']) {
          write('game/${ep}_$half/metadata.yml', 'dependencies: [$ep]\n');
          write('game/${ep}_$half/manifest.json', '{\n "assets": []\n}');
        }
      }
      write('mods/m/metadata.yml', 'title: M\napi: 1\ndependencies: [s1]\n');
      write('mods/m/ep107/restore.yml', '- {files: [a.chore]}\n');
      write('mods/mods.json', '{"mods": [{"id": "m", "on": true}]}');
      PlayerMods.root = '$root/mods';
    });
    tearDown(() {
      PlayerMods.root = null;
      PlayerMods.shipped = true;
      SliceOverlays.forgetAll();
      tmp.deleteSync(recursive: true);
    });

    void restore(String ep, Map<Object?, Object?> installs) {
      final stamp = ModRestores.stampOf(
        ModRestores.of(mod(), '$root/game'),
        installs,
      );
      write('mods/.restored/m/$ep/json/chore/A.json', 'the shot');
      write(
        'mods/.restored/m/${ModRestores.record}',
        '{"stamp": "$stamp", "files": {"$ep": ["json/chore/A.json"]}}',
      );
      SliceOverlays.forgetAll();
    }

    test('asks for its files once for a list and an install', () {
      final game = '$root/game', install = {'s1': '$root/install'};
      bool wanted() => ModRestores.wanted(mod(), game, install);
      expect(ModRestores.of(mod(), game).keys, [
        'ep107',
        'ep107_female',
        'ep107_male',
      ]);
      expect(wanted(), isTrue);
      restore('ep107_male', install);
      expect(wanted(), isFalse);
      Directory('$root/install').createSync();
      expect(wanted(), isTrue);
      restore('ep107_male', install);
      write('mods/m/ep107/restore.yml', '- {files: [b.chore]}\n');
      expect(wanted(), isTrue);
      write('mods/m/ep107/restore.yml', '');
      expect(ModRestores.of(mod(), game), isEmpty);
      expect(wanted(), isFalse);
    });

    test('reads the restored files while the mod is on', () {
      expect(shot('ep107_male'), isNull);
      restore('ep107_male', const {});
      expect(shot('ep107_male'), 'the shot');
      expect(shot('ep107_female'), isNull);
      expect(shot('ep106_male'), isNull);
      PlayerMods.setOn('m', false);
      expect(shot('ep107_male'), isNull);
    });

    test('its own file comes before a restored one', () {
      write('game/ep107_male/json/chore/a.json', 'its own');
      restore('ep107_male', const {});
      expect(shot('ep107_male'), 'its own');
    });
  });
}

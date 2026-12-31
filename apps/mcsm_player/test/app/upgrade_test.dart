// What a player who updates finds in this Lectern. `test/fixtures/` has a small
// data folder for a published version as that version wrote it, with overlays
// of our own that hold no game data. Each release adds one (docs/areas/player.md
// "Making a release").
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';

/// The parts of Lectern in `mods/` that are no mods.
const _noMods = {'base', 'examples'};

void main() {
  final repo = slashed(Directory('../..').resolveSymbolicLinksSync());
  final versions = [
    for (final d in Directory(
      'test/fixtures',
    ).listSync().whereType<Directory>())
      if (baseNameOf(slashed(d.path)).startsWith('data_')) slashed(d.path),
  ]..sort();

  test('there is a data folder of a published version', () {
    expect(versions, isNotEmpty);
  });

  for (final from in versions) {
    group(baseNameOf(from), () {
      late Directory tmp;
      late String data, game;
      setUp(() {
        tmp = Directory.systemTemp.createTempSync('upgrade');
        data = '${slashed(tmp.resolveSymbolicLinksSync())}/data';
        game = '$data/converted/game';
        for (final f in Directory(from).listSync(recursive: true)) {
          if (f is! File) continue;
          final to = '$data${slashed(f.path).substring(from.length)}';
          File(to).parent.createSync(recursive: true);
          f.copySync(to);
        }
        PlayerMods.root = '$data/mods';
      });
      tearDown(() {
        PlayerMods.root = null;
        tmp.deleteSync(recursive: true);
      });

      test('every mod that comes with Lectern reaches the player', () {
        final page = {for (final m in PlayerMods.all()) m.id: m};
        for (final d in Directory('$repo/mods').listSync()) {
          final id = baseNameOf(slashed(d.path));
          if (d is! Directory || _noMods.contains(id)) continue;
          final mod = page[id];
          if (PlayerMods.isShipped(d.path)) {
            expect(mod, isNotNull, reason: '$id is not on the Mods page');
            expect(mod!.problem, isNull, reason: id);
            continue;
          }
          final program = Directory('${d.path}/program').existsSync();
          final folder = program
              ? ShippedPrograms.folderOf(id, game, root: repo)
              : SliceOverlays.pointedFolder('$game/$id.yml');
          expect(
            folder,
            '$repo/mods/$id',
            reason: '$id is no mod of the Mods page and does not start either',
          );
        }
      });

      test('the parts of Lectern that are programs are the ones it starts', () {
        expect(ShippedPrograms.own, {
          for (final d in Directory('$repo/mods').listSync())
            if (Directory('${d.path}/program').existsSync() &&
                !PlayerMods.isShipped(d.path))
              baseNameOf(slashed(d.path)),
        });
      });

      test('its episodes play or offer an update', () {
        final found = [for (final e in readCatalog(game).values) ...e];
        expect(found.map((e) => e.name), ['ep101_male']);
        // An update of the game folder is offered for one that is older than
        // this Lectern reads.
        expect(found.single.problem?.fit, anyOf(isNull, OverlayFit.older));
      });

      test('its settings keep their names and values', () {
        final path = '$data/launcher.json';
        final before = File(path).readAsStringSync();
        final prefs = LauncherSettings(path).renderPrefs;
        expect(prefs, (jsonDecode(before) as Map)['renderPrefs']);
        // An option that nobody reads any more was renamed or dropped.
        final code = StringBuffer();
        for (final dir in ['apps/mcsm_player/lib', 'packages', 'mods']) {
          for (final f in Directory('$repo/$dir').listSync(recursive: true)) {
            final p = slashed(f.path);
            if (f is File && p.endsWith('.dart') && !p.contains('/test/')) {
              code.write(f.readAsStringSync());
            }
          }
        }
        final all = '$code';
        expect(
          prefs.keys.where((key) => !all.contains("'$key'")),
          isEmpty,
          reason: 'nothing reads these options any more',
        );
      });
    });
  }
}

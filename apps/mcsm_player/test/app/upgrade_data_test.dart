@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';

/// The saves of the published versions among the fixtures (upgrade_test.dart),
/// read by the menu over the converted game. The positions of the scene and
/// everything else of the game are cut out of them.
void main() {
  final episode = readCatalog()[1]?.firstOrNull;
  final versions = [
    for (final d in Directory(
      'test/fixtures',
    ).listSync().whereType<Directory>())
      if (Directory('${d.path}/saves/default').existsSync()) slashed(d.path),
  ]..sort();

  for (final from in versions) {
    test('${baseNameOf(from)}: the menu finds the save', () async {
      final data = await readMenuSeason(
        episode!.path,
        '$from/saves/default',
        const [],
      );
      final save = data.saves.single;
      expect(save.bundle, '_saveslot1_autosave.bundle');
      expect(save.slot, 'saveslot1.bundle');
      expect((save.project, save.episode), ('Minecraft101', 1));
      expect(DateTime.tryParse(save.date), isNotNull, reason: save.date);
      expect(save.mods, isEmpty);
      expect(data.jesse, isNotEmpty);
    }, skip: episode == null ? 'needs a converted episode' : null);
  }
}

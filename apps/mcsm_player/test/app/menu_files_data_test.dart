@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_setup/mcsm_setup.dart';

/// The menu's files of each install, made by the `mcsm` tool
/// (`MCSM_TOOL`, or the checkout's) from `MCSM_S1` and `MCSM_S2` into
/// `MCSM_MENU_FILES`, against the seasons of the game folder: the same
/// texts and prefs, and a kit with the same textures and fonts.
void main() {
  final env = Platform.environment;
  final root = env['MCSM_MENU_FILES'];
  final catalog = readCatalog();
  const mod = '../../mods/ui';
  for (final season in const [1, 2]) {
    final install = env['MCSM_S$season'];
    final first = catalog[season]?.where((e) => e.isEpisode).firstOrNull;
    test("season $season's menu's files give the menu's texts and prefs of its "
        'first episode', () async {
      final report = await checkInstall(install!);
      final clock = Stopwatch()..start();
      expect(await makeMenuFiles(report, root: root), isNull);
      // ignore: avoid_print
      print('menu files: season $season made in ${clock.elapsed}');
      final nodes = menuTextNodes(season);
      final early = await readMenuSeason(
        setupMenuDir(season, root),
        null,
        nodes,
        mod: mod,
      );
      final made = await readMenuSeason(first!.path, null, nodes, mod: mod);
      expect(early.texts, made.texts);
      expect(early.prefs, made.prefs);
      expect(early.texts['label_episode1'], isNotNull);
      expect(early.texts['episodes_descriptionEpisode1'], isNotEmpty);
    }, skip: root == null || install == null || first == null);
  }

  for (final look in MenuLook.values) {
    testWidgets("the kit of ${look.label}'s look from the menu's files holds "
        "the season's textures and fonts", (tester) async {
      final empty = Directory.systemTemp.createTempSync('menu_files_game');
      addTearDown(() => empty.deleteSync(recursive: true));
      final (early, made) = (await tester.runAsync(
        () async => (
          await loadMenuKit(
            sound: false,
            look: look,
            game: empty.path,
            menu: root,
          ),
          await loadMenuKit(sound: false, look: look),
        ),
      ))!;
      expect(
        early.root,
        setupMenuDir(look == MenuLook.seasonOne ? 1 : 2, root),
      );
      List<String> held(MenuKit k) => [
        for (final t in menuTextures)
          if (k.kit.assets.image(t) != null) t,
      ];
      expect(held(early), held(made));
      for (final f in const ['GameplayBodySmall', 'MenuDisplayLarge']) {
        expect(early.kit.assets.font(f)?.name, made.kit.assets.font(f)?.name);
      }
    }, skip: root == null || catalog[1] == null || catalog[2] == null);
  }
}

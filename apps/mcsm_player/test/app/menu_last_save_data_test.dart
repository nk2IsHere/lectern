@Tags(['slicedata'])
// A gate machine under load took over a minute for one deletion.
@Timeout.factor(4)
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/episode_pages.dart' show slotNumber;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/save_delete.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The deletion of a playthrough's saves on a copy of S1's store: a save
/// with others left keeps the playthrough and its Jesse; the last one
/// frees the slot, so the next new game takes it with the Jesse picked.
void main() {
  final catalog = readCatalog();
  final store = mcsmPath('saves/default');
  final ready =
      catalog[1]?.isNotEmpty == true &&
      Directory('$store/bundles').existsSync();

  testWidgets('the last save\'s deletion frees its slot for a new '
      'playthrough with the picked Jesse', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('mcsm_last_save');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Process.runSync('cp', ['-a', '$store/.', tmp.path]);
    final kit = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...UiSkin.textures, ...menuArt],
          fallbacks: [seasonDir(1)],
        ),
      ),
    ))!;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <Map>[];
    await tester.pumpWidget(
      MaterialApp(
        home: UiTheme(
          kit: kit,
          child: GameMenu(
            catalog: catalog,
            stores: {1: tmp.path},
            options: PlayerOptions(
              inputDevice: InputDevice.auto,
              pads: const [],
              renderPrefs: const {brightnessKey: '100'},
              onInputDevice: (_) {},
              onRenderPref: (_, _) {},
              bindings: InputBindings.defaults(),
              onBindings: (_) {},
            ),
            onStart: (s) => started.add({
              'path': s.entry.path,
              ...jsonDecode(jsonEncode(s.start)) as Map,
            }),
            onExit: () {},
          ),
        ),
      ),
    );
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    Future<void> until(bool Function() done, String what) async {
      // Three minutes, as a deletion on a loaded machine took over one.
      for (var i = 0; i < 720 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump();
      }
      expect(done(), isTrue, reason: what);
    }

    MenuSeasonData s1() => state.seasons[1]!;
    await until(() => state.seasons[1] != null, 'S1 read');
    List<MenuSave> savesOf(String slot) => [
      for (final s in s1().saves)
        if (s.slot == slot) s,
    ];
    // The playthrough with the fewest saves, at least two, and a Jesse.
    final slots =
        {
            for (final s in s1().saves)
              if (s1().jesse.containsKey(s.slot)) s.slot,
          }.where((x) => savesOf(x).length > 1).toList()
          ..sort((a, b) => savesOf(a).length - savesOf(b).length);
    expect(slots, isNotEmpty, reason: 'a playthrough with two saves');
    final slot = slots.first;
    final jesse = s1().jesse[slot];
    final count = savesOf(slot).length;

    Future<void> deleteOne(bool last) async {
      final s = savesOf(slot).first;
      expect(isLastSave(state, 1, s), last);
      confirmDeleteSave(state, 1, s, 'save');
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.popup!.message.contains('last save'), last);
      state.popup!.buttons.last.onPressed();
      await tester.pump(const Duration(milliseconds: 300));
      await until(() => state.deleting == null, 'the deletion ended');
    }

    // A save with others left keeps the playthrough and its Jesse.
    for (var i = 0; i < count - 1; i++) {
      await deleteOne(false);
    }
    expect(savesOf(slot).length, 1);
    expect(s1().jesse[slot], jesse);
    final log = File(
      '${tmp.path}/estores/_${slot.replaceAll('.bundle', '')}_id.estore.json',
    );
    expect(log.existsSync(), isTrue);
    // The last save takes the playthrough, its Jesse and its choices.
    await deleteOne(true);
    expect(savesOf(slot), isEmpty);
    expect(s1().jesse.containsKey(slot), isFalse);
    expect(log.existsSync(), isFalse);
    final again = await tester.runAsync(
      () => readMenuSeason(catalog[1]!.first.path, tmp.path, const []),
    );
    expect(again!.jesse.containsKey(slot), isFalse);
    expect(again.saves.where((s) => s.slot == slot), isEmpty);

    // Female 3's new game in a new playthrough takes the freed slot when no
    // later slot is a playthrough.
    final later = {
      ...again.jesse.keys,
      for (final s in again.saves) s.slot,
    }.where((x) => slotNumber(x) > slotNumber(slot));
    state.setJesse(1, 3);
    state.open('episode:ep101_male');
    await tester.pump(const Duration(milliseconds: 400));
    final rows = buildMenuPage(state, state.pages.last).settings!.shown!.rows;
    final fresh = rows.firstWhere((r) => r.id == 'new') as UiSettingButton;
    fresh.onPressed();
    await tester.pump(const Duration(milliseconds: 300));
    if (later.isEmpty) expect(started.single['slot'], slot);
    expect(started.single['jesse'], 3);
    final ep101 = catalog[1]!.firstWhere((e) => e.name == 'ep101_male');
    if (ep101.holds('female')) {
      expect(started.single['path'], ep101.withJesse('female').path);
    }
    expect(tester.takeException(), isNull);
  }, skip: !ready);
}

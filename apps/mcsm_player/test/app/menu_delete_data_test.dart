@Tags(['slicedata'])
// A gate machine under load took over a minute for one deletion.
@Timeout.factor(4)
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// Removes [folder], which an isolate of the menu can still write to.
void _remove(Directory folder) {
  for (var i = 0; ; i++) {
    try {
      return folder.deleteSync(recursive: true);
    } on FileSystemException {
      if (i == 20) rethrow;
      sleep(const Duration(milliseconds: 250));
    }
  }
}

/// The menu's deletions on copies of both seasons' stores. Save Files
/// deletes a save and a playthrough, More Options a playthrough, each after
/// the popup's question, with the lists read again from the store.
void main() {
  final catalog = readCatalog();
  final firstStore = mcsmPath('saves/default');
  final nextStore = mcsmPath('saves/s2');
  final ready =
      catalog[1]?.isNotEmpty == true &&
      catalog[2]?.isNotEmpty == true &&
      Directory('$firstStore/bundles').existsSync();

  testWidgets('Save Files and More Options delete saves and playthroughs '
      'after the popup', (tester) async {
    final stores = <int, String>{};
    for (final (season, from) in [(1, firstStore), (2, nextStore)]) {
      if (!Directory(from).existsSync()) continue;
      final tmp = Directory.systemTemp.createTempSync('mcsm_menu_delete');
      addTearDown(() => _remove(tmp));
      Process.runSync('cp', ['-a', '$from/.', tmp.path]);
      stores[season] = tmp.path;
    }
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
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: UiTheme(
            kit: kit,
            child: GameMenu(
              catalog: catalog,
              stores: stores,
              options: PlayerOptions(
                inputDevice: InputDevice.auto,
                pads: const [],
                renderPrefs: const {brightnessKey: '100'},
                onInputDevice: (_) {},
                onRenderPref: (_, _) {},
                bindings: InputBindings.defaults(),
                onBindings: (_) {},
              ),
              onStart: (_) {},
              onExit: () {},
            ),
          ),
        ),
      ),
    );
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    // Waits for real time until [done], the isolates' reads and deletions.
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

    await until(
      () => state.seasons.length == 2 && state.marks.length == 2,
      'the seasons read',
    );
    Future<void> key0(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 250));
    }

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 400));
      final out = Platform.environment['MCSM_UI_SHOTS'];
      if (out == null || out.isEmpty) return;
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory(out).createSync(recursive: true);
        File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    List<MenuSave> saves(int season) =>
        [...state.seasons[season]!.saves]
          ..sort((a, b) => b.date.compareTo(a.date));

    // Save Files opens on S1's newest save. Delete asks with Cancel
    // focused, Cancel keeps it.
    state.open('saves');
    await tester.pump(const Duration(milliseconds: 400));
    await shot('delete_saves_before');
    final newest = saves(1).first;
    final count = saves(1).length;
    await key0(LogicalKeyboardKey.delete);
    expect(state.popup?.header, isNotEmpty);
    await shot('delete_save_popup');
    await key0(LogicalKeyboardKey.enter);
    expect(state.popup, isNull);
    expect(saves(1).length, count);
    // OK deletes it. The list leaves it out at once and the store loses it.
    await key0(LogicalKeyboardKey.delete);
    await key0(LogicalKeyboardKey.arrowDown);
    await key0(LogicalKeyboardKey.enter);
    expect(saves(1).any((s) => s.bundle == newest.bundle), isFalse);
    final bundleFile = File('${stores[1]}/bundles/${newest.bundle}.json');
    await until(
      () => !bundleFile.existsSync() && saves(1).length == count - 1,
      'the save deleted and the season read again',
    );
    await shot('delete_save_after');
    // Shift with Delete asks for the focused save's playthrough.
    final slot = saves(1).first.slot;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await key0(LogicalKeyboardKey.delete);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await shot('delete_playthrough_popup');
    await key0(LogicalKeyboardKey.arrowDown);
    await key0(LogicalKeyboardKey.enter);
    final log = File(
      '${stores[1]}/estores/_${slot.replaceAll('.bundle', '')}_id.estore.json',
    );
    await until(
      () =>
          !log.existsSync() &&
          !saves(1).any((s) => s.slot == slot) &&
          !(state.marks[1]?.any((k) => k.slot == slot) ?? true),
      'the playthrough deleted and read again',
    );
    await shot('delete_playthrough_after');
    await key0(LogicalKeyboardKey.escape);

    // More Options deletes S2's playthrough of its Continue row.
    if (stores[2] != null && saves(2).isNotEmpty) {
      final s = saves(2).first;
      final e = episodeOf(catalog, s.project)!;
      state.open('episode:${e.name}');
      await tester.pump(const Duration(milliseconds: 400));
      await shot('delete_more_options_before');
      await key0(LogicalKeyboardKey.delete);
      await shot('delete_more_options_popup');
      await key0(LogicalKeyboardKey.arrowDown);
      await key0(LogicalKeyboardKey.enter);
      await until(
        () => !saves(2).any((x) => x.slot == s.slot) && state.marks[2] != null,
        'S2\'s playthrough deleted',
      );
      // The deletion's steps run in the test's zone, which only pumps move.
      await until(() => state.deleting == null, 'the deletion ended');
      await shot('delete_more_options_after');
      final again = await tester.runAsync(
        () => readMenuSeason(e.path, stores[2], const []),
      );
      expect(again!.saves.where((x) => x.slot == s.slot), isEmpty);
    }
    expect(tester.takeException(), isNull);
  }, skip: !ready);
}

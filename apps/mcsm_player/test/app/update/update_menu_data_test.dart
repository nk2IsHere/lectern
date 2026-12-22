@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart'
    show settingsTabIds;
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/update/updater.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_update/mcsm_update.dart';

import 'update_support.dart';

/// The main page's line and the update rows of Settings, Game in each
/// state of an update, over the game folder's seasons. `MCSM_UI_SHOTS`
/// gets the frames at 1920 by 1080 and 1280 by 720.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  testWidgets('the update in each of its states', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('mcsm-update-menu-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/apps/Lectern').createSync(recursive: true);
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in [1, 2])
          s: await readMenuSeason(
            catalog[s]!.first.path,
            null,
            menuTextNodes(s),
          ),
      },
    ))!;
    final kits = {
      for (final look in MenuLook.values)
        look: (await tester.runAsync(
          () async => (await loadMenuKit(sound: false, look: look)).kit,
        ))!,
    };
    final release = ReleaseInfo.parse(
      jsonEncode({
        'version': '0.2.0',
        'gameFormat': 9,
        'notes': 'https://example.org/releases/0.2.0',
        'assets': {
          hereKey: {'file': 'L.dmg', 'size': 68000000, 'sha256': '0' * 64},
        },
      }),
    );
    final saved = Updater.shared;
    addTearDown(() => Updater.shared = saved);
    final u = Updater.shared = Updater(
      data: '${tmp.path}/data',
      current: const PlayerVersion(0, 1, 0),
      bundle: '${tmp.path}/apps/Lectern',
    )..log = (_) {};
    final states = <String, void Function()>{
      'checked': () => u
        ..checked = DateTime(2026, 12, 3, 14, 2)
        ..failure = null,
      'unreachable': () => u.failure = CheckFailure.network,
      'available': () {
        u.failure = null;
        u.latest = release;
      },
      'downloading': () => u.received = 31000000,
      'ready': () {
        u.received = null;
        u.ready = '${tmp.path}/b';
        u.kept = (version: const PlayerVersion(0, 0, 9), bundle: tmp.path);
      },
      'damaged': () {
        u.ready = null;
        u.trouble = UpdateTrouble.damaged;
      },
    };
    for (final (look, w, h) in [
      for (final look in MenuLook.values)
        for (final (w, h) in const [(1920.0, 1080.0), (1280.0, 720.0)])
          (look, w, h),
    ]) {
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // A check of today keeps the menu from checking on its start.
      u
        ..latest = null
        ..checked = DateTime.now()
        ..failure = null
        ..trouble = null
        ..kept = null;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: UiTheme(
              kit: kits[look]!,
              child: GameMenu(
                key: ValueKey('${look.id} $w'),
                catalog: catalog,
                stores: const {},
                seasons: seasons,
                options: PlayerOptions(
                  inputDevice: InputDevice.auto,
                  pads: const [],
                  renderPrefs: const {brightnessKey: '100'},
                  onInputDevice: (_) {},
                  onRenderPref: (_, _) {},
                  bindings: InputBindings.defaults(),
                  onBindings: (_) {},
                  menuLook: look,
                ),
                onStart: (_) {},
                onExit: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final state = tester.state<GameMenuState>(find.byType(GameMenu));
      final size = '${look.id}_${w.toInt()}x${h.toInt()}';
      state.open('settings');
      state.setSettingsTab(settingsTabIds.indexOf('game'));
      await tester.pump(const Duration(milliseconds: 400));
      // The focus goes from Version to the update's row.
      for (final k in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
      ]) {
        await tester.sendKeyEvent(k);
        await tester.pump();
      }
      for (final MapEntry(key: name, value: set) in states.entries) {
        set();
        u.notifyListeners();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        await _shoot(tester, key, 'update_${name}_$size');
      }
      u.trouble = null;
      u.notifyListeners();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(state.pages.last, 'main');
      await _shoot(tester, key, 'update_main_$size');
    }
  }, skip: !ready);
}

/// Writes the frame to `MCSM_UI_SHOTS/<name>.png` when that is set.
Future<void> _shoot(WidgetTester tester, GlobalKey key, String name) async {
  final out = Platform.environment['MCSM_UI_SHOTS'];
  if (out == null || out.isEmpty) return;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(out).createSync(recursive: true);
    File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

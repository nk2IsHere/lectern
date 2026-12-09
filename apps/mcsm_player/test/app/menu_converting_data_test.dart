@Tags(['slicedata'])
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
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/setup/game_tab.dart' show setupMenuPage;
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart' show setupTabIds;
import 'package:mcsm_ui/mcsm_ui.dart';

/// The main menu over a game folder in the middle of its first conversion.
/// The folder holds S1's season and first episode, no S2 and no pointer to
/// the UI mod, as a conversion of an older tool leaves it. The folder is made of
/// clones of the game folder's overlays. `MCSM_UI_SHOTS` gets the frames.
void main() {
  final source = mcsmPath('converted/game');
  final ready = [
    's1',
    'ep101',
    'ep101_male',
  ].every((o) => File('$source/$o/${SliceOverlays.metadataFile}').existsSync());
  final own = '${Directory.current.path}/../../mods/ui';
  late Directory tmp;
  late String game;

  setUpAll(() {
    if (!ready) return;
    tmp = Directory.systemTemp.createTempSync('menu_converting');
    game = '${tmp.path}/game';
    Directory(game).createSync();
    for (final o in ['s1', 'ep101', 'ep101_male']) {
      // APFS clones on macOS, plain copies elsewhere.
      final r = Process.runSync('cp', [
        if (Platform.isMacOS) '-c',
        '-R',
        '$source/$o',
        '$game/$o',
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
  });
  tearDownAll(() {
    if (ready) tmp.deleteSync(recursive: true);
  });

  Future<UiKit> kit(WidgetTester tester) async => (await tester.runAsync(
    () => loadMenuKit(
      sound: false,
      look: MenuLook.fromId('s1'),
      game: game,
      own: own,
    ),
  ))!.kit;

  test('the kit takes our own textures from the player\'s UI mod', () async {
    final catalog = readCatalog(game);
    expect(menuLookOf(catalog, MenuLook.fromId('s2')), MenuLook.fromId('s1'));
    expect(menuMods(game: game, own: own), contains(own));
    final k = await loadMenuKit(
      sound: false,
      look: MenuLook.fromId('s1'),
      game: game,
      own: own,
    );
    for (final t in [
      'ui_listButton_background',
      'ui_legend_backIcon',
      'ui_listToggle_arrow',
      'ui_listSlider_bar',
      'ui_listSlider_handleSelected',
      'episode_art_ep101',
      'ui_menu_title',
    ]) {
      expect(k.kit.assets.image(t), isNotNull, reason: t);
    }
    // S2 is not converted yet.
    expect(k.kit.assets.image('ui_gamma_image'), isNull);
  }, skip: !ready);

  testWidgets('the calibration, the main page and Settings draw with the '
      'kit, and Settings, Game leads to the conversion', (tester) async {
    final k = await kit(tester);
    final catalog = readCatalog(game);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = <String, String>{};
    final key = GlobalKey();
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: UiTheme(
            kit: k,
            child: StatefulBuilder(
              builder: (context, set) {
                rebuild = set;
                return GameMenu(
                  catalog: catalog,
                  stores: const {},
                  seasons: const {},
                  options: PlayerOptions(
                    inputDevice: InputDevice.auto,
                    pads: const [],
                    renderPrefs: {...prefs},
                    onInputDevice: (_) {},
                    onRenderPref: (k, v) => rebuild(() => prefs[k] = v!),
                    bindings: InputBindings.defaults(),
                    onBindings: (_) {},
                  ),
                  onStart: (_) {},
                  onExit: () {},
                );
              },
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    expect(state.pages.last, 'settings:brightness');
    // Without S2's gamma picture the logo is S1's title at its level.
    expect(
      find.descendant(
        of: find.byType(BrightnessSetup),
        matching: find.byType(ColorFiltered),
      ),
      findsOneWidget,
    );
    await _shoot(tester, key, 'converting_brightness');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(state.pages.last, 'main');
    await _shoot(tester, key, 'converting_main');
    state.open('settings');
    await settle();
    await _shoot(tester, key, 'converting_settings');
    // Settings, Game while S1's first episode is made and its second is
    // in work, then paused.
    final episodes = [SetupEpisode.made('ep101'), const SetupEpisode('ep102')];
    SetupController.shared.state = SetupState(
      conversion: SetupConversion(episodes: episodes, running: true),
    );
    state.setSettingsTab(settingsTabIds.indexOf('game'));
    await settle();
    final folder = _text('Converting 51 %');
    expect(folder, findsOneWidget);
    await tester.tap(folder);
    await settle();
    expect(state.pages.last, setupMenuPage);
    expect(SetupController.shared.tab, setupTabIds.indexOf('conversion'));
    await _shoot(tester, key, 'converting_setup');
    state.back();
    await settle();
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await settle();
    await _shoot(tester, key, 'converting_game_tab');
    SetupController.shared.state = SetupState(
      conversion: SetupConversion(episodes: episodes, paused: true),
    );
    await settle();
    expect(_text('Continue'), findsOneWidget);
    await _shoot(tester, key, 'converting_game_tab_paused');
    expect(tester.takeException(), isNull);
  }, skip: !ready);
}

Finder _text(String t) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == t);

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

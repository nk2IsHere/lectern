@Tags(['slicedata'])
library;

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
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/platform/mouse_sensitivity.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// Settings, Controls with the Mouse Sensitivity row in both looks of the
/// main menu, drawn with the game folder's kits. `MCSM_UI_SHOTS` gets the
/// frames at 1920 by 1080, with the Audio tab's sliders beside them.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;
  final out = Platform.environment['MCSM_UI_SHOTS'];

  Future<void> save(WidgetTester tester, GlobalKey key, String name) async {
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

  Finder text(String t) =>
      find.byWidgetPredicate((w) => w is UiText && w.text == t);

  testWidgets('the Controls tab shows Mouse Sensitivity as a slider whose '
      'keys step it and keep it in the player\'s options', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    for (final (look, id) in [
      (MenuLook.fromId('s2'), 's2'),
      (MenuLook.fromId('s1'), 's1'),
    ]) {
      final kit = (await tester.runAsync(
        () => loadMenuKit(sound: false, look: look),
      ))!.kit;
      final prefs = <String, String>{brightnessKey: '100'};
      final key = GlobalKey();
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: UiTheme(
              kit: kit,
              child: StatefulBuilder(
                builder: (context, set) {
                  rebuild = set;
                  return GameMenu(
                    catalog: catalog,
                    stores: const {},
                    seasons: seasons,
                    options: PlayerOptions(
                      inputDevice: InputDevice.auto,
                      pads: const [],
                      renderPrefs: {...prefs},
                      onInputDevice: (_) {},
                      onRenderPref: (k, v) => rebuild(
                        () => v == null ? prefs.remove(k) : prefs[k] = v,
                      ),
                      bindings: InputBindings.defaults(),
                      onBindings: (_) {},
                      menuLook: look,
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
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      final m = tester.state<GameMenuState>(find.byType(GameMenu));
      m.open('settings');
      await tester.pump(const Duration(milliseconds: 400));
      expect(m.settingsTab, 0);
      expect(text('Mouse Sensitivity'), findsOneWidget);
      final page = buildMenuPage(m, m.pages.last).settings!;
      final rows = page.shown!.rows;
      final row = rows.whereType<UiSettingSlider>().single;
      expect(row.id, 'mouseSensitivity');
      expect(row.text, '100 %');
      expect(row.value, 0.5);
      // The row comes after Input and Button Prompts.
      expect(rows.indexOf(row), 2);
      expect(find.byType(UiSliderBar), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(
        tester.widget<UiSettingPanel>(find.byType(UiSettingPanel)).setting?.id,
        'mouseSensitivity',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await save(tester, key, 'controls_${id}_100');
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(prefs[mouseSensitivityKey], '200');
      expect(text('200 %'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await save(tester, key, 'controls_${id}_200');
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(prefs[mouseSensitivityKey], '50');
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(prefs.containsKey(mouseSensitivityKey), isFalse);
      // The Audio tab's volume sliders, for a look beside the row.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(m.settingsTab, 1);
      expect(text('Master Volume'), findsWidgets);
      await save(tester, key, 'audio_$id');
      expect(tester.takeException(), isNull);
    }
  }, skip: !ready);
}

@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/developer_options.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The Debug tab of an episode's More Options over the game folder, with
/// the developer option on.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  testWidgets('More Options has a Debug tab of the episode\'s shipped '
      'debug menu, whose press starts that scene in a new playthrough', (
    tester,
  ) async {
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in [1, 2])
          s: await readMenuSeason(catalog[s]!.first.path, null, const []),
      },
    ))!;
    final kit = (await tester.runAsync(() => loadMenuKit(sound: false)))!.kit;
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <Map<String, Object?>>[];
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: UiTheme(
            kit: kit,
            child: GameMenu(
              catalog: catalog,
              stores: const {},
              seasons: seasons,
              options: PlayerOptions(
                inputDevice: InputDevice.auto,
                pads: const [],
                renderPrefs: const {brightnessKey: '100', developerKey: '1'},
                onInputDevice: (_) {},
                onRenderPref: (_, _) {},
                bindings: InputBindings.defaults(),
                onBindings: (_) {},
              ),
              onStart: (s) => started.add(s.start),
              onExit: () {},
            ),
          ),
        ),
      ),
    );
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    state.open('episode:ep101');
    await tester.pump();
    // E switches to the next tab.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    // The debug menu is read on a worker isolate.
    for (var i = 0; i < 40 && state.debugMenus.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();
    }
    final entries = state.debugMenus.values.single;
    final scenes = [
      for (final d in entries)
        if (d.script != null) d,
    ];
    expect(scenes, isNotEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await _shoot(tester, key, 'more_options_debug_ep101');
    // Enter starts the first scene, which has the focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(started.single['kind'], 'debug');
    expect(scenes.map((d) => d.script), contains(started.single['script']));
    expect(started.single['slot'], startsWith('saveslot'));
    await tester.pump(const Duration(seconds: 2));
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

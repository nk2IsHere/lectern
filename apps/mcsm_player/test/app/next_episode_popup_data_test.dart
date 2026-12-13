@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_shot.dart';
import 'package:mcsm_player/src/app/menu/next_episode_popup.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The popup at an episode's end: Next Episode starts the episode as the
/// end of the episode gave it, Main Menu leaves the main page without a
/// start. `MCSM_SHOT=<file>` keeps a picture of the popup.
void main() {
  final catalog = readCatalog();
  final episodes = [...?catalog[1]?.where((e) => e.isEpisode)];

  testWidgets('the end of an episode asks before the next one', (tester) async {
    final kit = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...UiSkin.textures, ...menuArt],
          fallbacks: [seasonDir(1)],
        ),
      ),
    ))!;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <MenuStart>[];
    final menu = GlobalKey<GameMenuState>();
    final shot = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: shot,
          child: UiTheme(
            kit: kit,
            child: GameMenu(
              key: menu,
              catalog: catalog,
              stores: const {},
              options: PlayerOptions(
                inputDevice: InputDevice.auto,
                pads: const [],
                renderPrefs: const {brightnessKey: '100'},
                onInputDevice: (_) {},
                onRenderPref: (_, _) {},
                bindings: InputBindings.defaults(),
                onBindings: (_) {},
              ),
              onStart: started.add,
              onExit: () {},
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40 && menu.currentState?.seasons[1] == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();
    }
    final next = (
      entry: episodes[1],
      start: <String, Object?>{
        'kind': 'episode',
        'choices': 'save',
        'slot': 'saveslot2.bundle',
      },
    );
    offerNextEpisode(menu, next, () => true);
    await tester.pump(const Duration(milliseconds: 400));
    final state = menu.currentState!;
    expect(state.popup?.header, 'Episode Complete');
    expect(state.popup!.message, contains('Episode 2'));
    if (Platform.environment['MCSM_SHOT'] case final out?) {
      await tester.runAsync(() async {
        await takeMenuShot(shot, 1, File(out), (_) {});
        // The shot writes its file after it returns.
        await Future<void>.delayed(const Duration(seconds: 2));
      });
    }
    // Main Menu closes the popup and starts nothing.
    state.popup!.buttons.last.onPressed();
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.popup, isNull);
    expect(started, isEmpty);
    // Next Episode starts the episode as the end gave it.
    offerNextEpisode(menu, next, () => true);
    await tester.pump(const Duration(milliseconds: 400));
    state.popup!.buttons.first.onPressed();
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.popup, isNull);
    expect(started.single.entry.path, episodes[1].path);
    expect(started.single.start['slot'], 'saveslot2.bundle');
  }, skip: episodes.length < 2);
}

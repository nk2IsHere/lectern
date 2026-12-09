import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show PlayerVolume;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/menu/menu_volumes.dart';
import 'package:mcsm_player/src/app/setup/game_tab.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart';
import 'package:mcsm_player/src/app/setup/setup_screen.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_fixtures.dart';

/// The setup's tabs in each state of the approved mockups, drawn with the
/// S2 season's kit of the game folder, and the Games tab of the installs
/// that this computer holds. `MCSM_UI_SHOTS` gets the frames at 1920 by
/// 1080, 1920 by 1048 and 1280 by 720.
void main() {
  final s2 = '${gameDir()}/s2';
  final skip = !File('$s2/metadata.yml').existsSync();
  final out = Platform.environment['MCSM_UI_SHOTS'];

  Future<UiKit> kit(WidgetTester tester) async => (await tester.runAsync(
    () async => UiKit(
      await UiAssets.load(
        s2,
        textures: [...setupTextures, ownBackdrop],
        fallbacks: const ['../../mods/ui/s2', '../../mods/ui/s1'],
      ),
    ),
  ))!;

  Future<void> shoot(
    WidgetTester tester,
    UiKit kit,
    String name,
    UiSettingsPage page,
  ) async {
    for (final (w, h) in const [
      (1920.0, 1080.0),
      (1920.0, 1048.0),
      (1280.0, 720.0),
    ]) {
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) => RepaintBoundary(
            key: key,
            child: UiActiveInputScope(
              child: UiTheme(
                kit: kit,
                child: setupView(page, MenuLook.kit.ui.still),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      // A focus below the list's first page scrolls into view.
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      if (out == null || out.isEmpty) continue;
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory(out).createSync(recursive: true);
        File(
          '$out/${name}_${w.toInt()}x${h.toInt()}.png',
        ).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  }

  final actions = SetupActions(onTab: (_) {}, onBack: () {});
  final states = [
    ('1_games', found, 0, 's1'),
    ('2_games_problem', problem, 0, 's2'),
    ('2b_games_two', two, 0, 's2'),
    ('3_folder', found, 1, 'female'),
    ('4_conversion', converting, 2, 'ep201'),
    ('4b_conversion_before', found, 2, 'sounds'),
    ('4a_sounds', sounds, 2, 'sounds'),
    ('5_conversion_stopped', stopped, 2, 'ep201'),
    ('4e_conversion_music', converting, 2, 'music'),
    ('4c_first_ep101', ownerFirst(), 2, 'ep101'),
    ('4c_first_now', ownerFirst(), 2, 'now'),
    ('4c_first_all', ownerFirst(), 2, 'all'),
    ('4d_parallel_now', parallel(), 2, 'now'),
    ('4d_parallel_ep101', parallel(), 2, 'ep101'),
    ('4d_parallel_ep102', parallel(), 2, 'ep102'),
    ('4f_balance_one', balancingOne(), 2, 'b1'),
    ('4f_balance_one_now', balancingOne(), 2, 'now'),
    ('4g_balance_waits', holdingOne(), 2, 'b1'),
    ('4h_balance_two', balancingTwo(), 2, 'b2'),
    ('4h_balance_two_now', balancingTwo(), 2, 'now'),
    ('4i_balance_row', parallel(), 2, 'b1'),
    ('6_ready', ready, 3, 'checks'),
  ];

  testWidgets('the setup in the states of the mockups', (tester) async {
    addTearDown(tester.view.reset);
    final k = await kit(tester);
    for (final (name, state, tab, focus) in states) {
      await shoot(
        tester,
        k,
        name,
        setupPage(
          state,
          actions,
          tab: tab,
          focus: focus,
          home: home,
          volumes: volumeRows(
            value: (v) => v == PlayerVolume.music ? 0.4 : 1,
            onChanged: (_, _) {},
          ),
        ),
      );
    }
    await shoot(
      tester,
      k,
      '7_settings_game',
      UiSettingsPage(
        path: const ['Main Menu', 'Settings'],
        tab: 5,
        onTab: (_) {},
        onBack: () {},
        focus: 'installs',
        tabs: [
          for (final n in const [
            'Controls',
            'Audio',
            'Display',
            'Graphics',
            'Gameplay',
          ])
            UiSettingsTab(n.toLowerCase(), n, const []),
          gameTab(
            readCatalog(),
            open: (_) {},
            setup: SetupController(state: const SetupState()),
            confirm: (_, _, _) {},
          ),
        ],
      ),
    );
  }, skip: skip);

  testWidgets("the Games tab of this computer's installs", (tester) async {
    addTearDown(tester.view.reset);
    final k = await kit(tester);
    final c = SetupController(state: const SetupState(cores: 10));
    await tester.runAsync(() async {
      await c.search();
      await c.chooseFolder(mcsmPath(''));
    });
    for (final s in c.state.installs.values) {
      expect(s.report, isNotNull);
    }
    for (final (tab, focus) in const [(0, 's1'), (0, 's2'), (1, 'where')]) {
      c.setTab(tab);
      await shoot(
        tester,
        k,
        'here_${setupTabIds[tab]}_$focus',
        setupPageOf(c, focus: focus),
      );
    }
  }, skip: skip || Platform.environment['MCSM_SETUP_SEARCH'] == null);
}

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
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart'
    show settingsTabIds;
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/update/updater.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_update/mcsm_update.dart';

/// The Import Episodes row of Settings, Game before an import, while one
/// runs and after it, over the game folder's seasons. The import takes
/// three S2 episodes of a game folder from another computer into a game
/// folder of its own through a fake tool that waits halfway.
/// `MCSM_UI_SHOTS` gets the frames at 1920 by 1080 and 1280 by 720.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  testWidgets('the import before, during and after its run', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('mcsm-import-menu-');
    // A short path for the row's description, as a disk of the other
    // computer has.
    final usb = Directory('/tmp').createTempSync('USB');
    addTearDown(() {
      tmp.deleteSync(recursive: true);
      usb.deleteSync(recursive: true);
    });
    final from = '${usb.path}/Lectern/game', game = '${tmp.path}/game';
    for (final (g, names) in [
      (from, ['ep201', 'ep202', 'ep202_female', 'ep203', 'ep204']),
      (game, ['ep201']),
    ]) {
      for (final n in ['s2', ...names]) {
        File('$g/$n/${SliceOverlays.metadataFile}')
          ..createSync(recursive: true)
          ..writeAsStringSync(
            'format: $gameFormat\n'
            '${n == 's2' ? '' : 'dependencies: [s2]\n'}',
          );
        if (n != 's2') File('$g/$n/manifest.json').writeAsStringSync('{}');
      }
    }
    final go = '${tmp.path}/go';
    final tool = File('${tmp.path}/mcsm')
      ..writeAsStringSync('''
#!/bin/sh
echo 'progress: import 1/5 ep201'
echo 'ep201: this game folder has it; kept (--replace takes it)'
for o in ep202 ep202_female; do
  echo "progress: import 2/5 \$o"
  echo "progress: \$o rebuilding"
  echo "\$o: rebased over s2, 410 files of its own"
  echo "\$o: taken in"
done
echo 'progress: import 4/5 ep203'
echo 'progress: ep203 rebuilding'
echo 'ep203: rebased over s2, 388 files of its own'
echo 'progress: ep203 compiling Metal libraries'
n=0
while [ ! -f $go ] && [ \$n -lt 600 ]; do sleep 0.1; n=\$((n+1)); done
echo 'ep203: Metal libraries added, 1032'
echo 'ep203: taken in'
echo 'progress: import 5/5 ep204'
echo 'ep204: taken in'
echo 'import: 4 taken, 1 kept, 0 left out'
''');
    Process.runSync('chmod', ['+x', tool.path]);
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
    final saved = Updater.shared;
    addTearDown(() => Updater.shared = saved);
    final u = Updater.shared = Updater(
      data: '${tmp.path}/data',
      current: const PlayerVersion(0, 3, 0),
      bundle: '${tmp.path}/apps/Lectern',
    )..log = (_) {};
    final setup = SetupController.shared;
    final before = setup.imports;
    addTearDown(() => setup.imports = before);
    Future<void>? run;
    final states = <String, Future<void> Function()>{
      'idle': () async => setup.imports = null,
      'working': () async {
        await tester.runAsync(() async {
          run = setup.importEpisodes(
            [from],
            game: game,
            tool: tool.path,
            log: File('${tmp.path}/logs/setup.log'),
            freeBytes: (_) async => 1 << 50,
          );
          for (var i = 0; i < 200 && setup.imports?.current != 'ep203'; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        expect(setup.importing, isTrue);
      },
      'done': () async {
        File(go).createSync();
        await tester.runAsync(() => run!);
        expect(setup.imports!.finished, isTrue);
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
      u
        ..latest = null
        ..checked = DateTime.now()
        ..failure = null;
      if (File(go).existsSync()) File(go).deleteSync();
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
      state.open('settings');
      state.setSettingsTab(settingsTabIds.indexOf('game'));
      await tester.pump(const Duration(milliseconds: 400));
      // The focus goes from Version down to Import Episodes.
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      final size = '${look.id}_${w.toInt()}x${h.toInt()}';
      for (final MapEntry(key: name, value: set) in states.entries) {
        await set();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        await _shoot(tester, key, 'import_${name}_$size');
      }
      for (final n in ['ep202', 'ep202_female', 'ep203', 'ep204']) {
        expect(busyOverlays, isNot(contains(n)));
      }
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

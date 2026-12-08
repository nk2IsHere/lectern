import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The setup's look made by the `mcsm` tool from S2's install
/// (`MCSM_S2`), from S1's alone (`MCSM_S1`) and from none, each loaded and
/// drawn on a Games tab. `MCSM_SETUP_UI` is the folder that the looks are
/// made in, and `MCSM_UI_SHOTS` gets the frames.
void main() {
  final env = Platform.environment;
  final base = env['MCSM_SETUP_UI'];
  final looks = [
    ('s2', env['MCSM_S2']),
    ('s1', env['MCSM_S1']),
    ('none', null),
  ];
  for (final (name, install) in looks) {
    final dir = base == null ? null : '$base/$name';
    testWidgets('the Games tab in the look of $name', (tester) async {
      if (install != null) {
        final made = (await tester.runAsync(() async {
          final r = await checkInstall(install);
          return makeMenuFiles(r, root: dir);
        }));
        expect(made, isNull);
      }
      final mods = '${Directory.current.path}/../../mods/ui';
      final assets = (await tester.runAsync(() async {
        await (FontLoader(ownFont)..addFont(
              Future.value(
                ByteData.sublistView(
                  File('assets/fonts/Monocraft.ttf').readAsBytesSync(),
                ),
              ),
            ))
            .load();
        return loadSetupLook(dir: setupLookDir(dir) ?? '$dir/none', mods: mods);
      }))!;
      switch (name) {
        case 's2':
          expect(assets.font('GameplayBodySmall')?.name, 'GameplayBodySmall');
          expect(assets.image(MenuLook.kit.ui.still), isNotNull);
        case 's1':
          expect(assets.font('GameplayBodySmall')?.name, 'mojangBitmap_small');
          expect(setupBackdropOf(assets), ownBackdrop);
        default:
          expect(assets.font('GameplayBodySmall'), isNull);
          expect(assets.textFamily, ownFont);
          expect(setupBackdropOf(assets), ownBackdrop);
          expect(assets.image('ui_listButton_background'), isNotNull);
      }
      addTearDown(tester.view.reset);
      for (final (w, h) in const [(1920.0, 1080.0), (1280.0, 720.0)]) {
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
                  kit: UiKit(assets),
                  child: _games(setupBackdropOf(assets)),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final out = env['MCSM_UI_SHOTS'];
        if (out == null || out.isEmpty) continue;
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await b.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory(out).createSync(recursive: true);
          File(
            '$out/look_${name}_${w.toInt()}.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }, skip: dir == null || (name != 'none' && install == null));
  }
}

Widget _games(String backdrop) => UiView(
  fill: true,
  background: const ColoredBox(color: Color(0xFF000000)),
  child: Stack(
    fit: StackFit.expand,
    children: [
      UiImage(backdrop, cover: true),
      const ColoredBox(color: Color(0xA6000000)),
      UiSettingsScreen(
        UiSettingsPage(
          path: const ['Game Setup'],
          tab: 0,
          onTab: (_) {},
          onBack: () {},
          focus: 's1',
          tabs: [
            UiSettingsTab('games', 'Games', [
              UiSettingButton(
                's1',
                'Season One',
                action: 'Found in GOG',
                plain: true,
                onPressed: () {},
                actions: [UiRowAction('Choose Folder', () {})],
                description:
                    'Installed from GOG in ~/Games/Heroic/Minecraft Story '
                    'Mode. It is the Windows version of the game and all its '
                    'files are there.',
              ),
              UiSettingButton(
                's2',
                'Season Two',
                action: 'Found in Steam',
                plain: true,
                onPressed: () {},
              ),
              UiSettingButton(
                'search',
                'Search Again',
                action: 'Search',
                onPressed: () {},
              ),
            ]),
            const UiSettingsTab('folder', 'Game Folder', []),
            const UiSettingsTab('conversion', 'Conversion', []),
            const UiSettingsTab('ready', 'Ready', []),
          ],
        ),
      ),
    ],
  ),
);

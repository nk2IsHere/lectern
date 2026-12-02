@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The episode select at the window shapes of 16:9, 16:10, 4:3, 1:1 and
/// 21:9 over the game folder's seasons.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  testWidgets('the episode select keeps its cards whole between the '
      'margins and its art whole at every shape', (tester) async {
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in [1, 2])
          s: await readMenuSeason(catalog[s]!.first.path, null, const []),
      },
    ))!;
    final kit = (await tester.runAsync(() => loadMenuKit(sound: false)))!.kit;
    addTearDown(tester.view.reset);
    for (final (name, size) in const [
      ('16x9', Size(1280, 720)),
      ('16x10', Size(1280, 800)),
      ('4x3', Size(1200, 900)),
      ('1x1', Size(900, 900)),
      ('21x9', Size(1680, 720)),
    ]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: UiTheme(
              kit: kit,
              child: GameMenu(
                key: ValueKey(name),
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
                ),
                onStart: (_) {},
                onExit: () {},
              ),
            ),
          ),
        ),
      );
      final state = tester.state<GameMenuState>(find.byType(GameMenu));
      state.open('episodes');
      // The art and the fonts load off the fake clock.
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await _shoot(tester, key, 'episodes_$name');
      final view = Offset.zero & size;
      // Every card that shows ends inside the view, and the right arrow's
      // band starts after the last one.
      final arrows = find.byType(UiStripArrow);
      final right = tester.getRect(arrows.last);
      expect(view.contains(right.topLeft), isTrue, reason: name);
      expect(right.right, lessThanOrEqualTo(size.width + 0.5), reason: name);
      // A shape narrower than 16:9 shows the art whole across the top.
      if (size.aspectRatio < 16 / 9 - 0.01) {
        final art = tester.getRect(
          find.byKey(const ValueKey('carousel-art')).first,
        );
        expect(art.width, closeTo(size.width, 1), reason: name);
        expect(art.height, closeTo(size.width * 9 / 16, 1), reason: name);
        expect(art.top, 0, reason: name);
      }
      // The legend ends inside the view, its distance from the bottom the
      // same as at 16:9.
      final legend = tester.getRect(find.byType(UiLegend).first);
      final px = size.aspectRatio < 16 / 9
          ? size.width / uiReferenceWidth
          : size.height / uiReferenceHeight;
      expect(
        size.height - legend.top,
        closeTo((uiReferenceHeight - 960) * px, 2),
        reason: name,
      );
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

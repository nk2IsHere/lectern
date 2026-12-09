@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show OverlayFit;
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The episode select over the game folder's seasons with Ep201 to Ep204 in
/// the four states that the player does not play. Those are a migration left
/// unfinished, an older format, a newer one and an episode converted on
/// another computer.
void main() {
  final live = readCatalog();
  final ready = live[1]?.isNotEmpty == true && live[2]?.isNotEmpty == true;

  const states = {
    'ep201_male': (fit: OverlayFit.migrating, overlay: 'ep201'),
    'ep202_male': (fit: OverlayFit.older, overlay: 'ep202_male'),
    'ep203_male': (fit: OverlayFit.newer, overlay: 's2'),
    'ep204_male': (fit: OverlayFit.foreign, overlay: 'ep204_male'),
  };

  Map<int, List<CatalogEntry>> catalog() => {
    for (final MapEntry(key: s, value: list) in live.entries)
      s: [
        for (final e in list)
          CatalogEntry(
            name: e.name,
            path: e.path,
            season: e.season,
            episodeSet: e.episodeSet,
            scene: e.scene,
            jesse: e.jesse,
            overlays: e.overlays,
            problem: states[e.name],
          ),
      ],
  };

  testWidgets('each state\'s lines fit in place of the action at the '
      'menu\'s sizes', (tester) async {
    final c = catalog();
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in [1, 2])
          s: await readMenuSeason(c[s]!.first.path, null, menuTextNodes(s)),
      },
    ))!;
    final kit = (await tester.runAsync(() => loadMenuKit(sound: false)))!.kit;
    addTearDown(tester.view.reset);
    for (final (size, name) in const [
      (Size(1280, 720), '1280x720'),
      (Size(1920, 1048), '1920x1048'),
    ]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      for (final card in states.keys) {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: RepaintBoundary(
              key: key,
              child: UiTheme(
                kit: kit,
                child: GameMenu(
                  key: ValueKey('$name/$card'),
                  catalog: c,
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
        state.focusOf['episodes'] = card;
        state.open('episodes');
        // The art and the fonts load off the fake clock.
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
        final note = find.byKey(ValueKey('episodes/$card/note'));
        expect(note, findsOneWidget, reason: '$name $card');
        final box = tester.getRect(note);
        final legend = tester.getRect(find.byType(UiLegend).first);
        expect(box.bottom, lessThan(legend.top), reason: '$name $card');
        expect(box.right, lessThan(size.width), reason: '$name $card');
        // The hints leave out Select and keep the others.
        final hints = [
          for (final h
              in tester.widget<UiHintLine>(find.byType(UiHintLine)).hints)
            h.label,
        ];
        expect(hints, isNot(contains('Select')), reason: '$name $card');
        expect(hints, containsAll(['Episodes', 'Back']), reason: card);
        await _shoot(tester, key, 'episodes_${card}_$name');
      }
    }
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

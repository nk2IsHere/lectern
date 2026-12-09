@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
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
import 'package:mcsm_player/src/app/setup/game_tab.dart' show setupMenuPage;
import 'package:mcsm_player/src/app/setup/ready_popup.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart';
import 'package:mcsm_player/src/app/setup/setup_screen.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup/setup_fixtures.dart';

/// The first conversion's ready popup over the setup, the main page's
/// panel of the conversion and its popup, and the episode select's cards of
/// the episodes in work, drawn with the game folder's kits over the
/// fixtures' conversions. `MCSM_UI_SHOTS` gets the frames at 1920 by 1080
/// and 1280 by 720.
void main() {
  final full = readCatalog();
  final ready = full[1]?.isNotEmpty == true && full[2]?.isNotEmpty == true;
  final out = Platform.environment['MCSM_UI_SHOTS'];
  const sizes = [(1920.0, 1080.0), (1280.0, 720.0)];

  Map<int, List<CatalogEntry>> only(Set<String> names) => {
    for (final MapEntry(:key, :value) in full.entries)
      if (value.any((e) => names.contains(e.name)))
        key: [
          for (final e in value)
            if (names.contains(e.name)) e,
        ],
  };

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

  Future<UiKit> menuKit(WidgetTester tester, MenuLook look) async =>
      (await tester.runAsync(() => loadMenuKit(sound: false, look: look)))!.kit;

  testWidgets('the ready popup over the setup', (tester) async {
    addTearDown(tester.view.reset);
    final s2 = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...setupTextures, ownBackdrop],
          fallbacks: const ['../../mods/ui/s2', '../../mods/ui/s1'],
        ),
      ),
    ))!;
    final s1 = await menuKit(tester, MenuLook.fromId('s1'));
    final actions = SetupActions(onTab: (_) {}, onBack: () {}, onPlay: () {});
    for (final (look, kit) in [('s2', s2), ('s1', s1)]) {
      for (final (name, state, tab, focus, seasons) in [
        ('popup_one', ownerFirst(), 2, 'now', [1]),
        ('popup_both', parallel(), 2, 'now', [1, 2]),
        ('popup_over_folder', ownerFirst(), 1, 'jobs', [1]),
        ('conversion_play_row', parallel(), 2, 'play', <int>[]),
      ]) {
        for (final (w, h) in sizes) {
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
                    child: setupView(
                      setupPage(
                        state,
                        actions,
                        tab: tab,
                        focus: focus,
                        home: home,
                      ),
                      MenuLook.kit.ui.still,
                      over: seasons.isEmpty
                          ? null
                          : setupReadyPopup(
                              seasons,
                              onMenu: () {},
                              onStay: () {},
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
          await save(tester, key, '${name}_${look}_${w.toInt()}x${h.toInt()}');
        }
      }
    }
  }, skip: !ready);

  Future<void> menuShots(
    WidgetTester tester, {
    required String name,
    required MenuLook look,
    required SetupState state,
    required Set<String> held,
    required Future<void> Function(
      GameMenuState m,
      Future<void> Function(String) shot,
    )
    steps,
  }) async {
    final catalog = only(held);
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in catalog.keys)
          s: await readMenuSeason(
            catalog[s]!.first.path,
            null,
            menuTextNodes(s),
          ),
      },
    ))!;
    final kit = await menuKit(tester, menuLookOf(catalog, look));
    final told = {...SetupController.shared.announced};
    for (final (w, h) in sizes) {
      SetupController.shared
        ..state = state
        ..announced.clear()
        ..announced.addAll(told);
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: UiTheme(
              kit: kit,
              child: GameMenu(
                key: UniqueKey(),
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
      // The logos are the app's assets, which load outside the fake time.
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      final m = tester.state<GameMenuState>(find.byType(GameMenu));
      await steps(m, (shot) async {
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        await save(tester, key, '${name}_${shot}_${w.toInt()}x${h.toInt()}');
      });
    }
  }

  Finder text(String t) =>
      find.byWidgetPredicate((w) => w is UiText && w.text == t);
  Finder hint(String t) =>
      find.descendant(of: find.byType(UiHintLine), matching: text(t));

  testWidgets('the main page shows the panel, F and a click open the '
      'Conversion tab, and the popup of a ready episode shows once', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    addTearDown(() {
      SetupController.shared
        ..state = const SetupState()
        ..announced.clear();
    });
    for (final (look, id) in [
      (MenuLook.fromId('s2'), 's2'),
      (MenuLook.fromId('s1'), 's1'),
    ]) {
      SetupController.shared.announced
        ..clear()
        ..addAll([1, 2]);
      await menuShots(
        tester,
        name: 'main_$id',
        look: look,
        state: parallel(),
        held: {'ep101_male', 'ep201_male'},
        steps: (m, shot) async {
          expect(text('Converting the Game'), findsOneWidget);
          expect(text('Ready to play'), findsNWidgets(2));
          expect(hint('Conversion'), findsOneWidget);
          expect(m.popup, isNull);
          await shot('panel');
          await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
          await tester.pump(const Duration(milliseconds: 400));
          expect(m.pages.last, setupMenuPage);
          expect(SetupController.shared.tab, setupTabIds.indexOf('conversion'));
          m.back();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(text('Converting the Game'), warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 400));
          expect(m.pages.last, setupMenuPage);
          m.back();
          await tester.pump(const Duration(milliseconds: 400));
          // Season Two's first episode becomes playable while the main
          // page shows: its popup, with the popup's own hints.
          SetupController.shared.announced.remove(2);
          SetupController.shared.state = parallel();
          await tester.pump();
          expect(m.popup?.message, startsWith('Season Two, Episode 1'));
          expect(hint('OK'), findsOneWidget);
          expect(hint('Conversion'), findsNothing);
          await shot('popup');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump(const Duration(milliseconds: 400));
          expect(m.popup, isNull);
          SetupController.shared.state = parallel();
          await tester.pump();
          expect(m.popup, isNull, reason: 'once per season');
        },
      );
    }
    // A paused conversion and Season One's first episode alone, which
    // gives the menu S1's look.
    SetupController.shared.announced
      ..clear()
      ..add(1);
    final first = ownerFirst();
    await menuShots(
      tester,
      name: 'main_first',
      look: MenuLook.fromId('s2'),
      state: first,
      held: {'ep101_male'},
      steps: (m, shot) async {
        expect(text('23 min'), findsOneWidget);
        await shot('panel');
        SetupController.shared.state = first.copyWith(
          conversion: SetupConversion(
            episodes: first.conversion.episodes,
            balances: first.conversion.balances,
            paused: true,
          ),
        );
        await tester.pump();
        expect(text('Conversion Paused'), findsOneWidget);
        await shot('paused');
      },
    );
  }, skip: !ready);

  testWidgets('the episode select shows the episodes in work in their '
      'places, in grey with a plain note', (tester) async {
    addTearDown(tester.view.reset);
    addTearDown(() {
      SetupController.shared
        ..state = const SetupState()
        ..announced.clear();
    });
    for (final (look, id) in [
      (MenuLook.fromId('s2'), 's2'),
      (MenuLook.fromId('s1'), 's1'),
    ]) {
      SetupController.shared.announced.addAll([1, 2]);
      await menuShots(
        tester,
        name: 'episodes_$id',
        look: look,
        state: parallel(),
        held: {'ep101_male', 'ep201_male'},
        steps: (m, shot) async {
          m.open('episodes');
          await tester.pump();
          final carousel = tester.state<UiCarouselState>(
            find.byType(UiCarousel),
          );
          final cards = carousel.widget.page.cards;
          expect(
            [for (final c in cards) c.id],
            [
              for (var n = 1; n <= 8; n++) 'ep10${n}_male',
              for (var n = 1; n <= 5; n++) 'ep20${n}_male',
            ],
          );
          for (final c in cards) {
            final ready = c.id == 'ep101_male' || c.id == 'ep201_male';
            expect(c.unavailable, !ready, reason: c.id);
            if (!ready) expect(c.noteWarns, isFalse);
          }
          expect(cards[carousel.index].id, 'ep101_male');
          await shot('ep101_ready');
          // Story order: S1's eight episodes, then S2's.
          for (final (steps, card) in [
            (1, 'ep102_male'),
            (1, 'ep103_male'),
            (7, 'ep202_male'),
          ]) {
            for (var i = 0; i < steps; i++) {
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(cards[carousel.index].id, card);
            await shot(card);
          }
        },
      );
    }
  }, skip: !ready);

  testWidgets('a click on an episode in work selects it from a ready '
      "episode's button, as Right does", (tester) async {
    addTearDown(tester.view.reset);
    addTearDown(() {
      SetupController.shared
        ..state = const SetupState()
        ..announced.clear();
    });
    SetupController.shared.announced.addAll([1, 2]);
    await menuShots(
      tester,
      name: 'click_in_work',
      look: MenuLook.fromId('s2'),
      state: parallel(),
      held: {'ep101_male', 'ep201_male'},
      steps: (m, shot) async {
        m.open('episodes');
        await tester.pump(const Duration(milliseconds: 400));
        final carousel = tester.state<UiCarouselState>(find.byType(UiCarousel));
        String selected() => carousel.widget.page.cards[carousel.index].id;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        Future<void> click(String card) async {
          final at = tester.getCenter(find.byKey(ValueKey('episodes/$card')));
          await mouse.moveTo(at);
          await tester.pump(const Duration(milliseconds: 100));
          await mouse.down(at);
          await mouse.up();
          await tester.pump(const Duration(milliseconds: 400));
        }

        // A click on a ready episode's card moves the focus to its button.
        // A click on the next card, whose episode is in work and has no
        // button, selects that card at once, also after the tool's next
        // lines.
        await click('ep101_male');
        expect(selected(), 'ep101_male');
        await click('ep102_male');
        expect(selected(), 'ep102_male');
        SetupController.shared.state = parallel();
        await tester.pump(const Duration(milliseconds: 400));
        expect(selected(), 'ep102_male');
        await shot('ep102_male');
        await click('ep101_male');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 400));
        expect(selected(), 'ep102_male');
        await mouse.removePointer();
      },
    );
  }, skip: !ready);
}

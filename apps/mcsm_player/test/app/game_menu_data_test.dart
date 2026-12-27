@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show keepVerbGapsPref;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiReplica;

/// The game folder's seasons, read with their texts from read-only
/// copies of nothing: the stores stay untouched.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  test('the catalog lists each season\'s episodes in order, then its '
      'scenes', () {
    final s1 = catalog[1]!.map((e) => e.name).toList();
    expect(s1.first, 'ep101_male');
    expect(s1.indexOf('ep102_male'), greaterThan(s1.indexOf('ep101_male')));
    expect(s1.last, 'adv_forestTreehouse');
    expect(catalog[2]!.first.name, 'ep201_male');
    expect(episodeOf(catalog, 'Minecraft202')?.name, 'ep202_male');
  }, skip: !ready);

  test(
    'a season\'s saves leave out the other season\'s, which a store made '
    'from the shared one holds',
    () async {
      final store = _store(2)!;
      final otherSets = {
        for (final e in catalog[1]!) e.episodeSet.toLowerCase(),
      };
      final own = await readMenuSeason(
        catalog[2]!.first.path,
        store,
        const [],
        otherSeasons: otherSets,
      );
      expect(
        own.saves.where((s) => otherSets.contains(s.project.toLowerCase())),
        isEmpty,
      );
      final all = await readMenuSeason(catalog[2]!.first.path, store, const []);
      expect(all.saves.length, greaterThanOrEqualTo(own.saves.length));
    },
    skip: !ready || _store(2) == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'a season\'s texts come from its own menus; a pref write keeps the '
    'store\'s index and creates a key the prefs lack',
    () async {
      final s2 = await readMenuSeason(
        catalog[2]!.first.path,
        null,
        menuTextNodes(2),
      );
      expect(s2.texts['label_settings'], 'Settings');
      expect(
        s2.texts['episodes_panelTitleEpisode1'],
        contains('HERO IN RESIDENCE'),
      );
      final s1 = await readMenuSeason(
        catalog[1]!.first.path,
        null,
        menuTextNodes(1),
      );
      expect(s1.texts['epi_title1'], contains('The Order of the Stone'));
      final tmp = Directory.systemTemp.createTempSync('mcsm_menu');
      addTearDown(() => tmp.deleteSync(recursive: true));
      await writeMenuPrefs(catalog[2]!.first.path, tmp.path, {
        'Volume Music': 0.3,
        'Enable Subtitles': false,
        keepVerbGapsPref: 1,
      });
      expect(File('${tmp.path}/store.json').existsSync(), isFalse);
      final back = await readMenuSeason(
        catalog[2]!.first.path,
        tmp.path,
        const [],
      );
      expect(back.prefs['Volume Music'], closeTo(0.3, 1e-6));
      expect(back.prefs['Enable Subtitles'], false);
      // The prefs lack the player's own reticle option until a write
      // creates it.
      expect(back.prefs[keepVerbGapsPref], 1);
    },
    skip: !ready,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  testWidgets('the menu walks from the main page to an episode\'s New Game '
      'and back, and shows each page', (tester) async {
    final seasons = (await tester.runAsync(
      () async => {
        for (final s in [1, 2])
          s: await readMenuSeason(
            catalog[s]!.first.path,
            _store(s),
            menuTextNodes(s),
          ),
      },
    ))!;
    final kit = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...UiSkin.textures, ...menuArt],
          fallbacks: [seasonDir(1)],
        ),
      ),
    ))!;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <String>[];
    var exits = 0;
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
                renderPrefs: const {brightnessKey: '100'},
                onInputDevice: (_) {},
                onRenderPref: (_, _) {},
                bindings: InputBindings.defaults(),
                onBindings: (_) {},
              ),
              onStart: (s) =>
                  started.add('${s.entry.name} ${jsonEncode(s.start)}'),
              onExit: () => exits++,
            ),
          ),
        ),
      ),
    );
    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 400));
      await _shoot(tester, key, name);
    }

    Future<void> key0(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }

    // Both seasons' controls diagrams come with their labels' texts.
    for (final season in [1, 2]) {
      final r = UiReplica()..apply(seasons[season]!.diagrams!);
      final kbm = r.screens['diagram:kbm']!.items.values;
      expect(
        kbm.where((i) => i.values['shown'] == true && i.values['text'] != ''),
        isNotEmpty,
        reason: 'S$season',
      );
    }
    await shot('menu_main');
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    // The episode select lists both seasons' episodes in story order. The
    // check slices, the treehouse and the treasure room, show only with
    // Enable Developer Options, which is off here.
    state.open('episodes');
    await tester.pump();
    await shot('menu_episodes');
    final carousel = tester.state<UiCarouselState>(find.byType(UiCarousel));
    final cards = [for (final c in carousel.widget.page.cards) c.id];
    expect(cards.first, 'ep101_male');
    expect(cards.indexOf('ep201_male'), cards.indexOf('ep108_male') + 1);
    expect(cards, isNot(contains('adv_forestTreehouse')));
    expect(cards.last, 'ep205_male');
    // The row opens at the episode that the saves of the data folder have as
    // the last one played.
    while (carousel.index > 0) {
      await key0(LogicalKeyboardKey.arrowLeft);
    }
    // The arrow buttons at the row's ends: the left one takes no click at
    // the first card, the right one moves the selection a card.
    final arrows = find.byType(UiStripArrow);
    expect(arrows, findsNWidgets(2));
    await tester.tap(arrows.first, warnIfMissed: false);
    await tester.pump();
    expect(carousel.index, 0);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(arrows.last));
    await tester.pump();
    await shot('menu_episodes_arrow_hover');
    await mouse.removePointer();
    await tester.tap(arrows.last);
    await tester.pump();
    expect(carousel.index, 1);
    await key0(LogicalKeyboardKey.arrowLeft);
    // Right moves the selection along the cards and Enter goes up to the
    // card's button.
    for (var i = 0; i < cards.indexOf('ep202_male'); i++) {
      await key0(LogicalKeyboardKey.arrowRight);
    }
    expect(cards[carousel.index], 'ep202_male');
    await shot('menu_episodes_ep202');
    await key0(LogicalKeyboardKey.enter);
    await key0(LogicalKeyboardKey.enter);
    expect(started.single, startsWith('ep202_male '));
    started.clear();
    // More Options: a Continue for each playthrough with a save of the
    // episode, then the first New Game, which asks first in a playthrough
    // with saves. Cancel has the focus.
    state.open('episode:ep202_male');
    await tester.pump();
    await shot('menu_episode202');
    final continues = {
      for (final s in seasons[2]!.saves)
        if (s.project == 'Minecraft202') s.slot,
    }.length;
    for (var i = 0; i < continues; i++) {
      await key0(LogicalKeyboardKey.arrowDown);
    }
    await key0(LogicalKeyboardKey.enter);
    if (seasons[2]!.saves.isNotEmpty) {
      expect(state.popup, isNotNull);
      await shot('menu_episode202_new_game_popup');
      await key0(LogicalKeyboardKey.enter);
      expect(state.popup, isNull);
      expect(started, isEmpty);
      await key0(LogicalKeyboardKey.enter);
      await key0(LogicalKeyboardKey.arrowDown);
      await key0(LogicalKeyboardKey.enter);
    }
    final start =
        jsonDecode(started.single.substring('ep202_male '.length)) as Map;
    expect(started.single, startsWith('ep202_male '));
    expect(start['kind'], 'episode');
    expect(start['slot'], matches(RegExp(r'^saveslot\d+\.bundle$')));
    expect(start['choices'], 'save');
    await key0(LogicalKeyboardKey.escape);
    await key0(LogicalKeyboardKey.escape);
    for (final p in [
      'episode:ep201_male',
      'saves',
      'settings:diagram',
      'choices',
    ]) {
      state.open(p);
      await tester.pump();
      await shot('menu_${p.replaceAll(':', '_')}');
    }
    // The settings: each tab, its rows moved over by the keys, a value
    // changed by a key and the tabs switched by E.
    final under = state.pages.last;
    state.open('settings');
    await tester.pump();
    for (final id in settingsTabIds) {
      expect(state.settingsTab, settingsTabIds.indexOf(id));
      await shot('menu_settings_$id');
      await key0(LogicalKeyboardKey.arrowDown);
      await shot('menu_settings_${id}_down');
      await key0(LogicalKeyboardKey.keyE);
    }
    expect(state.settingsTab, 0);
    state.setSettingsTab(settingsTabIds.indexOf('display'));
    await tester.pump(const Duration(milliseconds: 300));
    final size = (state.pref('Subtitle Size') as num?)?.toDouble() ?? 0;
    final subtitles = state.pref('Enable Subtitles') != false;
    if (!subtitles) {
      await key0(LogicalKeyboardKey.enter);
    }
    await key0(LogicalKeyboardKey.arrowDown);
    await key0(LogicalKeyboardKey.arrowRight);
    expect(state.pref('Subtitle Size'), size >= 0.75 ? size : size + 0.5);
    await key0(LogicalKeyboardKey.arrowUp);
    await key0(LogicalKeyboardKey.enter);
    expect(state.pref('Enable Subtitles'), false);
    // Back with changes asks, and Apply keeps them and goes back.
    await key0(LogicalKeyboardKey.escape);
    expect(state.pages.last, 'settings');
    expect(state.settingsChanges.count, 2);
    await key0(LogicalKeyboardKey.enter);
    expect(state.settingsChanges.count, 0);
    expect(state.pref('Enable Subtitles'), false);
    expect(state.pages.last, under);
    // More Options of S2's first episode picks Season One's playthrough to
    // import in a choice row whose value shows beside its label.
    state.open('episode:ep201_male');
    await tester.pump(const Duration(milliseconds: 300));
    await shot('menu_episode_ep201_import');
    final more = buildMenuPage(state, state.pages.last).settings!;
    final import = more.shown!.rows.whereType<UiSettingChoice>().singleWhere(
      (r) => r.id == 'import',
    );
    expect(import.label, 'Season One Choices');
    expect(import.values.last, 'Start Now');
    expect(import.index, inInclusiveRange(0, import.values.length - 1));
    await key0(LogicalKeyboardKey.escape);
    // Exit Game asks with Cancel first and focused. Enter on Cancel keeps
    // the menu.
    state.quit();
    await tester.pump(const Duration(milliseconds: 300));
    final cancel = state.text('label_cancel', 'Cancel');
    expect(
      [for (final b in state.popup!.buttons) b.label],
      [cancel, state.text('label_ok', 'OK')],
    );
    await shot('menu_quit_popup');
    final cancelText = find.byWidgetPredicate(
      (w) => w is UiText && w.text == cancel,
    );
    // The button and the popup's hint of Escape.
    expect(cancelText, findsNWidgets(2));
    expect(
      find.descendant(of: find.byType(UiHintLine), matching: cancelText),
      findsOneWidget,
    );
    expect(Focus.of(tester.element(cancelText.first)).hasFocus, isTrue);
    await key0(LogicalKeyboardKey.enter);
    expect(state.popup, isNull);
    expect(exits, 0);
    expect(tester.takeException(), isNull);
  }, skip: !ready);

  testWidgets('the first start opens the brightness calibration, whose keys '
      'set the brightness and whose Enter goes on to the main page', (
    tester,
  ) async {
    final kit = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...UiSkin.textures, ...menuArt],
        ),
      ),
    ))!;
    tester.view.physicalSize = const Size(1280, 720);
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
            kit: kit,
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
    await tester.pump(const Duration(milliseconds: 300));
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    expect(state.pages.last, 'settings:brightness');
    await _shoot(tester, key, 'menu_brightness');
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(prefs[brightnessKey], '115');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(state.pages.last, 'main');
    expect(prefs[brightnessKey], '115');
    // The menu's presses wait a second after the seasons' texts.
    await tester.pump(const Duration(seconds: 2));
  }, skip: !ready);
}

/// A season's store as the player opens it, read only here.
String? _store(int season) {
  final d = mcsmPath(season == 1 ? 'saves/default' : 'saves/s2');
  return Directory(d).existsSync() ? d : null;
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

@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show slashed;
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/episode_pages.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/jesse_choice.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The Jesse of a new playthrough in an episode's More Options: a choice
/// row of the season's looks whose panel shows the focused Jesse's
/// portrait, carried into the new game's start as its `jesse`.
void main() {
  final catalog = readCatalog();
  final ready =
      catalog[1]?.isNotEmpty == true && catalog[2]?.isNotEmpty == true;

  test('each season offers its character select\'s looks', () {
    expect(jesseChoices(1), [1, 2, 3, 4, 5, 6]);
    expect(jesseChoices(2).length, 12);
    expect(jesseLabel(1, 4), 'Male 1');
    expect(jesseLabel(2, 6), 'Female 6');
    expect(jesseLabel(2, 9), 'Male 3');
    expect(defaultJesse(1), 4);
    expect(defaultJesse(2), 7);
    expect(jessePortrait(2, 9), 'ui_saveFileConfig_appearance09');
    expect(jessePortrait(1, 5), 'ui_characterSelect_appearance5');
    // S1's male Jesse 2 goes on as S2's male Jesse 2, female 3 as female 3.
    expect(carriedJesse(5, from: 1, to: 2), 8);
    expect(carriedJesse(3, from: 1, to: 2), 3);
    expect((jesseVoice(1, 3), jesseVoice(2, 7)), ('female', 'male'));
  });

  Future<(GameMenuState, List<Map>)> pumpMenu(
    WidgetTester tester,
    Map<int, MenuSeasonData> seasons,
  ) async {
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
    final started = <Map>[];
    await tester.pumpWidget(
      MaterialApp(
        home: UiTheme(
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
            onStart: (s) => started.add({
              'entry': s.entry.name,
              'path': s.entry.path,
              ...jsonDecode(jsonEncode(s.start)) as Map,
            }),
            onExit: () {},
          ),
        ),
      ),
    );
    return (tester.state<GameMenuState>(find.byType(GameMenu)), started);
  }

  Future<Map<int, MenuSeasonData>> read(WidgetTester tester) async =>
      (await tester.runAsync(
        () async => {
          for (final s in [1, 2])
            s: await readMenuSeason(
              catalog[s]!.first.path,
              null,
              menuTextNodes(s),
            ),
        },
      ))!;

  bool showsImage(String texture) => find
      .byWidgetPredicate((w) => w is UiImage && w.texture == texture)
      .evaluate()
      .isNotEmpty;

  testWidgets('the Jesse row picks a new playthrough\'s Jesse with its '
      'portrait in the panel, and New Game carries it', (tester) async {
    final (state, started) = await pumpMenu(tester, await read(tester));
    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 300));
    }

    for (final (name, season) in [('ep201_male', 2), ('ep101_male', 1)]) {
      state.open('episode:$name');
      await tester.pump(const Duration(milliseconds: 400));
      final more = buildMenuPage(state, state.pages.last).settings!;
      final rows = more.shown!.rows;
      // The row follows New Game in the new playthrough.
      expect(rows.indexWhere((r) => r.id == 'jesse'), 1, reason: name);
      final jesse = rows.whereType<UiSettingChoice>().singleWhere(
        (r) => r.id == 'jesse',
      );
      expect(jesse.values.length, 2 * jesseLooks(season));
      expect(jesse.values[jesse.index], 'Male 1');
      expect(jesse.dropdown, isTrue);
      // The page draws over the episode's own art.
      final e = catalog[season]!.firstWhere((x) => x.name == name);
      expect(
        showsImage(episodeBackdrop(e, defaultJesse(season))),
        isTrue,
        reason: name,
      );
      // The New Game row's panel shows the Jesse it starts with.
      expect(showsImage(jessePortrait(season, defaultJesse(season))), isTrue);
      // Down to the row, Enter opens the list, Up focuses the last female
      // look, whose portrait the panel shows. Without a female overlay of
      // the episode it takes no pick and the panel says why.
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
      expect(find.byType(UiDropdownList), findsOneWidget, reason: name);
      await press(LogicalKeyboardKey.arrowUp);
      final female = jesseLooks(season);
      expect(showsImage(jessePortrait(season, female)), isTrue, reason: name);
      final entry = catalog[season]!.firstWhere((e) => e.name == name);
      expect(jesse.valueEnabled(female - 1), entry.holds('female'));
      if (!entry.holds('female')) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is UiText &&
                w.text == 'Female Jesse is not converted for this episode.',
          ),
          findsOneWidget,
        );
        await press(LogicalKeyboardKey.enter);
        expect(find.byType(UiDropdownList), findsOneWidget);
        expect(state.jesseOf(season), defaultJesse(season));
      }
      // Down past Male 1 focuses the next look, whose portrait the panel
      // shows before the pick.
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      final next = defaultJesse(season) + 1;
      expect(showsImage(jessePortrait(season, next)), isTrue, reason: name);
      await press(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.jesseOf(season), next);
      // Up to New Game, which starts the new playthrough with that Jesse.
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.enter);
      expect(started.last['entry'], name);
      expect(started.last['kind'], 'episode');
      expect(started.last['jesse'], next);
      await press(LogicalKeyboardKey.escape);
    }
    expect(tester.takeException(), isNull);
  }, skip: !ready);

  testWidgets('a first playthrough\'s Start asks for its Jesse in More '
      'Options', (tester) async {
    final (state, started) = await pumpMenu(tester, await read(tester));
    state.open('episodes');
    await tester.pump(const Duration(milliseconds: 400));
    final carousel = tester.state<UiCarouselState>(find.byType(UiCarousel));
    final card = carousel.widget.page.cards.firstWhere(
      (c) => c.id == 'ep201_male',
    );
    card.action!.onPressed!();
    await tester.pump(const Duration(milliseconds: 400));
    expect(started, isEmpty);
    expect(state.pages.last, 'episode:ep201_male');
    expect(buildMenuPage(state, state.pages.last).settings!.focus, 'jesse');
    expect(tester.takeException(), isNull);
    // The episode select's timers end.
    await tester.pump(const Duration(seconds: 2));
  }, skip: !ready);

  test('the catalog keeps an episode\'s other Jesse as its overlay', () {
    final root = Directory.systemTemp.createTempSync('mcsm_catalog');
    addTearDown(() => root.deleteSync(recursive: true));
    void overlay(String name, String scene, String jesse) {
      Directory('${root.path}/$name').createSync();
      File('${root.path}/$name/manifest.json').writeAsStringSync(
        jsonEncode({
          'season': 's1',
          'scene': scene,
          'profile': {'episodeSet': 'Minecraft101', 'jesse': jesse},
        }),
      );
    }

    overlay('ep101_male', 'adv_forest.scene', 'male');
    overlay('ep101_female', 'adv_forest.scene', 'female');
    overlay('adv_forestTreehouse', 'adv_forestTreehouse.scene', 'male');
    final list = readCatalog(root.path)[1]!;
    expect(
      [for (final e in list) e.name],
      ['ep101_male', 'adv_forestTreehouse'],
    );
    final ep101 = list.first;
    expect(ep101.holds('female'), isTrue);
    expect(list.last.holds('female'), isFalse);
    final female = ep101.withJesse('female');
    expect(female.name, 'ep101_male');
    expect(female.path, '${slashed(root.path)}/ep101_female');
    expect(female.withJesse('male').path, ep101.path);
    expect(ep101.plays('${slashed(root.path)}/ep101_female'), isTrue);
  });

  testWidgets('a playthrough of the store keeps its own Jesse', (tester) async {
    final read0 = await read(tester);
    const slot = 'saveslot1.bundle';
    final s2 = read0[2]!;
    final seasons = {
      ...read0,
      2: MenuSeasonData(
        texts: s2.texts,
        saves: const [
          MenuSave(
            bundle: 'saveslot1_save1.bundle',
            episode: 1,
            date: '2026-12-01',
            project: 'Minecraft201',
            serial: 1,
            slot: slot,
          ),
        ],
        prefs: s2.prefs,
        jesse: const {slot: 3},
      ),
    };
    final (state, started) = await pumpMenu(tester, seasons);
    state.open('episode:ep201_male');
    await tester.pump(const Duration(milliseconds: 400));
    final rows = buildMenuPage(state, state.pages.last).settings!.shown!.rows;
    expect([for (final r in rows) r.id].take(4), [
      'continue:$slot',
      'new:$slot',
      'new',
      'jesse',
    ]);
    // Continue's panel shows the playthrough's Jesse, Female 3. Without
    // Ep201's female overlay the playthrough's rows take no start, and the
    // focus starts on the new playthrough's row with the default Jesse.
    final ep201 = catalog[2]!.firstWhere((e) => e.name == 'ep201_male');
    expect(
      showsImage(jessePortrait(2, ep201.holds('female') ? 3 : defaultJesse(2))),
      isTrue,
    );
    for (final r in rows.take(2)) {
      expect(
        (r as UiSettingButton).disabled,
        ep201.holds('female') ? isNull : isNotNull,
        reason: r.id,
      );
    }
    (rows[1] as UiSettingButton).onPressed();
    await tester.pump(const Duration(milliseconds: 300));
    // New Game in a playthrough with saves asks first; OK is the second
    // button.
    state.popup!.buttons.last.onPressed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(started.single['slot'], slot);
    expect(started.single.containsKey('jesse'), isFalse);
    expect(tester.takeException(), isNull);
  }, skip: !ready);

  testWidgets('a slot with a Jesse and no saves keeps its Jesse, and New '
      'Game takes the next slot with the picked Jesse', (tester) async {
    // The owner's S1 store after deleting the only save of Playthrough 1:
    // the slot keeps Player Choice 4 (Male 1) and has no saves
    // (data/evidence/jesse3). Female 3 picked in More Options went to that
    // slot without its `jesse`, which played the male layer.
    final read0 = await read(tester);
    const slot = 'saveslot1.bundle';
    final s1 = read0[1]!;
    final seasons = {
      ...read0,
      1: MenuSeasonData(
        texts: s1.texts,
        saves: const [],
        prefs: s1.prefs,
        jesse: const {slot: 4},
      ),
    };
    final (state, started) = await pumpMenu(tester, seasons);
    state.setJesse(1, 3);
    state.open('episode:ep101_male');
    await tester.pump(const Duration(milliseconds: 400));
    final rows = buildMenuPage(state, state.pages.last).settings!.shown!.rows;
    expect([for (final r in rows) r.id].take(3), ['new:$slot', 'new', 'jesse']);
    (rows[1] as UiSettingButton).onPressed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(started.single['slot'], 'saveslot2.bundle');
    expect(started.single['jesse'], 3);
    final ep101 = catalog[1]!.firstWhere((e) => e.name == 'ep101_male');
    if (ep101.holds('female')) {
      expect(started.single['path'], ep101.withJesse('female').path);
    }
    expect(tester.takeException(), isNull);
  }, skip: !ready);
}

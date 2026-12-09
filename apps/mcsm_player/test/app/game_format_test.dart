import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/episode_pages.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The main menu over synthetic game folders whose overlays record each
/// format state: current, older, a migration left unfinished and newer.
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('mcsm_format'));
  tearDown(() => root.deleteSync(recursive: true));

  void meta(String name, String keys) {
    Directory('${root.path}/$name').createSync(recursive: true);
    File(
      '${root.path}/$name/metadata.yml',
    ).writeAsStringSync('# $name.\n$keys');
  }

  void episode(String name, int number, String keys) {
    meta(name, 'dependencies: [s2]\n$keys');
    File('${root.path}/$name/manifest.json').writeAsStringSync(
      jsonEncode({
        'season': 's2',
        'scene': 'adv_scene$number.scene',
        'profile': {'episodeSet': 'Minecraft20$number', 'jesse': 'male'},
      }),
    );
  }

  /// The records of an overlay made over the season's files of the
  /// content id `c0`.
  const made = 'base: {s2: "c0"}\n';

  /// Ep201 current, Ep202 older, Ep203 with a migration left unfinished,
  /// Ep204 newer and not readable, Ep205 newer and still readable.
  void folder() {
    meta('s2', 'format: $gameFormat\ncontents: "c0"\n');
    episode('ep201_male', 1, 'format: $gameFormat\n$made');
    episode('ep202_male', 2, 'format: ${readsFrom - 1}\n');
    episode(
      'ep203_male',
      3,
      'format: $gameFormat\nmigrating: ${gameFormat + 1}\n',
    );
    episode('ep204_male', 4, 'format: ${gameFormat + 2}\n');
    episode(
      'ep205_male',
      5,
      'format: ${gameFormat + 2}\ncompatible: $gameFormat\n$made',
    );
  }

  Map<String, OverlayProblem?> problems(Map<int, List<CatalogEntry>> c) => {
    for (final e in c[2]!) e.name: e.problem,
  };

  for (final packed in [false, true]) {
    test('the catalog reads each overlay\'s format state, '
        '${packed ? 'packed' : 'as files'}', () {
      folder();
      if (packed) {
        for (final d in root.listSync().whereType<Directory>()) {
          packOverlay(d.path);
        }
        expect(
          File('${root.path}/ep201_male/manifest.json').existsSync(),
          isFalse,
        );
      }
      expect(problems(readCatalog(root.path)), {
        'ep201_male': null,
        'ep202_male': (fit: OverlayFit.older, overlay: 'ep202_male'),
        'ep203_male': (fit: OverlayFit.migrating, overlay: 'ep203_male'),
        'ep204_male': (fit: OverlayFit.newer, overlay: 'ep204_male'),
        'ep205_male': null,
      });
    });
  }

  test('a packed folder reads the same through a path of the Windows form', () {
    folder();
    for (final d in root.listSync().whereType<Directory>()) {
      packOverlay(d.path);
    }
    final real = root.resolveSymbolicLinksSync();
    final windows = readCatalog(real.replaceAll('/', r'\'));
    expect(problems(windows), problems(readCatalog(real)));
    expect(windows[2]!.first.path, '${slashed(real)}/ep201_male');
  });

  test('S2\'s display art is the Jesse\'s own where the season has one', () {
    // [SRC UI_CarouselElementEpisode.lua GetDisplayImage]
    expect(displayArt(1, 7), 'ui_carouselDisplay_imageEpisode1_jesse7');
    expect(displayArt(4, 2), 'ui_carouselDisplay_imageEpisode4_jesse2');
    expect(displayArt(2, 7), 'ui_carouselDisplay_imageEpisode2');
  });

  test('an episode takes its season\'s state', () {
    folder();
    meta('s2', 'format: $gameFormat\nmigrating: ${gameFormat + 1}\n');
    final p = problems(readCatalog(root.path));
    expect(p['ep201_male'], (fit: OverlayFit.migrating, overlay: 's2'));
    // The episode's own state comes first.
    expect(p['ep202_male'], (fit: OverlayFit.older, overlay: 'ep202_male'));
  });

  test('an episode made over other files of its season is foreign', () {
    folder();
    episode('ep201_male', 1, 'format: $gameFormat\nbase: {s2: "c1"}\n');
    episode('ep205_male', 5, 'format: $gameFormat\n');
    final p = problems(readCatalog(root.path));
    expect(p['ep201_male'], (fit: OverlayFit.foreign, overlay: 'ep201_male'));
    expect(p['ep205_male'], (fit: OverlayFit.foreign, overlay: 'ep205_male'));
    expect(
      problemNote(p['ep201_male']!, 'ep201_male', 'Episode 1'),
      'Episode 1 was converted on another computer.\n'
      'Open Settings, Game and choose Update Game Folder.',
    );
    // An episode below the format of the records is not foreign.
    episode('ep201_male', 1, 'format: ${baseRecordFormat - 1}\n');
    expect(
      problems(readCatalog(root.path))['ep201_male']?.fit,
      OverlayFit.older,
    );
  });

  test('a season that the setup balances is busy for its episodes', () {
    folder();
    busyOverlays.add('s2');
    addTearDown(busyOverlays.clear);
    final p = problems(readCatalog(root.path));
    expect(p['ep201_male'], (fit: OverlayFit.busy, overlay: 's2'));
    expect(
      problemNote(p['ep201_male']!, 'ep201_male', 'Episode 1'),
      'Lectern is balancing the files of ${overlayWords('s2')}.\n'
      'You can play it again when that is done. The setup shows how far it '
      'is.',
    );
    busyOverlays.clear();
    expect(problems(readCatalog(root.path))['ep201_male'], isNull);
  });

  test('an episode that an import takes in is busy until it is in', () {
    folder();
    busyOverlays.add('ep201_male');
    addTearDown(busyOverlays.clear);
    final p = problems(readCatalog(root.path));
    expect(p['ep201_male'], (fit: OverlayFit.busy, overlay: 'ep201_male'));
    expect(
      problemNote(p['ep201_male']!, 'ep201_male', 'Episode 1'),
      'Lectern is importing Episode 1.\n'
      'You can play it when that is done. Settings, Game shows how far it '
      'is.',
    );
  });

  test('an overlay without metadata.yml is a slice of its own', () {
    episode('ep201_male', 1, '');
    File('${root.path}/ep201_male/metadata.yml').deleteSync();
    expect(problems(readCatalog(root.path)), {'ep201_male': null});
  });

  test('the other Jesse\'s overlay carries its own state', () {
    folder();
    episode('ep201_female', 1, 'format: $gameFormat\nmigrating: 9\n');
    final json = jsonDecode(
      File('${root.path}/ep201_female/manifest.json').readAsStringSync(),
    );
    (json['profile'] as Map)['jesse'] = 'female';
    File(
      '${root.path}/ep201_female/manifest.json',
    ).writeAsStringSync(jsonEncode(json));
    final ep201 = readCatalog(root.path)[2]!.first;
    expect(ep201.problem, isNull);
    expect(ep201.withJesse('female').problem?.fit, OverlayFit.migrating);
  });

  testWidgets('an episode the player does not play shows why in place of '
      'its action, and its starts are locked', (tester) async {
    await tester.runAsync(() async => folder());
    final catalog = readCatalog(root.path);
    final kit = (await tester.runAsync(
      () async => UiKit(await UiAssets.load('${root.path}/none', textures: [])),
    ))!;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <String>[];
    const empty = MenuSeasonData(texts: {}, saves: [], prefs: {});
    await tester.pumpWidget(
      MaterialApp(
        home: UiTheme(
          kit: kit,
          child: GameMenu(
            catalog: catalog,
            stores: const {},
            seasons: const {2: empty},
            options: PlayerOptions(
              inputDevice: InputDevice.auto,
              pads: const [],
              renderPrefs: const {brightnessKey: '100'},
              onInputDevice: (_) {},
              onRenderPref: (_, _) {},
              bindings: InputBindings.defaults(),
              onBindings: (_) {},
            ),
            onStart: (s) => started.add(s.entry.name),
            onExit: () {},
          ),
        ),
      ),
    );
    final state = tester.state<GameMenuState>(find.byType(GameMenu));
    state.open('episodes');
    await tester.pump(const Duration(milliseconds: 400));
    final cards = {
      for (final c in buildMenuPage(state, 'episodes').carousel!.cards) c.id: c,
    };
    expect(cards['ep201_male']!.action, isNotNull);
    expect(cards['ep201_male']!.note, isEmpty);
    // A card without an action shows its picture in grey.
    expect(cards['ep201_male']!.unavailable, isFalse);
    expect(cards['ep203_male']!.unavailable, isTrue);
    // The hints leave out Select while such a card is selected. The main
    // page's hints fade out first.
    await tester.pump(const Duration(seconds: 1));
    List<String> hints() => [
      for (final h in tester.widget<UiHintLine>(find.byType(UiHintLine)).hints)
        h.label,
    ];
    expect(hints(), contains('Select'));
    state.selectCard('episodes', 'ep203_male');
    await tester.pump();
    expect(hints(), isNot(contains('Select')));
    expect(hints(), containsAll(['Episodes', 'More Options', 'Back']));
    state.selectCard('episodes', 'ep201_male');
    await tester.pump();
    expect(hints(), contains('Select'));
    expect(cards['ep205_male']!.action, isNotNull);
    for (final (name, first, fix) in [
      ('ep202_male', 'was converted by an older version', 'Update Game Folder'),
      ('ep203_male', 'did not finish', 'Update Game Folder'),
      ('ep204_male', 'was converted by a newer version', 'Update Lectern'),
    ]) {
      expect(cards[name]!.action, isNull, reason: name);
      expect(cards[name]!.note, contains(first), reason: name);
      expect(cards[name]!.note, contains(fix), reason: name);
    }
    // More Options of Ep203 shows the reason in its panel and locks its
    // starts. A start the menu is asked for anyway does not reach the game.
    final ep203 = catalog[2]!.firstWhere((e) => e.name == 'ep203_male');
    final page = episodePage(state, 'ep203_male', const []).page;
    final starts = page.items.whereType<UiMenuButton>().where(
      (b) => b.id.startsWith('new') || b.id.startsWith('continue'),
    );
    expect(starts, isNotEmpty);
    expect(starts.every((b) => b.locked), isTrue);
    expect(starts.first.info!.body, contains('did not finish'));
    state.start(
      ep203,
      newGameStart(state, ep203, 'saveslot1.bundle'),
    );
    state.start(
      catalog[2]!.first,
      newGameStart(state, catalog[2]!.first, 'saveslot1.bundle'),
    );
    expect(started, ['ep201_male']);
    await tester.pump(const Duration(seconds: 2));
  });
}

@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart' show menuTextNodes;
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/mods/mod_notice.dart';
import 'package:mcsm_player/src/app/mods/mods_mark.dart';
import 'package:mcsm_player/src/app/mods/play_mods.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/platform/input_names.dart';
import 'package:mcsm_player/src/app/platform/mod_actions.dart';
import 'package:mcsm_player/src/app/realtime/play_settings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart'
    show notificationTextures;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mods_fixture.dart';

/// The Mods page of the main menu and in play over the game folder's
/// assets. `MCSM_MODS_SHOTS=<folder>` keeps a picture of each state.
void main() {
  final catalog = readCatalog();
  final skip = catalog[2]?.isEmpty ?? true;
  final options = PlayerOptions(
    inputDevice: InputDevice.auto,
    pads: const [],
    renderPrefs: const {brightnessKey: '100'},
    onInputDevice: (_) {},
    onRenderPref: (_, _) {},
    bindings: InputBindings.defaults(),
    onBindings: (_) {},
  );
  late ModsFixture f;
  late UiKit kit;
  setUp(() => f = ModsFixture());
  tearDown(() => f.close());

  Future<void> loadKit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    kit = (await tester.runAsync(
      () async => (await loadMenuKit(sound: false)).kit,
    ))!;
  }

  Future<GameMenuState> openMenu(WidgetTester tester) async {
    await loadKit(tester);
    final seasons = (await tester.runAsync(
      () async => {
        for (final MapEntry(key: s, value: l) in catalog.entries)
          if (l.isNotEmpty)
            s: await readMenuSeason(l.first.path, null, menuTextNodes(s)),
      },
    ))!;
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: UiActiveInputScope(
            child: UiTheme(
              kit: kit,
              child: GameMenu(
                catalog: catalog,
                stores: const {},
                seasons: seasons,
                options: options,
                onStart: (_) {},
                onExit: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    return tester.state<GameMenuState>(find.byType(GameMenu));
  }

  Future<void> openMods(WidgetTester tester, GameMenuState m) async {
    m
      ..setSettingsTab(settingsTabIds.indexOf('mods'))
      ..open('settings');
    await _settle(tester);
  }

  Future<void> down(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await _settle(tester);
  }

  /// Runs an install that [start] begins to its question or refusal.
  Future<void> install(
    WidgetTester tester,
    GameMenuState m,
    VoidCallback start,
  ) async {
    await tester.runAsync(() async {
      start();
      for (var i = 0; i < 400 && m.popup == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await _settle(tester);
  }

  /// The example mod with the times of three episodes.
  void playTime() {
    final from = Directory('${mcsmRepo()}/mods/examples/play_time');
    for (final e in from.listSync(recursive: true).whereType<File>()) {
      final rel = slashed(e.path).substring(slashed(from.path).length + 1);
      File('${f.root}/play_time/$rel')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.readAsStringSync());
    }
    File('${f.root}/.data/play_time.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '{"times": {"ep101": 7980, "ep102": 5400, "ep201": 9120}}',
      );
    PlayerMods.forget();
    PlayerMods.setOn('play_time', true);
  }

  testWidgets("a mod's row and page in the main menu", (tester) async {
    playTime();
    final lines = <String>[];
    final scripts = PlayerScripts.shared = PlayerScripts(log: lines.add);
    addTearDown(() {
      PlayerScripts.shared = null;
      SessionModErrors.dropPlayer();
      ModActions.drop();
    });
    await tester.runAsync(() async {
      scripts.menuShown();
      for (var i = 0; i < 200 && scripts.screens.menuScreens.all.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final m = await openMenu(tester);
    await _settle(tester);
    // The game folder of the test has no saves and no Continue.
    await down(tester, 3);
    await _shoot(tester, 'menu-entry');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.pages, ['main', 'modscreen:play_time.times']);
    expect(
      scripts.screens.ui.get('play_time.times', 'rows#3', 'time'),
      '2 h 32 min',
    );
    await _shoot(tester, 'menu-page');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(m.pages, ['main']);
    expect(scripts.screens.open, isEmpty);
    await _shoot(tester, 'menu-back');
    // The rows of more than one mod have a page of their own.
    final e = scripts.screens.entries.single;
    scripts.screens
      ..addEntry(e.run, 'Your Best Times', 'play_time.subtitle')
      ..settle();
    await _settle(tester);
    await _shoot(tester, 'menu-two');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.pages, ['main', 'modpages']);
    await _shoot(tester, 'menu-list');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.pages.last, 'modscreen:play_time.times');
    m.back();
    await _settle(tester);
    expect(m.pages, ['main', 'modpages']);
    m.back();
    await _settle(tester);
    expect(m.pages, ['main']);
    // A script opens and closes its page itself.
    scripts.screens
      ..show('play_time.times')
      ..settle();
    await _settle(tester);
    expect(m.pages, hasLength(2));
    scripts.screens
      ..close('play_time.times')
      ..settle();
    await _settle(tester);
    expect(m.pages, ['main']);
    expect([
      for (final l in lines)
        if (l.contains('Error')) l,
    ], isEmpty);
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets("a mod's actions in the Controls tab", (tester) async {
    addTearDown(ModActions.drop);
    for (final (id, label, key, button) in [
      ('fast', 'Double Speed', 'h', 'pad view'),
      ('ahead', 'Skip to the Next Choice', 'j', null),
      ('taken', 'Uses the Key of Run', 'shift', null),
    ]) {
      ModActions.add(
        ModAction(
          mod: 'play_clock',
          modLabel: 'Play Clock',
          id: id,
          label: label,
          key: inputNamed(key),
          button: button == null ? null : inputNamed(button),
        ),
      );
    }
    final m = await openMenu(tester);
    m
      ..setSettingsTab(settingsTabIds.indexOf('controls'))
      ..open('settings');
    await _settle(tester);
    final rows = [
      for (final r in settingsTabs(m).first.rows)
        if (r.enabled) r.id,
    ];
    final first = rows.indexOf('mod:play_clock/fast');
    expect(rows.skip(first).take(2), [
      'mod:play_clock/fast',
      'mod:play_clock/ahead',
    ]);
    await down(tester, first);
    await _shoot(tester, 'controls-key');
    await down(tester, 4);
    await _shoot(tester, 'controls-pad');
  }, skip: skip);

  testWidgets('the list, a mod and its options by the keys', (tester) async {
    final m = await openMenu(tester);
    await openMods(tester, m);
    await _shoot(tester, '1-empty');
    m.back();
    f.three();
    await openMods(tester, m);
    await _shoot(tester, '2a-add');
    await down(tester, 2);
    await _shoot(tester, '2b-on');
    await down(tester, 1);
    await _shoot(tester, '2c-off');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect([for (final x in PlayerMods.all()) x.on], [true, true, true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(m.settingsChanges.count, 0);
    await down(tester, 1);
    await _shoot(tester, '2d-stopped');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.pages.last, 'settings:mod:play_clock');
    await _shoot(tester, '3a-mod');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await down(tester, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    expect(PlayerMods.all().first.options, {
      'greet': false,
      'corner': 'Right',
      'size': 2.5,
    });
    await _shoot(tester, '3b-slider');
    // Past Reset to Defaults and Move Up, which is off for the first mod.
    await down(tester, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(PlayerMods.all().first.id, 'longer_choices');
    await _shoot(tester, '3c-moved');
    m.back();
    await _settle(tester);
    // The focus is on the row of the mod that was open.
    expect(m.pages.last, 'settings');
    await _shoot(tester, '3d-back');
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('adding, replacing, refusing and removing', (tester) async {
    final m = await openMenu(tester);
    await openMods(tester, m);
    final from = f.mod(
      'play_clock',
      title: 'Play Clock',
      version: '1.2',
      options: ModsFixture.options,
      dir: f.tmp.path,
    );
    m.mods
      ..pickFolder = (() async => from)
      ..pickZip = (() async => from);
    await install(tester, m, m.mods.addFolder);
    expect(m.popup?.header, 'Play Clock');
    await _shoot(tester, '4a-confirm');
    // Cancel has the focus and leaves nothing behind.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect((m.popup, PlayerMods.all().length), (null, 0));
    expect(Directory(f.root).listSync(), isEmpty);

    // The keys reach the row's second action and Add Mod.
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    });
    await install(tester, m, () {});
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(PlayerMods.all().single.on, isTrue);

    f.mod(
      'play_clock',
      title: 'Play Clock',
      version: '1.3',
      player: 'camera, input, menus',
      dir: f.tmp.path,
    );
    await install(tester, m, m.mods.addZip);
    expect(
      m.popup?.message,
      contains("It uses Lectern's camera, input and menus."),
    );
    expect(m.popup?.message, contains('You have 1.2. This is 1.3.'));
    await _shoot(tester, '4b-replace');
    m.popup!.buttons.last.onPressed();
    await _settle(tester);
    expect(PlayerMods.all().single.version, '1.3');

    File('$from/init.lua').writeAsStringSync('local = 1');
    await install(tester, m, m.mods.addZip);
    expect(m.popup?.header, 'Mod Not Added');
    await _shoot(tester, '4c-refused');
    m.back();
    await _settle(tester);

    m.openMod(PlayerMods.all().single);
    final data = File(PlayerMods.all().single.data)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');
    m.mods.remove(PlayerMods.all().single);
    await _settle(tester);
    await _shoot(tester, '4d-remove');
    m.popup!.buttons.last.onPressed();
    await _settle(tester);
    expect(PlayerMods.all(), isEmpty);
    expect(m.pages.last, 'settings');
    expect(m.popup?.header, 'Delete Its Data?');
    await _shoot(tester, '4e-data');
    m.popup!.buttons.last.onPressed();
    await _settle(tester);
    expect(m.popup, isNull);
    expect(data.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('the question after an unclean end', (tester) async {
    f.three();
    File('${f.root}/${ModsMark.file}').writeAsStringSync('');
    ModsMark.start();
    final m = await openMenu(tester);
    await _settle(tester);
    expect(m.popup?.message, contains('closed unexpectedly'));
    await _shoot(tester, '5-unclean-end');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.popup, isNull);
    expect(PlayerMods.all().where((x) => x.on), isEmpty);
    expect(File('${f.root}/${ModsMark.file}').existsSync(), isFalse);
  }, skip: skip);

  testWidgets('the page in play', (tester) async {
    f.three();
    await loadKit(tester);
    late StateSetter set;
    final sent = <UiEvent>[];
    final h = PlaySettings(post: sent.add, changed: () => set(() {}))
      ..base = options
      ..episodes = catalog;
    addTearDown(h.dispose);
    var tab = settingsTabIds.indexOf('mods');
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: UiActiveInputScope(
            child: UiTheme(
              kit: kit,
              child: UiView(
                child: StatefulBuilder(
                  builder: (_, s) {
                    set = s;
                    return UiSettingsScreen(
                      h.page(tab, (t) => set(() => tab = t)),
                      key: ValueKey(h.modShown ?? ''),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    await _shoot(tester, '6a-in-play');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(PlayerMods.all().first.on, isTrue);
    expect(h.modShown, 'play_clock');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(sent.single.toJson(), [
      'player_mods',
      'play_clock',
      'option:greet',
      false,
    ]);
    await _shoot(tester, '6b-in-play-mod');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(h.modShown, isNull);
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('a mod that stopped shows one notice', (tester) async {
    f.three();
    await loadKit(tester);
    final play = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          seasonDir(2),
          textures: [...UiSkin.textures, ...notificationTextures],
          fallbacks: [seasonDir(1)],
        ),
      ),
    ))!;
    final errors = SessionModErrors('${gameDir()}/${catalog[2]!.first.name}');
    final model = UiModel()..open(modsScreen);
    final shown = UiReplica()..apply(model.takeDelta()!);
    Widget notice(Key key) => RepaintBoundary(
      key: _shot,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF4A6A8A)),
            ModNotice(
              key: key,
              slice: '${gameDir()}/${catalog[2]!.first.name}',
              errors: errors,
              uis: [('ui', shown)],
              kit: ValueNotifier(play),
              screenOf: (s) => Offset.zero & s,
            ),
          ],
        ),
      ),
    );
    Finder text() => find.byWidgetPredicate(
      (w) => w is UiText && w.text.startsWith('The mod Red Sky stopped.'),
    );
    await tester.pumpWidget(notice(const ValueKey(1)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(PlayerMods.errors(), isEmpty);
    expect(text(), findsNothing);
    model
      ..set(modsScreen, 'red_sky', 'errors', 1.0)
      ..set(modsScreen, 'red_sky', 'text', 'red_sky/init.lua:1: x')
      ..set(modsScreen, 'red_sky', 'stopped', true);
    shown.apply(model.takeDelta()!);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(text(), findsOneWidget);
    expect(PlayerMods.errors()['red_sky']?.stopped, isTrue);
    await _shoot(tester, '7-notice');
    model.set(modsScreen, 'red_sky', 'errors', 5.0);
    shown.apply(model.takeDelta()!);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(text(), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(PlayerMods.errors()['red_sky']?.count, 5);
    // A screen that does not draw is an error of its mod too.
    errors
      ..screen('red_sky', 'screens/main.rfwtxt: x')
      ..screen('play_clock', 'screens/main.rfwtxt: y');
    expect(PlayerMods.errors()['red_sky'], (
      count: 6,
      text: 'red_sky/init.lua:1: x',
      stopped: true,
      version: PlayerMods.errors()['red_sky']!.version,
    ));
    expect(PlayerMods.errors()['play_clock']?.text, endsWith(': y'));
  }, skip: skip);
}

final _shot = GlobalKey();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shoot(WidgetTester tester, String name) async {
  final out = Platform.environment['MCSM_MODS_SHOTS'];
  if (out == null || out.isEmpty) return;
  await tester.runAsync(() async {
    final b =
        _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(out).createSync(recursive: true);
    File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

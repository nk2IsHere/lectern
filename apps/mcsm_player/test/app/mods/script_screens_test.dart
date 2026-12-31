import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/scripts/script_screens.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'fake_session.dart';

const _screen = '''
import core;
import lectern;
widget root = Center(child: Text(text: data.line.text));
''';

/// The screens of the player scripts, in the main menu and in the place of
/// Lectern's own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerUiModScreens();
  late Directory tmp;
  late String root, slice;
  late List<String> lines;
  late PlayerScripts scripts;
  ScriptScreens screens() => scripts.screens;

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A mod that is on, below those before it.
  void mod(
    String id,
    String player, {
    List<String> files = const ['page', 'sub'],
    String parts = 'menus',
    String screen = _screen,
  }) {
    write(
      'mods/$id/metadata.yml',
      'title: $id\nversion: "1.0"\napi: 1\ndependencies: [s9]\n'
          'player: [$parts]\n',
    );
    for (final f in files) {
      write('mods/$id/screens/$f.rfwtxt', screen);
    }
    write('mods/$id/player.lua', 'local Player = ...\n$player');
    PlayerMods.setOn(id, true);
  }

  List<String> logged(String id) => [
    for (final l in lines)
      if (l.startsWith('mod $id: ') && !l.endsWith('player.lua starts'))
        l.substring('mod $id: '.length),
  ];

  Future<ModScreens> screensOf(List<String> ids) => ModScreens.load([
    for (final m in PlayerMods.all().reversed)
      if (ids.contains(m.id)) ModFiles(m.id, file: m.ownFile, list: m.ownList),
  ]);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('script_screens');
    root = slashed(tmp.path);
    write('game/s9/metadata.yml', 'order: 1\n');
    write('game/ep901/metadata.yml', 'dependencies: [s9]\n');
    slice = '$root/game/ep901';
    PlayerMods.shipped = false;
    PlayerMods.root = '$root/mods';
    lines = [];
    scripts = PlayerScripts(log: lines.add);
  });

  tearDown(() {
    scripts.flush();
    SessionModErrors.dropPlayer();
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  /// Waits for the screens of the main menu.
  Future<void> loaded(int n) async {
    for (var i = 0; i < 400 && screens().menuScreens.all.length < n; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(screens().menuScreens.all, hasLength(n));
  }

  test('the rows of the main menu open a screen and close it', () async {
    mod('high', '''
Player.MenuEntry("First", "page")
Player.MenuEntry("Second", "sub")
Player.MenuEntry("Changed", "page")
Player.Log((select(2, pcall(Player.MenuEntry, "x", "none"))))
Player.OnInput("page", function(item, action, value)
  Player.Log(item .. "|" .. action .. "|" .. tostring(value) .. "|" .. tostring(Player.IsOpen("page")))
  if action == "open" then Player.SetItem("page", "line", "text", "hello") end
  if action == "done" then Player.Close("page") end
end)
''');
    mod('low', 'Player.MenuEntry("Low", "page")');
    scripts.menuShown();
    await loaded(4);
    expect(
      [for (final e in screens().entries) (e.label, e.screen)],
      [('Changed', 'high.page'), ('Second', 'high.sub'), ('Low', 'low.page')],
    );
    expect(logged('high').single, contains("no file 'screens/none.rfwtxt'"));
    lines.clear();
    var told = 0;
    screens().addListener(() => told++);
    screens().pick(screens().entries.first);
    await pumpEventQueue();
    expect(told, 1);
    expect(screens().open, ['high.page']);
    expect(screens().ui.get('high.page', 'line', 'text'), 'hello');
    screens().post(const UiEvent('high.page', '', 'close'));
    expect(screens().open, isEmpty);
    screens()
      ..pick(screens().entries.first)
      ..post(const UiEvent('high.page', 'ok', 'done', 2.0));
    expect(screens().open, isEmpty);
    expect(logged('high'), [
      '|open|nil|true',
      '|close|nil|false',
      '|open|nil|true',
      'ok|done|2|true',
    ]);
    // An episode closes what is open. The data stays.
    screens().pick(screens().entries.first);
    scripts.opened(FakeSession(slice));
    expect(screens().open, isEmpty);
    expect(screens().ui.get('high.page', 'line', 'text'), 'hello');
  });

  test('a call without the part in metadata.yml names the line', () {
    mod('one', 'Player.Open("page")', parts: 'input');
    scripts.menuShown();
    expect(logged('one').single, contains("'player: [input, menus]'"));
  });

  test('a screen with a mistake shows its reason and no page', () async {
    mod('one', 'Player.MenuEntry("One", "page")', files: ['page', 'sub']);
    write('mods/one/screens/page.rfwtxt', 'widget root = Nothing();');
    scripts.menuShown();
    await loaded(1);
    expect(logged('one').single, contains('screens/page.rfwtxt: '));
    screens().pick(screens().entries.first);
    expect(screens().open, isEmpty);
    expect(SessionModErrors.playerOf('one')?.count, 1);
  });

  /// A line of the subtitles with [shown] of its characters.
  void subtitle(FakeSession s, String text, {bool shown = true}) => s.game(
    (m) => m
      ..open('subtitle')
      ..set('subtitle', 'ui_subtitle_text', 'shown', shown)
      ..set('subtitle', 'ui_subtitle_text', 'speed', 1.0)
      ..set('subtitle', 'ui_subtitle_text', 'reveal', 0.5)
      ..set('subtitle', 'ui_subtitle_text', 'textColor', 0xFFFFCC00.toDouble())
      ..set('subtitle', 'ui_subtitle_text', 'text', text),
  );

  test('the subtitles of the highest mod whose screen draws', () async {
    mod('high', 'Player.Replace("subtitle", "sub")');
    mod('low', 'Player.Replace("subtitle", "sub")');
    scripts.menuShown();
    final s = FakeSession(slice)..screens = await screensOf(['low', 'high']);
    scripts.opened(s);
    subtitle(s, 'Hello you.');
    scripts.frame(0.1);
    final ui = screens().ui;
    expect(screens().standIns.has('subtitle'), isTrue);
    expect(ui.isOpen('high.sub'), isTrue);
    expect(ui.isOpen('low.sub'), isFalse);
    expect(ui.get('high.sub', 'line', 'text'), 'Hello');
    expect(ui.get('high.sub', 'line', 'whole'), 'Hello you.');
    expect(ui.get('high.sub', 'line', 'color'), '#ffcc00');
    expect(screens().coveredBy('low', ScriptScreens.order), (
      'high',
      'subtitle',
    ));
    expect(screens().coveredBy('high', ScriptScreens.order), isNull);

    subtitle(s, 'Hello you.', shown: false);
    scripts.frame(0.1);
    expect(ui.isOpen('high.sub'), isFalse);
    expect(ui.get('high.sub', 'line', 'text'), isNull);

    // A screen that fails gives its place to the next one, then to ours.
    subtitle(s, 'Hello you.');
    s.screens.stop(s.screens.screens['high.sub']!, 'broken');
    scripts.frame(0.1);
    expect(ui.isOpen('high.sub'), isFalse);
    expect(ui.isOpen('low.sub'), isTrue);
    s.screens.stop(s.screens.screens['low.sub']!, 'broken');
    scripts.frame(0.1);
    expect(ui.isOpen('low.sub'), isFalse);
    expect(screens().standIns.has('subtitle'), isFalse);
  });

  test('the choices press the hidden buttons of the game', () async {
    mod('one', '''
Player.Replace("dialog", "sub")
Player.OnInput("sub", function(item, action) Player.Log(item .. " " .. action) end)
Player.Log((select(2, pcall(Player.Replace, "map", "sub"))))
''');
    scripts.menuShown();
    expect(logged('one').single, contains("no screen 'map'"));
    lines.clear();
    final s = FakeSession(slice)..screens = await screensOf(['one']);
    scripts.opened(s);
    void choices(int n) => s.game((m) {
      m.open('dialog');
      for (var i = 1; i <= 4; i++) {
        final item = 'ui_dialog_mouse$i';
        m
          ..set('dialog', item, 'shown', i <= n)
          ..set('dialog', item, 'rollover', i == 2)
          ..set('dialog', item, 'text', 'Choice $i')
          ..set('dialog', item, 'x', 0.25 * i)
          ..set('dialog', item, 'y', 0.75);
        for (final (k, v) in [
          ('sx', 0.1),
          ('sy', 0.1),
          ('bx0', -1.0),
          ('bx1', 1.0),
          ('by0', -0.5),
          ('by1', 0.5),
        ]) {
          m.set('dialog', item, k, v);
        }
      }
      m
        ..set('dialog', 'ui_dialog_timerBackground', 'shown', true)
        ..set('dialog', 'ui_dialog_timer', 'playing', true)
        ..set('dialog', 'ui_dialog_timer', 'time', 1.0)
        ..set('dialog', 'ui_dialog_timer', 'length', 4.0);
    });
    choices(3);
    scripts.frame(0.1);
    final ui = screens().ui;
    expect(ui.get('one.sub', 'timer', 'left'), 0.75);
    expect(ui.screens['one.sub']!.items['choices#2']!.values, {
      'number': 2.0,
      'text': 'Choice 2',
      'selected': true,
      'fade': 1.0,
    });
    screens()
      ..post(const UiEvent('one.sub', 'choices#2', 'choose'), session: s)
      ..post(const UiEvent('one.sub', 'choices#4', 'choose'), session: s)
      ..post(const UiEvent('one.sub', 'choices#2', 'look'), session: s);
    expect(s.controls.calls, ['click 0.500 0.750']);
    expect(logged('one'), [
      'choices#2 choose',
      'choices#4 choose',
      'choices#2 look',
    ]);

    // The cursor stays off the hidden buttons, which nothing draws.
    const view = Size(1600, 900);
    final uis = s.uis;
    Offset at(Offset p, {UiStandIns? standIns}) =>
        UiPointerMaps.map(uis, view, p, standIns: standIns);
    const over = Offset(0.5, 0.75);
    expect(at(over), over);
    expect(at(over, standIns: screens().standIns).dy, greaterThan(0.8));

    choices(1);
    scripts.frame(0.1);
    expect(ui.screens['one.sub']!.items['choices#2']?.values ?? {}, isEmpty);
  });

  test("the pause menu's entries", () async {
    mod('one', 'Player.Replace("menu", "page")');
    scripts.menuShown();
    final s = FakeSession(slice)..screens = await screensOf(['one']);
    scripts
      ..opened(s)
      ..frame(0.1);
    expect(screens().pauseScreen, 'one.page');
    final ui = screens().ui;
    screens().feedPause('Paused', ['Resume Game', 'Settings']);
    expect(ui.isOpen('one.page'), isTrue);
    expect(ui.get('one.page', 'entries#2', 'label'), 'Settings');
    screens().feedPause('Paused', ['Resume Game']);
    expect(ui.get('one.page', 'entries#2', 'label'), isNull);
    screens().feedPause('', null);
    expect(ui.isOpen('one.page'), isFalse);
  });
}

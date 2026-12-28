import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show jsonOfLua, luaOfJson;
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The mod Dialog Log with a `Player` that keeps what it gets.
final class _Mod {
  _Mod(this.kept) {
    final player = LuaTable();
    void fn(String name, int Function(LuaThread L) f) =>
        player.set(luaString(name), LuaNative(f, name));
    String text(LuaThread L, int n) => luaText(L.checkString(n));
    fn('Require', (L) {
      L.push(vm.call(_load(text(L, 1)), [player]).first);
      return 1;
    });
    fn('Get', (L) {
      L.push(luaOfJson(jsonDecode(kept[text(L, 1)] ?? 'null')));
      return 1;
    });
    fn('Set', (L) {
      final v = jsonOfLua(L, L.arg(2), 'Player.Set');
      v == null ? kept.remove(text(L, 1)) : kept[text(L, 1)] = jsonEncode(v);
      return 0;
    });
    fn('On', (L) {
      events[text(L, 1)] = L.arg(2)! as LuaFunction;
      return 0;
    });
    fn('OnInput', (L) {
      input = L.arg(2)! as LuaFunction;
      return 0;
    });
    fn('SetItem', (L) {
      final v = L.arg(4);
      (items[text(L, 2)] ??= {})[text(L, 3)] = v is String ? luaText(v) : v;
      return 0;
    });
    fn('Option', (L) {
      L.push(200.0);
      return 1;
    });
    fn('Pause', (L) {
      paused = text(L, 1);
      return 0;
    });
    for (final name in ['PauseEntry', 'Action']) {
      fn(name, (_) => 0);
    }
    vm.call(_load('player.lua'), [player]);
  }

  /// The values that stay when Lectern ends.
  final Map<String, String> kept;
  final events = <String, LuaFunction>{};
  final items = <String, Map<String, Object?>>{};
  late final LuaFunction input;
  String? paused;

  final vm = LuaVm(
    config: LuaProfile.minecraft2,
    host: MemoryLuaHost(),
    compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
  );

  LuaFunction _load(String path) => vm.load(
    File('${mcsmRepo()}/mods/dialog_log/$path').readAsBytesSync(),
    '=$path',
  );

  void event(String name, [List<Object?> values = const []]) =>
      vm.call(events[name]!, [for (final v in values) luaOfJson(v)]);

  void session(String playthrough, int save, {String episode = 'ep201'}) {
    event('session', [
      {'playthrough': playthrough, 'episode': episode},
    ]);
    event('message', ['save', save]);
  }

  void line(String who, String text, {String place = 'Beacon Town'}) =>
      event('message', [
        'line',
        {'who': who, 'text': text, 'place': place, 'color': '#ffffff'},
      ]);

  /// The rows of the open screen, the latest first, each with the texts that
  /// it shows.
  List<String> rows() {
    items.clear();
    vm.call(input, [luaString(''), luaString('open')]);
    return [
      for (var i = 1; items['entries#$i']?['kind'] != null; i++)
        [
          for (final key in ['who', 'text', 'note', 'o1', 's1', 'o2', 's2'])
            ?items['entries#$i']![key],
        ].join(' '),
    ];
  }
}

void main() {
  const one = 'saveslot1.bundle';

  test('the lines stand under their place, the speaker once', () {
    final m = _Mod({})..session(one, 0);
    m
      ..line('Petra', 'Hi.')
      ..line('Petra', 'Ready?')
      ..line('Jesse', 'Yes.', place: 'Order Hall');
    expect(m.rows(), [
      'Jesse Yes.',
      'Order Hall',
      'Ready?',
      'Petra Hi.',
      'Beacon Town',
    ]);
  });

  test('a choice has its options, the one taken and its note', () {
    final m = _Mod({})..session(one, 0);
    m
      ..event('choice', [
        {
          'option': 3,
          'options': [
            {'number': 1, 'text': 'No.'},
            {'number': 3, 'text': ''},
          ],
        },
      ])
      ..line('Petra', 'Fine.')
      ..event('note', [
        {'note': 'Petra will remember that.'},
      ]);
    expect(m.rows(), [
      'Petra Fine.',
      'Beacon Town',
      'Petra will remember that. No. other … taken',
    ]);
    expect(m.items['choices#1'], {'at': 3.0});
  });

  test('it stays when Lectern ends, up to the save that the game starts from '
      'again', () {
    final kept = <String, String>{};
    _Mod(kept)
      ..session(one, 0)
      ..line('Petra', 'One.')
      ..event('message', ['save', 4])
      ..line('Petra', 'Two.')
      ..event('message', ['save', 5])
      ..line('Petra', 'Three.')
      ..event('sessionEnd');
    // From the latest save.
    final again = _Mod(kept)..session(one, 5);
    expect(again.rows().first, 'Two.');
    again
      ..line('Jesse', 'New.')
      ..event('sessionEnd');
    // From an older one.
    expect((_Mod(kept)..session(one, 4)).rows(), ['Petra One.', 'Beacon Town']);
    // A new game in the same slot, and another playthrough.
    expect((_Mod(kept)..session(one, 0)).rows(), isEmpty);
    expect((_Mod(kept)..session('saveslot2.bundle', 5)).rows(), isEmpty);
    expect((_Mod(kept)..session(one, 5, episode: 'ep101')).rows(), isEmpty);
  });

  test('a copy of a playthrough has the lines up to its save', () {
    const two = 'saveslot2.bundle';
    final kept = <String, String>{};
    final m = _Mod(kept)
      ..session(one, 0)
      ..line('Petra', 'One.')
      ..event('message', ['save', 4])
      ..line('Petra', 'Two.')
      ..event('message', ['save', 5])
      ..event('sessionEnd')
      ..event('copied', [
        {'episode': 'ep201', 'from': one, 'to': two, 'save': 4},
      ])
      ..session(two, 4);
    expect(m.rows(), ['Petra One.', 'Beacon Town']);
    m.event('sessionEnd');
    expect((_Mod(kept)..session(one, 5)).rows().first, 'Two.');
  });

  test('the playthroughs played last stay', () {
    final kept = <String, String>{};
    for (var i = 1; i <= 10; i++) {
      _Mod(kept)
        ..session('saveslot$i.bundle', 0)
        ..line('Petra', 'Hi.')
        ..event('sessionEnd');
    }
    expect(kept.keys.toSet(), {
      'playthroughs',
      for (var i = 3; i <= 10; i++) 's2 saveslot$i.bundle',
    });
  });

  test('its key opens the pause menu at the log', () {
    final m = _Mod({})..event('action', ['open']);
    expect(m.paused, 'main');
  });

  test('a scene of the game without subtitles, as the main menu, gives no '
      'line and no error', () {
    final m = _Mod({});
    final mod = LuaTable();
    LuaFunction? tick;
    mod
      ..set(
        luaString('EveryTick'),
        LuaNative((L) {
          tick = L.arg(1)! as LuaFunction;
          return 0;
        }, 'EveryTick'),
      )
      ..set(
        luaString('Send'),
        LuaNative((L) => throw StateError('a message'), 'Send'),
      );
    m.vm.call(m._load('init.lua'), [null, mod]);
    m.vm.call(tick!, []);
  });
}

// The `Player` table that each file of a mod's player script gets.
import 'dart:convert';

import 'package:mcsm_game/mcsm_game.dart' show luaString, luaText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiInput, UiInputKind;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';

import '../../platform/input_map.dart' show postedOf;
import '../../platform/input_names.dart';
import '../../platform/mod_actions.dart';
import '../mods_rows.dart' show modName;
import 'library_api.dart';
import 'look_api.dart';
import 'player_scripts.dart';
import 'script_screens.dart';

/// The events of `Player.On`.
const playerEvents = {
  'menu',
  'session',
  'sessionEnd',
  'scene',
  'cut',
  'pause',
  'resume',
  'saved',
  'copied',
  'episodeEnd',
  'frame',
  'message',
  ...modEvents,
  _libraryEvent,
  ..._inputEvents,
};

/// The events of the part `input`.
const _inputEvents = {'key', 'pad', 'action', 'actionEnd', 'forward'};

/// The event of the part `saves`.
const _libraryEvent = 'library';

/// The most characters of an action's label, which a row of the Controls tab
/// has room for.
const _maxLabel = 24;

/// The most seconds of `Player.Press`.
const _maxPress = 60.0;

/// Raises an error in [L] when `metadata.yml` of [r] does not list [part].
void needPart(LuaThread L, ScriptRun r, String part, String call) {
  if (r.mod.player.contains(part)) return;
  L.luaError(
    "Player.$call: metadata.yml needs the line 'player: "
    "[${[...r.mod.player, part].join(', ')}]'",
  );
}

/// Makes the `Player` table of [r].
LuaTable playerTable(PlayerScripts scripts, ScriptRun r) {
  final t = LuaTable();
  void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));

  t
    ..set('Id', luaString(r.id))
    ..set('Version', luaString(r.mod.version))
    ..set('Api', PlayerMods.api.toDouble());

  fn('On', (L) {
    final event = L.checkString(1), f = L.arg(2);
    if (!playerEvents.contains(event)) {
      L.luaError(
        "Player.On: there is no event '$event'. The events are "
        '${playerEvents.join(', ')}',
      );
    }
    if (f is! LuaFunction) L.typeErrorArg(2, 'function');
    if (_inputEvents.contains(event)) needPart(L, r, 'input', 'On("$event")');
    if (event == _libraryEvent) needPart(L, r, 'saves', 'On("$event")');
    (r.handlers[event] ??= []).add(f);
    return 0;
  });
  fn('Option', (L) {
    final name = L.checkString(1);
    final v = r.option(luaText(name));
    if (v == null) L.luaError("Player.Option: options.yml has no '$name'");
    L.push(v is String ? luaString(v) : v);
    return 1;
  });
  fn('Log', (L) {
    scripts.log('mod ${r.id}: ${luaText(L.toLString(1) ?? '')}');
    return 0;
  });
  fn('Read', (L) {
    final f = modFile(L, r.mod.ownFile, L.checkString(1), 'Player.Read');
    L.push(f == null ? null : latin1.decode(f.readAsBytesSync()));
    return 1;
  });
  fn('Json', (L) {
    L.push(luaOfJsonText(L, luaText(L.checkString(1)), 'Player.Json'));
    return 1;
  });
  fn('Require', (L) {
    final rel = L.checkString(1);
    final f = modFile(L, r.mod.ownFile, rel, 'Player.Require');
    if (f == null) L.luaError("Player.Require: the mod has no file '$rel'");
    final key = rel.toLowerCase();
    // The entry is there before the file runs. Two files that require each
    // other then end.
    if (!r.required.containsKey(key)) {
      r.required[key] = null;
      r.required[key] = scripts.runFile(r, rel, f, L);
    }
    L.push(r.required[key]);
    return 1;
  });
  fn('Get', (L) {
    L.push(luaOfJson(r.store.get(luaText(L.checkString(1)))));
    return 1;
  });
  fn('Set', (L) {
    final key = luaText(L.checkString(1));
    if (!r.store.set(key, jsonOfLua(L, L.arg(2), 'Player.Set'))) {
      L.luaError('Player.Set: the values of a mod have at most 1 MB');
    }
    return 0;
  });
  fn('Send', (L) {
    final name = luaText(L.checkString(1));
    final text = jsonEncode(jsonOfLua(L, L.arg(2), 'Player.Send'));
    if (text.length > modMaxMessage) {
      L.luaError('Player.Send: a message is larger than 64 KB');
    }
    L.push(scripts.send(r, name, text));
    return 1;
  });
  fn('Session', (L) {
    L.push(switch (scripts.session) {
      null => null,
      final s => sessionTable(s),
    });
    return 1;
  });
  _inputCalls(scripts, r, fn);
  _menuCalls(scripts, r, fn);
  libraryCalls(scripts, r, fn);
  lookCalls(scripts, r, t);
  return t;
}

/// The calls of the part `input`.
void _inputCalls(
  PlayerScripts scripts,
  ScriptRun r,
  void Function(String name, LuaCFunction f) add,
) {
  void fn(String name, LuaCFunction f) => add(name, (L) {
    needPart(L, r, 'input', name);
    return f(L);
  });

  /// The input that argument [n] gives by its name.
  UiInput named(LuaThread L, int n, String call) {
    final name = luaText(L.checkString(n));
    return inputNamed(name) ??
        L.luaError("Player.$call: there is no input '$name'");
  }

  fn('Action', (L) {
    final id = luaText(L.checkString(1));
    final label = luaText(L.checkString(2)).trim();
    if (!PlayerMods.idForm.hasMatch(id)) {
      L.luaError(
        "Player.Action: the id '$id' has other characters than "
        'a to z, 0 to 9 and _',
      );
    }
    if (label.isEmpty || label.length > _maxLabel) {
      L.luaError('Player.Action: a label has 1 to $_maxLabel characters');
    }
    UiInput? asked(int n, UiInputKind kind, String what) {
      if (L.arg(n) == null) return null;
      final i = named(L, n, 'Action');
      if (i.kind != kind) {
        L.luaError("Player.Action: '${inputName(i)}' is no $what");
      }
      return i;
    }

    final a = ModAction(
      mod: r.id,
      modLabel: modName(r.mod),
      id: id,
      label: label,
      key: asked(3, UiInputKind.key, 'key'),
      button: asked(4, UiInputKind.pad, 'button of a pad'),
    );
    final mine = ModActions.all.where((b) => b.mod == r.id && b.id != id);
    if (mine.length >= ModActions.most) {
      L.luaError('Player.Action: a mod has at most ${ModActions.most} actions');
    }
    ModActions.add(a);
    return 0;
  });
  fn('Press', (L) {
    final input = named(L, 1, 'Press');
    final seconds = L.arg(2) == null ? 0.1 : L.checkNumber(2);
    if (input.kind != UiInputKind.pad && postedOf(input) == null) {
      L.luaError("Player.Press: the game has no key '${inputName(input)}'");
    }
    if (!(seconds >= 0 && seconds <= _maxPress)) {
      L.luaError('Player.Press: a press has 0 to 60 seconds');
    }
    L.push(scripts.session?.controls.press(input, seconds) ?? false);
    return 1;
  });
  fn('Speed', (L) {
    if (L.arg(1) != null) {
      final v = L.checkNumber(1);
      if (!(v >= 0.1 && v <= 8)) {
        L.luaError('Player.Speed: a speed is 0.1 to 8');
      }
      scripts.speed(r, v);
    }
    L.push(luaNumber(scripts.session?.controls.speed ?? 1, true));
    return 1;
  });
  fn('Hold', (L) {
    if (L.arg(1) case final on?) scripts.hold(r, on != false);
    L.push(scripts.session?.controls.held ?? false);
    return 1;
  });
  fn('Forward', (L) {
    final to = L.checkString(1);
    if (to != 'choice' && to != 'scene') {
      L.luaError("Player.Forward: '$to' is not choice or scene");
    }
    L.push(scripts.session?.controls.forward(scene: to == 'scene') ?? false);
    return 1;
  });
}

/// The calls of the part `menus`.
void _menuCalls(
  PlayerScripts scripts,
  ScriptRun r,
  void Function(String name, LuaCFunction f) add,
) {
  final screens = scripts.screens;
  void fn(String name, LuaCFunction f) => add(name, (L) {
    needPart(L, r, 'menus', name);
    return f(L);
  });

  /// The screen that argument [n] gives, by its name in the UI model.
  String screen(LuaThread L, int n, String call) {
    final name = luaText(L.checkString(n));
    return screens.nameOf(r, name) ??
        L.luaError("Player.$call: the mod has no file 'screens/$name.rfwtxt'");
  }

  void entry(String name, {required bool pause}) => fn(name, (L) {
    final label = luaText(L.checkString(1)).trim();
    if (label.isEmpty || label.length > ScriptScreens.maxLabel) {
      L.luaError(
        'Player.$name: a label has 1 to ${ScriptScreens.maxLabel} characters',
      );
    }
    if (!screens.addEntry(r, label, screen(L, 2, name), pause: pause)) {
      L.luaError(
        'Player.$name: a mod has at most ${ScriptScreens.mostEntries} rows in '
        'the ${pause ? 'pause' : 'main'} menu',
      );
    }
    return 0;
  });
  entry('MenuEntry', pause: false);
  entry('PauseEntry', pause: true);
  fn('Open', (L) {
    screens.show(screen(L, 1, 'Open'));
    return 0;
  });
  fn('Pause', (L) {
    final name = screen(L, 1, 'Pause');
    if (!screens.pauseEntries.any((e) => e.screen == name)) {
      L.luaError('Player.Pause: no Player.PauseEntry opens the screen');
    }
    L.push(scripts.session?.controls.pauseAt(name) ?? false);
    return 1;
  });
  fn('Close', (L) {
    screens.close(screen(L, 1, 'Close'));
    return 0;
  });
  fn('IsOpen', (L) {
    L.push(screens.model.isOpen(screen(L, 1, 'IsOpen')));
    return 1;
  });
  fn('SetItem', (L) {
    final v = L.arg(4);
    screens.model.set(
      screen(L, 1, 'SetItem'),
      luaText(L.checkString(2)),
      luaText(L.checkString(3)),
      switch (v) {
        final String s => luaText(s),
        final double _ || final bool _ || null => v,
        _ => L.luaError(
          'Player.SetItem: a value is a bool, a number or a text',
        ),
      },
    );
    return 0;
  });
  fn('GetItem', (L) {
    final v = screens.model.get(
      screen(L, 1, 'GetItem'),
      luaText(L.checkString(2)),
      luaText(L.checkString(3)),
    );
    L.push(v is String ? luaString(v) : v);
    return 1;
  });
  fn('OnInput', (L) {
    final f = L.arg(2);
    if (f is! LuaFunction?) L.typeErrorArg(2, 'function');
    screens.onInput(screen(L, 1, 'OnInput'), f);
    return 0;
  });
  fn('Replace', (L) {
    final what = luaText(L.checkString(1));
    if (ScriptScreens.problemOf(what) case final why?) {
      L.luaError('Player.Replace: $why');
    }
    screens.replace(r, what, L.arg(2) == null ? null : screen(L, 2, 'Replace'));
    return 0;
  });
}

/// The facts of [s] as `Player.Session` gives them.
LuaTable sessionTable(ScriptSession s) => LuaTable()
  ..set('episode', luaString(s.episode))
  ..set('scene', s.scene == null ? null : luaString(s.scene!))
  ..set('playthrough', s.playthrough == null ? null : luaString(s.playthrough!))
  ..set('time', luaNumber(s.time, true));

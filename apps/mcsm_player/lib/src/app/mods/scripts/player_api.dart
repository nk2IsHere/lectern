// The `Player` table that each file of a mod's player script gets.
import 'dart:convert';

import 'package:mcsm_game/mcsm_game.dart' show luaString, luaText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';

import 'player_scripts.dart';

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
  'episodeEnd',
  'frame',
  'message',
};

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
  return t;
}

/// The facts of [s] as `Player.Session` gives them.
LuaTable sessionTable(ScriptSession s) => LuaTable()
  ..set('episode', luaString(baseNameOf(s.slice)))
  ..set('scene', s.scene == null ? null : luaString(s.scene!))
  ..set('playthrough', s.playthrough == null ? null : luaString(s.playthrough!))
  ..set('time', luaNumber(s.time, true));

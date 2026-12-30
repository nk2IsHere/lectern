// The values between the scripts of the game and a mod.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart';

import '../../scenes/scenes.dart';
import '../../session/session.dart';
import 'host_rows.dart';

const _nil = 0, _bool = 1, _number = 2, _text = 3, _agent = 4;
const _chore = 5, _function = 6, _list = 7, _map = 8;

/// Something of the game that plays, by its row.
typedef _Row = (int, int);

// alloc-cold: a call between a script and the mod
/// Gives the mod [value], a value of the game or of its scripts.
void giveValue(HostRows rows, Object? value, [LuaContext? lua]) {
  final to = rows.memory.give;
  final own = value is LuaTable ? lua?.objects.cache.objectOf(value) : null;
  switch (own ?? value) {
    case null:
      to.integer(_nil);
    case final bool v:
      to
        ..integer(_bool)
        ..flag(v);
    case final num v:
      to
        ..integer(_number)
        ..number(v.toDouble());
    case final String v:
      to
        ..integer(_text)
        ..text(v);
    case final GameAgent v when v.alive:
      to.integer(_agent);
      rows.giveAgent(v);
    case final Controller v:
      final had = rows.playing.indexOf(v), row = had >= 0 ? had : rows.play(v);
      to
        ..integer(_chore)
        ..integer(row)
        ..integer(rows.useOf(row));
    case final LuaFunction v:
      to
        ..integer(_function)
        ..integer(rows.functionOf(v));
    case final List<Object?> v:
      to
        ..integer(_list)
        ..integer(v.length);
      for (final one in v) {
        giveValue(rows, one, lua);
      }
    case final LuaTable v:
      if (v.length() case final n when n > 0) {
        return giveValue(rows, [for (var i = 1; i <= n; i++) v.getInt(i)], lua);
      }
      final all = [
        for (final (key, one) in _entries(v))
          if (key is String) (key, one),
      ];
      to
        ..integer(_map)
        ..integer(all.length);
      for (final (key, one) in all) {
        to.text(key);
        giveValue(rows, one, lua);
      }
    case final other:
      to
        ..integer(_text)
        ..text('$other');
  }
}

Iterable<(Object?, Object?)> _entries(LuaTable t) sync* {
  Object? key;
  while (true) {
    final next = t.next(key);
    if (next == null) return;
    yield next;
    key = next.$1;
  }
}

// alloc-cold: a call between a script and the mod
/// Reads a value of the mod.
Object? takeValue(LuaContext lua, HostRows rows) {
  final from = rows.memory.take;
  return switch (from.integer()) {
    _nil => null,
    _bool => from.flag(),
    _number => from.number(),
    _text => from.text(),
    _agent => rows.agents[from.integer()],
    _chore => (from.integer(), from.integer()),
    _function => rows.functions[from.integer()],
    _list => [for (var n = from.integer(); n > 0; n--) takeValue(lua, rows)],
    final kind => throw StateError('No value has the kind $kind.'),
  };
}

// alloc-cold: a call between a script and the mod
/// The value [v] of [takeValue] for a script.
Object? luaOf(LuaContext lua, Object? v, HostRows rows) => switch (v) {
  final GameAgent a => lua.agentTable(a),
  final _Row r => switch (rows.at(r.$1, r.$2)) {
    final c? => lua.controllerTable(c),
    null => null,
  },
  final List<Object?> all => _tableOf(lua, all, rows),
  _ => v,
};

LuaTable _tableOf(LuaContext lua, List<Object?> all, HostRows rows) {
  final t = LuaTable();
  for (var i = 0; i < all.length; i++) {
    t.setInt(i + 1, luaOf(lua, all[i], rows));
  }
  return t;
}

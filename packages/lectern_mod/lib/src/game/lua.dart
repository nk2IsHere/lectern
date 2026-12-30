part of 'game.dart';

/// A function of the game's scripts, or of the mod's own Lua, that the mod can
/// start.
final class ScriptCallback {
  ScriptCallback._(this._link, this.id);
  final GameLink _link;
  final int id;

  // alloc-cold: some times in a fight
  /// Starts it in a thread of the game with [values]. A value is a number, a
  /// bool, a text, null, an [Agent] or a [Chore]. The script runs up to its
  /// first wait before this returns and can call functions of the mod.
  void call([List<Object?> values = const []]) {
    _link._give
      ..begin()
      ..integer(id);
    _writeValue(_link._give, values);
    _link._request(GameRequest.callFunction);
  }
}

/// The values that a script gave to a function of the mod.
final class ScriptValues {
  ScriptValues._(this._game, this._all);
  final Game _game;
  final List<Object?> _all;

  int get length => _all.length;
  Object? operator [](int i) => i < _all.length ? _all[i] : null;

  /// The agent at [i], also by its name, or null.
  Agent? agent(int i) => switch (this[i]) {
    final Agent a => a,
    final String name => _game.agent(name),
    _ => null,
  };
  Chore? chore(int i) => this[i] is Chore ? this[i]! as Chore : null;
  ScriptCallback? function(int i) =>
      this[i] is ScriptCallback ? this[i]! as ScriptCallback : null;
  double? number(int i) => this[i] is double ? this[i]! as double : null;
  String? text(int i) => this[i] is String ? this[i]! as String : null;

  /// Whether the value at [i] is true. nil and false are not.
  bool isTrue(int i) => this[i] != null && this[i] != false;
}

/// A function of the mod for the scripts of the game. It returns the values for
/// the script: numbers, bools, texts, null, agents, chores and lists of them.
typedef ScriptFunction = List<Object?> Function(ScriptValues values);

// The kinds of values between a script and a mod.
const _nil = 0, _bool = 1, _number = 2, _textValue = 3, _agentValue = 4;
const _choreValue = 5, _functionValue = 6, _list = 7, _map = 8;

// alloc-cold: a call between a script and the mod
void _writeValue(WireWriter to, Object? value) {
  switch (value) {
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
        ..integer(_textValue)
        ..text(v);
    case final Agent v:
      to
        ..integer(_agentValue)
        ..integer(v.id);
    case final Playing v:
      to
        ..integer(_choreValue)
        ..integer(v._id)
        ..integer(v._use);
    case final ScriptCallback v:
      to
        ..integer(_functionValue)
        ..integer(v.id);
    case final List<Object?> v:
      to
        ..integer(_list)
        ..integer(v.length);
      for (final one in v) {
        _writeValue(to, one);
      }
    default:
      throw ArgumentError.value(value, 'value', 'A script takes no such value');
  }
}

// alloc-cold: a call between a script and the mod
Object? _readValue(GameLink link) {
  final from = link._take;
  return switch (from.integer()) {
    _nil => null,
    _bool => from.flag(),
    _number => from.number(),
    _textValue => from.text(),
    _agentValue => link._readAgent(),
    _choreValue => Chore._(link, from.integer(), from.integer()),
    _functionValue => ScriptCallback._(link, from.integer()),
    _list => [for (var n = from.integer(); n > 0; n--) _readValue(link)],
    _map => {
      for (var n = from.integer(); n > 0; n--) from.text(): _readValue(link),
    },
    final kind => throw StateError('No value has the kind $kind.'),
  };
}

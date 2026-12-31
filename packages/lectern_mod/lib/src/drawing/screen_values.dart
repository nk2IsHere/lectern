import 'dart:typed_data';

import 'package:prismarine_programs/program.dart' show ProgramArea;

import 'words.dart';

/// The orders of a list of values.
abstract final class ValueOp {
  static const end = 0;

  /// As `DrawOp.text`.
  static const text = 1;

  /// All values go. The ones after it are the whole screen.
  static const whole = 2;

  /// The text of the item's name. Its values before go.
  static const item = 3;

  /// The text of the key and the value.
  static const number = 4, flag = 5, words = 6;

  /// The text of the name of a picture that the look does not have.
  static const missing = 7;
}

/// The values of a screen, which the mod's Lua or its part `Game` gave, by the
/// item and the key.
final class ScreenValues {
  final _items = <String, Map<String, _Value>>{};

  _Value? _of(String item, String key) {
    final v = _items[item]?[key];
    return v == null || v.kind == 0 ? null : v;
  }

  bool has(String item, String key) => _of(item, key) != null;

  /// Calls [body] with each item of the list [list] that has a value, such as
  /// `prompts#7` of the list `prompts`.
  void each(String list, void Function(String item) body) {
    for (final MapEntry(key: item, value: values) in _items.entries) {
      if (item.length <= list.length ||
          item.codeUnitAt(list.length) != 0x23 ||
          !item.startsWith(list)) {
        continue;
      }
      for (final v in values.values) {
        if (v.kind == 0) continue;
        body(item);
        break;
      }
    }
  }

  double number(String item, String key, [double fallback = 0]) {
    final v = _of(item, key);
    return v == null || v.kind != ValueOp.number ? fallback : v.number;
  }

  bool flag(String item, String key) {
    final v = _of(item, key);
    return v != null && v.kind == ValueOp.flag && v.number != 0;
  }

  /// The text, or null without one.
  String? text(String item, String key) {
    final v = _of(item, key);
    return v == null || v.kind != ValueOp.words ? null : v.text;
  }

  // alloc-setup: for the tests of a mod
  /// Gives [item] the [values], numbers, texts and bools by their key, in place
  /// of those it had.
  void set(String item, Map<String, Object> values) {
    final to = _items[item] ??= {};
    to.values.forEach(_drop);
    for (final MapEntry(:key, :value) in values.entries) {
      final v = to[key] ??= _Value();
      switch (value) {
        case final num n:
          v
            ..kind = ValueOp.number
            ..number = n.toDouble();
        case final bool b:
          v
            ..kind = ValueOp.flag
            ..number = b ? 1 : 0;
        default:
          v
            ..kind = ValueOp.words
            ..text = '$value';
      }
    }
  }

  static void _drop(_Value v) => v.kind = 0;
  static void _dropItem(String _, Map<String, _Value> item) =>
      item.values.forEach(_drop);

  /// Drops all values.
  void forget() => _items.forEach(_dropItem);

  /// Takes the changes in [words] from [at] on, new texts into [texts] and the
  /// names of pictures into [missing].
  void take(
    Float64List words,
    int at, {
    required List<String> texts,
    required Set<String> missing,
  }) {
    var item = _nothing;
    while (true) {
      switch (words[at++].toInt()) {
        case ValueOp.end:
          return;
        case ValueOp.text:
          final length = words[at + 1].toInt();
          texts.add(textAt(words, at + 2, length));
          at += 2 + ((length + 7) >> 3);
        case ValueOp.whole:
          forget();
        case ValueOp.missing:
          missing.add(texts[words[at++].toInt()]);
        case ValueOp.item:
          final name = texts[words[at++].toInt()];
          // alloc: a new item
          item = _items[name] ??= {};
          item.values.forEach(_drop);
        case final kind:
          final key = texts[words[at++].toInt()], number = words[at++];
          // alloc: a new key
          final v = item[key] ??= _Value();
          v.kind = kind;
          if (kind == ValueOp.words) {
            v.text = texts[number.toInt()];
          } else {
            v.number = number;
          }
      }
    }
  }

  static final _nothing = <String, _Value>{};
}

final class _Value {
  /// 0 for a value that is gone.
  int kind = 0;
  double number = 0;
  String text = '';
}

/// The values of a screen in Lectern.
abstract interface class ScreenSource {
  /// Writes what changed since the last call. With another [version] than in
  /// that one it writes all, after [ValuesWriter.whole].
  void write(ValuesWriter to, int version);
}

/// Lectern's side of [ScreenValues].
final class ValuesWriter {
  final _to = WordWriter(ValueOp.text.toDouble());

  bool get isFull => _to.isFull;
  void forget() => _to.forget();

  /// Begins the call for the screen [screen] with [facts] before the values.
  void begin(ProgramArea area, List<double> facts) {
    _to
      ..begin(area)
      ..room(facts.length);
    for (var i = 0; i < facts.length; i++) {
      _to.add(facts[i]);
    }
  }

  void end() {
    _to
      ..room(1)
      ..add(ValueOp.end + 0.0)
      ..end();
  }

  /// All items come after this.
  void whole() => _to
    ..room(1)
    ..add(ValueOp.whole + 0.0);

  /// All values of the item [name] come after this.
  void item(String name) => _named(ValueOp.item, name);

  void missing(String picture) => _named(ValueOp.missing, picture);

  void _named(int order, String name) {
    final n = _to.numberOf(name);
    _to
      ..room(2)
      ..add(order.toDouble())
      ..add(n);
  }

  void number(String key, double value) => _value(ValueOp.number, key, value);
  void flag(String key, {required bool value}) =>
      _value(ValueOp.flag, key, value ? 1 : 0);
  void text(String key, String value) =>
      _value(ValueOp.words, key, _to.numberOf(value));

  void _value(int kind, String key, double value) {
    final n = _to.numberOf(key);
    _to
      ..room(3)
      ..add(kind.toDouble())
      ..add(n)
      ..add(value);
  }
}

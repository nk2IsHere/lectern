// The data of a mod's screen, the values of its screen of the UI model.
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:rfw/rfw.dart' show DynamicContent;

/// Keeps a [content] in step with a screen of the UI model. The item
/// `title` is `data.title` with its values by key. The items `nodes#1`,
/// `nodes#2` and so on are also the list `data.nodes`, in the order of their
/// numbers, for a loop over them. Each entry has the item's name as `id`.
final class ModScreenData {
  final content = DynamicContent();

  UiScreen? _screen;
  int _seen = -1, _seenItems = -1;

  /// The lists by name, each entry with its item's number.
  final _lists = <String, Map<String, (double, Map<String, Object?>)>>{};
  final _plain = <String>{};

  /// Takes the changes of [s] since the last call into [content].
  // alloc-cold: only on a frame that changed the screen.
  void sync(UiScreen s) {
    final whole = !identical(s, _screen);
    if (!whole && s.version == _seen) return;
    final changedLists = <String>{};
    if (whole || s.itemsVersion != _seenItems) {
      for (final name in _plain.toList()) {
        if (s.items.containsKey(name)) continue;
        content.update(name, const <String, Object?>{});
        _plain.remove(name);
      }
      for (final MapEntry(key: list, value: entries) in _lists.entries) {
        final before = entries.length;
        entries.removeWhere((name, _) => !s.items.containsKey(name));
        if (entries.length != before) changedLists.add(list);
      }
    }
    for (final MapEntry(key: name, value: item) in s.items.entries) {
      if (!whole && item.version <= _seen) continue;
      final values = {
        for (final MapEntry(:key, :value) in item.values.entries) key: ?value,
      };
      final hash = name.lastIndexOf('#');
      final number = hash <= 0
          ? null
          : double.tryParse(name.substring(hash + 1));
      if (number == null) {
        content.update(name, values);
        _plain.add(name);
        continue;
      }
      final list = name.substring(0, hash);
      changedLists.add(list);
      final entries = _lists[list] ??= {};
      // An item whose keys are all removed is no entry of its list.
      if (values.isEmpty) {
        entries.remove(name);
      } else {
        entries[name] = (number, {'id': name, ...values});
      }
    }
    for (final list in changedLists) {
      final entries = _lists[list]!.values.toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
      content.update(list, [for (final e in entries) e.$2]);
    }
    _screen = s;
    _seen = s.version;
    _seenItems = s.itemsVersion;
  }
}

/// The input that the event [action] of a mod's screen named [screen] posts,
/// with the arguments that its text gives. A number is a double as in the UI
/// model.
UiEvent modScreenEvent(
  String screen,
  String action,
  Map<String, Object?> arguments,
) => UiEvent(
  screen,
  modText(arguments['item']),
  action,
  switch (arguments['value']) {
    final num v => v.toDouble(),
    final bool v => v,
    final String v => v,
    _ => null,
  },
);

/// A value of the data as a text, a whole number without its decimals.
String modText(Object? v) => switch (v) {
  final String s => s,
  final double d when d == d.truncateToDouble() && d.abs() < 1e15 =>
    '${d.toInt()}',
  final num n => '$n',
  final bool b => '$b',
  _ => '',
};

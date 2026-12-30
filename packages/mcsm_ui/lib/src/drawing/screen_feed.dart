import 'package:lectern_mod/host.dart' show ScreenSource, ValuesWriter;
import 'package:prismarine_ui/prismarine_ui.dart' show UiItem, UiScreen;

/// The values of a screen of the UI model for the mod that draws it.
final class ScreenFeed implements ScreenSource {
  /// The screen to read. Another object is another screen.
  UiScreen? screen;

  UiScreen? _sent;
  int _version = -1, _values = -1;
  late ValuesWriter _to;
  bool _whole = false;

  @override
  void write(ValuesWriter to, int version) {
    final s = screen;
    if (s == null) return;
    _to = to;
    _whole =
        !identical(s, _sent) || version != _values || s.itemsVersion > _version;
    if (_whole) to.whole();
    s.items.forEach(_item);
    _sent = s;
    _values = version;
    _version = s.version;
  }

  void _item(String name, UiItem item) {
    // A model that no delta fills keeps its versions at 0.
    if (!_whole && item.version > 0 && item.version <= _version) return;
    _to.item(name);
    item.values.forEach(_value);
  }

  void _value(String key, Object? value) {
    switch (value) {
      case final double d:
        _to.number(key, d);
      case final bool b:
        _to.flag(key, value: b);
      case final String s:
        _to.text(key, s);
    }
  }
}

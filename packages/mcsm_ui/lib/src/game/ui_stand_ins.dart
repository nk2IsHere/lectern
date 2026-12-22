// Other screens in the place of the game's own. A mod's screen that stands in
// for one of the UI layer's reads plain facts of what the game shows, and the
// layer leaves its own screen out.
import 'dart:ui' show Offset;

import 'ui_layer.dart' show UiScreenContext;
import 'ui_pointer.dart' show UiPointerMap;

/// Takes the value of [key] of [item], a bool, a double or a String. An item
/// `choices#2` is the second entry of the list `choices`.
typedef UiFactSink = void Function(String item, String key, Object value);

/// Gives what the game's screen shows as facts. Returns whether it shows
/// something.
typedef UiFacts = bool Function(UiScreenContext c, UiFactSink set);

/// Gives the place of the game's hidden control that the event [action] of
/// [item] presses, in shares of the view from its top left, or null for an
/// event that presses none.
typedef UiFactPress =
    Offset? Function(UiScreenContext c, String item, String action);

/// A screen of the layer that another one can stand in for.
final class UiReplaceable {
  const UiReplaceable(this.models, this.facts, {this.press, this.pointer});

  /// The names of the model's screens that show it. A season uses one of
  /// them.
  final List<String> models;
  final UiFacts facts;
  final UiFactPress? press;

  /// Keeps the cursor out of the hidden controls, which the stand-in does not
  /// draw in their places.
  final UiPointerMap? pointer;
}

/// The screens that can be replaced by the names that mods use, registered by
/// the build-time mods.
abstract final class UiReplaceables {
  static final all = <String, UiReplaceable>{};

  /// The screen that the model's screen [model] shows, or null.
  static UiReplaceable? of(String model) {
    for (final r in all.values) {
      if (r.models.contains(model)) return r;
    }
    return null;
  }

  /// Adds [screens]. A name that is registered already keeps its screen.
  static void register(Map<String, UiReplaceable> screens) {
    for (final MapEntry(:key, :value) in screens.entries) {
      all.putIfAbsent(key, () => value);
    }
  }
}

/// The screens of the model that the UI layer leaves out for now.
final class UiStandIns {
  final _models = <String>{};

  /// Counts the changes.
  int version = 0;

  bool has(String model) => _models.contains(model);

  void add(String model) {
    if (_models.add(model)) version++;
  }

  void remove(String model) {
    if (_models.remove(model)) version++;
  }

  void clear() {
    if (_models.isEmpty) return;
    _models.clear();
    version++;
  }
}

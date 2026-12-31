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

/// Reads the art of what the screen [model] shows, for the moment that it has to
/// draw again.
typedef UiPrepare = void Function(String model, UiScreenContext c);

/// Gives the agents of a 3D scene that the game's screen shows, by name.
typedef UiSceneAgents = Set<String> Function(UiScreenContext c);

/// A screen of the layer that another one can stand in for.
final class UiReplaceable {
  const UiReplaceable(
    this.models,
    this.facts, {
    this.press,
    this.pointer,
    this.parts = const {},
    this.answered = false,
    this.inScene,
    this.prepare,
  });

  /// The names of the model's screens that show it. Its facts are those of all
  /// that are open.
  final List<String> models;
  final UiFacts facts;

  /// Those of [models] that show more than this screen. They stay in the layer
  /// and leave out this part alone ([UiScreenContext.standIn]).
  final Set<String> parts;

  /// The game waits here for an answer of the player. A stand-in that draws
  /// nothing then gives the place back.
  final bool answered;

  /// The agents that the renderer draws in a 3D scene for this screen. It
  /// leaves them out while another one stands in.
  final UiSceneAgents? inScene;

  /// Runs on each change while another one stands in. The game's screen is then
  /// whole in its first frame when that one fails.
  final UiPrepare? prepare;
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
  /// Whether the whole screen is left out, by the model's name.
  final _models = <String, bool>{};

  /// Counts the changes.
  int version = 0;

  /// Whether another screen stands in for all of [model].
  bool has(String model) => _models[model] ?? false;

  /// The models that are left out as a whole.
  Iterable<String> get whole => _models.keys.where(has);

  /// Whether another screen stands in for [model] or for a part of it.
  bool touches(String model) => _models.containsKey(model);

  /// Leaves out the screens of [r].
  void add(UiReplaceable r) {
    for (final model in r.models) {
      _models[model] = !r.parts.contains(model);
    }
    version++;
  }

  /// Shows the screens of [r] again.
  void remove(UiReplaceable r) {
    r.models.forEach(_models.remove);
    version++;
  }

  void clear() {
    if (_models.isEmpty) return;
    _models.clear();
    version++;
  }
}

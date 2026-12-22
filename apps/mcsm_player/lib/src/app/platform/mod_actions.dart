// The actions that the mods' player scripts add to Settings, Controls.
import 'package:mcsm_ui/mcsm_ui.dart' show UiInput;

/// An action of a mod with the key and the pad button that it asks for.
final class ModAction {
  const ModAction({
    required this.mod,
    required this.modLabel,
    required this.id,
    required this.label,
    this.key,
    this.button,
  });

  /// The mod's id and its title.
  final String mod, modLabel;
  final String id, label;
  final UiInput? key, button;

  /// The action's name among those of all mods.
  String get name => '$mod/$id';
}

/// The actions of the running player scripts. The one registered first gets
/// an input that two of them ask for.
abstract final class ModActions {
  static final List<ModAction> _all = [];
  static List<ModAction> get all => _all;

  /// Counts the changes of [all].
  static int version = 0;

  /// The most actions of one mod.
  static const most = 16;

  /// Adds [a] or replaces the action with its name.
  static void add(ModAction a) {
    final at = _all.indexWhere((b) => b.name == a.name);
    at < 0 ? _all.add(a) : _all[at] = a;
    version++;
  }

  /// Drops the actions of [mod], or all of them.
  static void drop([String? mod]) {
    if (_all.isEmpty) return;
    _all.removeWhere((a) => mod == null || a.mod == mod);
    version++;
  }
}

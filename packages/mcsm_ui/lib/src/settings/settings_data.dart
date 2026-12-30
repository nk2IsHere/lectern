// The settings screen as plain data: the breadcrumb, the tabs, each tab's
// rows and the text and example of the panel beside them. The main menu
// and the pause menu in play fill it from the seasons' prefs and the
// player's options.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'settings_changes.dart' show UiSettingsChanges;
import 'settings_hints.dart' show UiActingInputs;

/// One row of a settings tab with its [label], the [description] that the
/// panel shows while the row has the focus and an [example] for the panel.
/// A row with a [disabled] reason takes the focus but no change. The
/// panel gives the reason.
sealed class UiSetting {
  const UiSetting(
    this.id,
    this.label, {
    this.description = '',
    this.disabled,
    this.example,
  });

  final String id;
  final String label;
  final String description;
  final String? disabled;

  /// Builds the panel's example of the row's effect, such as a subtitle
  /// line at the chosen size.
  final WidgetBuilder? example;

  bool get enabled => disabled == null;
}

/// An on and off setting, drawn as a checkbox. With [onOpen] a press of the
/// row opens its page and the left and right keys or a click on the box
/// switch it. A row that is not [switchable] still opens its page.
final class UiSettingCheck extends UiSetting {
  const UiSettingCheck(
    super.id,
    super.label, {
    required this.value,
    required this.onChanged,
    this.defaultValue,
    this.onOpen,
    this.switchable = true,
    this.status = '',
    this.kind = '',
    this.warning,
    super.description,
    super.disabled,
    super.example,
  });

  final bool value, switchable;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onOpen;

  /// A word beside the box, such as Stopped, and the text that the panel
  /// shows under the description in the colour of a disabled row's reason.
  final String status;
  final String? warning;

  /// A faint word before the chevron, such as Program.
  final String kind;

  /// The value that Reset to Defaults sets, or null for a row that it
  /// leaves.
  final bool? defaultValue;
}

/// A setting of a few [values], drawn as segments up to [segmentsUpTo]
/// short values and as a dropdown otherwise. [index] is the value shown.
final class UiSettingChoice extends UiSetting {
  const UiSettingChoice(
    super.id,
    super.label, {
    required this.values,
    required this.index,
    required this.onChanged,
    super.description,
    super.disabled,
    super.example,
    this.valueExample,
    this.valueDisabled,
    this.alwaysDropdown = false,
    this.defaultIndex,
  });

  static const segmentsUpTo = 3;

  /// The index that Reset to Defaults sets, or null for a row that it
  /// leaves.
  final int? defaultIndex;

  /// Draws the values as a dropdown whatever their number and length.
  final bool alwaysDropdown;

  final List<String> values;
  final int index;
  final ValueChanged<int> onChanged;

  /// Builds the panel's example of the value at an index. The panel shows
  /// the set value's, and the focused value's while the dropdown is open,
  /// with that value as its title.
  final Widget Function(BuildContext context, int index)? valueExample;

  /// Gives the reason the value at an index takes no pick, or null for a
  /// value that does. The dropdown shows such a value in the disabled look
  /// and the panel gives the reason while it has the focus.
  final String? Function(int index)? valueDisabled;

  bool valueEnabled(int index) => valueDisabled?.call(index) == null;

  /// The longest value in characters that a segment holds, by the number of
  /// segments.
  static const _segmentChars = [0, 28, 14, 9];

  bool get dropdown =>
      alwaysDropdown ||
      values.length > segmentsUpTo ||
      values.any((v) => v.length > _segmentChars[values.length]);
}

/// An amount from 0 to 1 in steps of [step], drawn as a slider with
/// [text] beside it, or the value as a percentage when null.
final class UiSettingSlider extends UiSetting {
  const UiSettingSlider(
    super.id,
    super.label, {
    required this.value,
    required this.onChanged,
    this.step = 0.1,
    this.text,
    this.defaultValue,
    super.description,
    super.disabled,
    super.example,
  });

  final double value;
  final double step;

  /// The value that Reset to Defaults sets, or null for a row that it
  /// leaves.
  final double? defaultValue;
  final String? text;
  final ValueChanged<double> onChanged;
}

/// A value that steps through choices the screen does not list, drawn as
/// the value between two chevrons, such as a game's toggle in play.
/// [onStep] takes -1 or 1.
final class UiSettingCycle extends UiSetting {
  const UiSettingCycle(
    super.id,
    super.label, {
    required this.value,
    required this.onStep,
    super.description,
    super.disabled,
    super.example,
    this.ownClicks = false,
  });

  final String value;
  final ValueChanged<int> onStep;

  /// The box takes its own clicks on a page whose game receives the
  /// pointer ([UiSettingsPage.external]), for a value that the game has no
  /// hidden arrows of.
  final bool ownClicks;
}

/// A second action of a row, such as Show Log or the deletion of a save,
/// which the panel shows as a button under the row's description. An
/// action that [deletes] runs by Delete, another one by F.
@immutable
final class UiRowAction {
  const UiRowAction(this.label, this.onPressed, {this.deletes = false});

  final String label;
  final VoidCallback onPressed;
  final bool deletes;
}

/// The keys of the second action [i] of [actions]. The actions that delete
/// take Delete and then Shift with Delete, the others F and then G.
List<LogicalKeyboardKey> uiRowActionKeys(List<UiRowAction> actions, int i) {
  final a = actions[i];
  final nth = actions.take(i).where((x) => x.deletes == a.deletes).length;
  return a.deletes
      ? [if (nth > 0) LogicalKeyboardKey.shift, LogicalKeyboardKey.delete]
      : [nth == 0 ? LogicalKeyboardKey.keyF : LogicalKeyboardKey.keyG];
}

/// A row that opens a page or a screen, drawn as a button with [action] as
/// its text, or as a chevron pointing on when [action] is empty. A pad's Y
/// runs the first of its [actions] and X the second. On the keys each
/// action runs by [uiRowActionKeys].
final class UiSettingButton extends UiSetting {
  const UiSettingButton(
    super.id,
    super.label, {
    required this.action,
    required this.onPressed,
    this.plain = false,
    this.actions = const [],
    super.description,
    super.disabled,
    super.example,
  });

  final String action;
  final VoidCallback onPressed;
  final List<UiRowAction> actions;

  /// The row is the button and [action] is its plain value, such as a
  /// save's date.
  final bool plain;
}

/// The device of a [UiInput].
enum UiInputKind { key, mouse, pad }

/// A key of the keyboard by its Flutter key id, a button of the mouse by
/// its Flutter button mask or a button of a pad by its index in the Xbox
/// layout, a trigger as [padLeftTrigger] or [padRightTrigger].
@immutable
final class UiInput {
  const UiInput(this.kind, this.code);
  const UiInput.key(this.code) : kind = UiInputKind.key;
  const UiInput.mouse(this.code) : kind = UiInputKind.mouse;
  const UiInput.pad(this.code) : kind = UiInputKind.pad;

  /// The pad's buttons A, B, X, Y, the bumpers, View, Menu, the stick
  /// presses and the d-pad's four directions take 0 to 13.
  static const padLeftTrigger = 14, padRightTrigger = 15;

  /// The d-pad's left and right as one, for a hint. No binding takes it.
  static const padDpadSides = 16;

  final UiInputKind kind;
  final int code;

  @override
  bool operator ==(Object other) =>
      other is UiInput && other.kind == kind && other.code == code;

  @override
  int get hashCode => Object.hash(kind, code);

  @override
  String toString() => '${kind.name}:$code';
}

/// The answer to a new binding. The panel shows [note], such as the
/// action that gave the input up, and the row [moved] changed with it.
@immutable
final class UiBindResult {
  const UiBindResult(this.note, {this.moved, this.refused = false});

  final String note;
  final String? moved;

  /// The input was not bound, and [note] gives the reason.
  final bool refused;
}

/// An action and the inputs bound to it, one per slot. [pad] slots take a
/// pad's buttons, the others the keys and the mouse's buttons. A press
/// selects the focused slot for its next input, which [onBind] binds. A
/// null input clears the slot.
final class UiSettingBinding extends UiSetting {
  const UiSettingBinding(
    super.id,
    super.label, {
    required this.slots,
    required this.onBind,
    this.pad = false,
    this.keysOnly = false,
    this.defaults,
    this.onReset,
    super.description,
    super.disabled,
    super.example,
  });

  final List<UiInput?> slots;
  final bool pad;

  /// The slots take keys of the keyboard and no mouse button.
  final bool keysOnly;
  final UiBindResult? Function(int slot, UiInput? input) onBind;

  /// The action's own inputs, which [onReset] gives it again.
  final List<UiInput?>? defaults;
  final UiBindResult? Function()? onReset;

  /// The action's inputs differ from its [defaults].
  bool get changed {
    final d = defaults;
    if (d == null || onReset == null) return false;
    if (d.length != slots.length) return true;
    for (var i = 0; i < d.length; i++) {
      if (d[i] != slots[i]) return true;
    }
    return false;
  }
}

/// A row that shows [value] beside its label and takes no change, such as
/// a line of the credits or a package's licence.
final class UiSettingInfo extends UiSetting {
  const UiSettingInfo(
    super.id,
    super.label, {
    this.value = '',
    super.description,
    super.example,
  });

  final String value;
}

/// A heading between the rows of a tab, which takes no focus.
final class UiSettingHeading extends UiSetting {
  const UiSettingHeading(super.id, super.label);

  @override
  bool get enabled => false;
}

/// One tab with its [label] and [rows]. A tab with a [body] shows it in
/// place of the list and the panel, and the body takes the keys itself.
@immutable
class UiSettingsTab {
  const UiSettingsTab(this.id, this.label, this.rows, {this.body});

  final String id;
  final String label;
  final List<UiSetting> rows;
  final WidgetBuilder? body;
}

/// The settings screen: the breadcrumb's [path] from the root (its last
/// part the screen's own name), the [tabs] with the [tab] shown, [onTab]
/// to switch and [onBack] to leave. [home] holds the rows shown while no
/// tab is, such as the game's own settings page of buttons. [focus] is the
/// row that takes the focus when a tab opens, its first enabled row when
/// null. With [external] the game owns the focus and the values:
/// [focus] is the row it selects, the rows take no input of their own and
/// the game receives the pointer and the keys. [marked] is the tab that
/// the tab bar marks when it is not the [tab] whose rows show, such as the
/// tab of a game's page on its way while the rows of the page before stay.
/// [acting] gives the inputs that act on a page whose input the game takes,
/// and the hint line shows only those. Null keeps the hints' own inputs.
@immutable
class UiSettingsPage {
  const UiSettingsPage({
    required this.path,
    required this.tabs,
    required this.tab,
    required this.onTab,
    required this.onBack,
    this.home,
    this.focus,
    this.external = false,
    this.acting,
    this.own = const {},
    this.onOwnFocus,
    this.panel = true,
    this.changes,
    int? marked,
  }) : marked = marked ?? tab;

  final List<String> path;
  final List<UiSettingsTab> tabs;
  final int tab, marked;
  final ValueChanged<int> onTab;
  final VoidCallback onBack;
  final UiSettingsTab? home;
  final String? focus;
  final bool external;
  final UiActingInputs? acting;

  /// The rows of an external page that are the player's. They take the
  /// pointer themselves.
  final Set<String> own;

  /// Receives the id of the player's row under the pointer, and null as the
  /// pointer leaves it.
  final ValueChanged<String?>? onOwnFocus;

  /// Shows the panel of the focused row. A game's page whose own picture
  /// takes the panel's room, such as the controls diagram, has none.
  final bool panel;

  /// The changes since the page opened or since the last Apply. The page
  /// shows Restore and Apply in a bar at the bottom left and asks before it
  /// goes back with changes. Null shows no bar.
  final UiSettingsChanges? changes;

  UiSettingsTab? get shown => tab >= 0 && tab < tabs.length ? tabs[tab] : home;
}

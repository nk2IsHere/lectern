// The settings screen as plain data: the breadcrumb, the tabs, each tab's
// rows and the text and example of the panel beside them. The main menu
// fills it from the seasons' prefs and the player's options, the pause
// menu's mirror from the game's own settings pages.
import 'package:flutter/widgets.dart';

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

/// An on and off setting, drawn as a checkbox.
final class UiSettingCheck extends UiSetting {
  const UiSettingCheck(
    super.id,
    super.label, {
    required this.value,
    required this.onChanged,
    super.description,
    super.disabled,
    super.example,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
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
  });

  static const segmentsUpTo = 3;

  final List<String> values;
  final int index;
  final ValueChanged<int> onChanged;

  /// The longest value in characters that a segment holds, by the number of
  /// segments.
  static const _segmentChars = [0, 28, 14, 9];

  bool get dropdown =>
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
    super.description,
    super.disabled,
    super.example,
  });

  final double value;
  final double step;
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
  });

  final String value;
  final ValueChanged<int> onStep;
}

/// A row that opens a page or a screen, drawn as a button with [action] as
/// its text, or as a chevron pointing on when [action] is empty.
final class UiSettingButton extends UiSetting {
  const UiSettingButton(
    super.id,
    super.label, {
    required this.action,
    required this.onPressed,
    super.description,
    super.disabled,
    super.example,
  });

  final String action;
  final VoidCallback onPressed;
}

/// One tab with its [label] and [rows].
@immutable
class UiSettingsTab {
  const UiSettingsTab(this.id, this.label, this.rows);

  final String id;
  final String label;
  final List<UiSetting> rows;
}

/// The settings screen: the breadcrumb's [path] from the root (its last
/// part the screen's own name), the [tabs] with the [tab] shown, [onTab]
/// to switch and [onBack] to leave. [home] holds the rows shown while no
/// tab is, such as the game's own settings page of buttons. [focus] is the
/// row that takes the focus when a tab opens, its first enabled row when
/// null. [padGlyphs] shows a pad's shoulder buttons at the tab bar's ends,
/// else the keys. With [external] the game owns the focus and the values:
/// [focus] is the row it selects, the rows take no input of their own and
/// the game receives the pointer and the keys.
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
    this.padGlyphs = false,
    this.external = false,
  });

  final List<String> path;
  final List<UiSettingsTab> tabs;
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onBack;
  final UiSettingsTab? home;
  final String? focus;
  final bool padGlyphs, external;

  UiSettingsTab? get shown => tab >= 0 && tab < tabs.length ? tabs[tab] : home;
}

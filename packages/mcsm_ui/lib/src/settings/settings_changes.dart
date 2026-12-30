// The changes of a visit to Settings and the bar of Reset to Defaults,
// Restore and Apply. A change takes effect and is saved at once by the
// row's own callback. Restore sets back each value from before its first
// change since Settings opened or since the last Apply. Apply keeps the
// changes. Leaving Settings with changes asks with the game's popup
// [LOCAL S1 and S2 Menu_Options.lua Options_ExitSettings].
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_theme.dart';
import 'settings_controls.dart';
import 'settings_data.dart';
import 'settings_hints.dart';

/// A value outside the rows that Restore puts back as a whole, such as
/// the key bindings. [capture] copies it, [put] sets a copy back and
/// [reset] sets its defaults. The rows whose ids [owns] takes change it.
@immutable
final class UiKeptValue {
  const UiKeptValue(
    this.id,
    this.label, {
    required this.owns,
    required this.capture,
    required this.put,
    this.reset,
  });

  final String id, label;
  final bool Function(String id) owns;
  final Object Function() capture;
  final void Function(Object value) put;
  final VoidCallback? reset;
}

final class _Change {
  _Change(this.label, this.first, this.shown, this.put);

  final String label;
  final Object first;
  final String shown;
  final void Function(Object value) put;
  String now = '';
}

/// The changes since Settings opened or since the last Apply, by row. A
/// host keeps one for each visit to Settings and builds its tabs through
/// [track].
final class UiSettingsChanges extends ChangeNotifier {
  UiSettingsChanges({
    this.header = 'Apply Changes',
    this.message = 'You have changed your settings. Save these changes?',
    this.applyLabel = 'Apply',
    this.restoreLabel = 'Restore',
  });

  /// The texts of the popup that asks before Settings closes with changes.
  String header, message, applyLabel, restoreLabel;

  final _changes = <String, _Change>{};

  /// The number of changed settings.
  int get count => _changes.length;

  /// A line for each change, such as "Subtitle Size: Medium to Large".
  List<String> get lines => [
    for (final c in _changes.values)
      c.now.isEmpty || c.now == c.shown
          ? '${c.label}: changed'
          : '${c.label}: ${c.shown} to ${c.now}',
  ];

  /// Keeps the changes. The values are saved already.
  void apply() {
    if (_changes.isEmpty) return;
    _changes.clear();
    notifyListeners();
  }

  /// Sets each changed value back to its value before its first change.
  void restore() {
    if (_changes.isEmpty) return;
    final all = _changes.values.toList();
    _changes.clear();
    for (final c in all) {
      c.put(c.first);
    }
    notifyListeners();
  }

  /// Drops the changes of [row] of the tab [tab], or of the whole tab, such
  /// as those of a thing that the player removed.
  void forget(String tab, [String? row]) {
    final before = _changes.length;
    _changes.removeWhere(
      (k, _) => row == null ? k.startsWith('$tab/') : k == '$tab/$row',
    );
    if (_changes.length != before) notifyListeners();
  }

  void _note(
    String key,
    String label,
    Object before,
    String shown,
    void Function(Object) put,
  ) {
    if (_changes.containsKey(key)) return;
    _changes[key] = _Change(label, before, shown, put);
    notifyListeners();
  }

  void _settle(String key, Object after) {
    final c = _changes[key];
    if (c == null || !_same(c.first, after)) return;
    _changes.remove(key);
    notifyListeners();
  }

  static bool _same(Object a, Object b) =>
      a is double && b is double ? (a - b).abs() < 1e-6 : a == b;

  /// [tab] with each row's change noted before it runs and a last row,
  /// Reset to Defaults, over the rows that have defaults and the [kept]
  /// values.
  UiSettingsTab track(UiSettingsTab tab, {List<UiKeptValue> kept = const []}) {
    final rows = [for (final r in tab.rows) _wrap(tab.id, r, kept)];
    for (final r in rows) {
      _changes['${tab.id}/${r.id}']?.now = _shownOf(r);
    }
    final resets = [
      for (final r in rows) ?_resetOf(r),
      for (final k in kept)
        if (k.reset case final f?)
          () {
            _keep(k);
            f();
          },
    ];
    final any = rows.any(_hasDefault);
    return UiSettingsTab(tab.id, tab.label, [
      ...rows,
      if (any || kept.any((k) => k.reset != null))
        UiSettingButton(
          uiResetRowId,
          'Reset to Defaults',
          action: 'Reset',
          onPressed: () {
            for (final f in resets) {
              f();
            }
          },
          disabled: resets.isEmpty
              ? 'Every setting here has its default.'
              : null,
          description:
              'Sets every setting of ${tab.label} to its default. Restore '
              'puts them back as they were.',
        ),
    ], body: tab.body);
  }

  static bool _hasDefault(UiSetting r) => switch (r) {
    UiSettingCheck(:final defaultValue) => defaultValue != null,
    UiSettingChoice(:final defaultIndex) => defaultIndex != null,
    UiSettingSlider(:final defaultValue) => defaultValue != null,
    _ => false,
  };

  void _keep(UiKeptValue k) =>
      _note('kept/${k.id}', k.label, k.capture(), '', k.put);

  static String _shownOf(UiSetting r) => switch (r) {
    UiSettingCheck(:final value) => value ? 'On' : 'Off',
    UiSettingChoice(:final values, :final index) =>
      index >= 0 && index < values.length ? values[index] : '',
    UiSettingSlider(:final value, :final text) =>
      text ?? '${(value * 100).round()} %',
    UiSettingCycle(:final value) => value,
    _ => '',
  };

  /// The change that sets [r] to its default, or null for a row without
  /// one or at its default.
  static VoidCallback? _resetOf(UiSetting r) => switch (r) {
    UiSettingCheck(:final defaultValue?, :final value, :final onChanged)
        when r.enabled && value != defaultValue =>
      () => onChanged(defaultValue),
    UiSettingChoice(:final defaultIndex?, :final index, :final onChanged)
        when r.enabled && index != defaultIndex =>
      () => onChanged(defaultIndex),
    UiSettingSlider(:final defaultValue?, :final value, :final onChanged)
        when r.enabled && !_same(value, defaultValue) =>
      () => onChanged(defaultValue),
    _ => null,
  };

  UiSetting _wrap(String tab, UiSetting r, List<UiKeptValue> kept) {
    final key = '$tab/${r.id}';
    final shown = _shownOf(r);
    void before(Object first, void Function(Object) put) =>
        _note(key, r.label, first, shown, put);
    for (final k in kept) {
      if (k.owns(r.id)) return _wrapKept(r, k);
    }
    return switch (r) {
      UiSettingCheck() => UiSettingCheck(
        r.id,
        r.label,
        value: r.value,
        defaultValue: r.defaultValue,
        onOpen: r.onOpen,
        switchable: r.switchable,
        status: r.status,
        kind: r.kind,
        warning: r.warning,
        onChanged: (v) {
          before(r.value, (x) => r.onChanged(x as bool));
          r.onChanged(v);
          _settle(key, v);
        },
        description: r.description,
        disabled: r.disabled,
        example: r.example,
      ),
      UiSettingChoice() => UiSettingChoice(
        r.id,
        r.label,
        values: r.values,
        index: r.index,
        defaultIndex: r.defaultIndex,
        onChanged: (i) {
          before(r.index, (x) => r.onChanged(x as int));
          r.onChanged(i);
          _settle(key, i);
        },
        description: r.description,
        disabled: r.disabled,
        example: r.example,
        valueExample: r.valueExample,
        valueDisabled: r.valueDisabled,
        alwaysDropdown: r.alwaysDropdown,
      ),
      UiSettingSlider() => UiSettingSlider(
        r.id,
        r.label,
        value: r.value,
        step: r.step,
        text: r.text,
        defaultValue: r.defaultValue,
        onChanged: (v) {
          before(r.value, (x) => r.onChanged(x as double));
          r.onChanged(v);
          _settle(key, v);
        },
        description: r.description,
        disabled: r.disabled,
        example: r.example,
      ),
      _ => r,
    };
  }

  /// [r], one of the rows that change [k], with [k] kept before its first
  /// change.
  UiSetting _wrapKept(UiSetting r, UiKeptValue k) => switch (r) {
    UiSettingBinding() => UiSettingBinding(
      r.id,
      r.label,
      slots: r.slots,
      pad: r.pad,
      keysOnly: r.keysOnly,
      defaults: r.defaults,
      onBind: (slot, input) {
        _keep(k);
        return r.onBind(slot, input);
      },
      onReset: r.onReset == null
          ? null
          : () {
              _keep(k);
              return r.onReset!();
            },
      description: r.description,
      disabled: r.disabled,
      example: r.example,
    ),
    UiSettingButton() => UiSettingButton(
      r.id,
      r.label,
      action: r.action,
      plain: r.plain,
      actions: r.actions,
      onPressed: () {
        _keep(k);
        r.onPressed();
      },
      description: r.description,
      disabled: r.disabled,
      example: r.example,
    ),
    _ => r,
  };
}

/// The id of the last row of a tracked tab, Reset to Defaults.
const uiResetRowId = '_reset';

/// The ids of the bar's buttons in the screen's focus.
abstract final class UiSettingsBarIds {
  static const restore = '_bar/restore', apply = '_bar/apply';
  static const all = [restore, apply];
}

/// The bar of Settings at the bottom left, level with the hint line, with
/// Restore and Apply. [nodeOf] gives each button's focus node.
class UiSettingsBar extends StatelessWidget {
  const UiSettingsBar({
    super.key,
    required this.changes,
    required this.nodeOf,
    required this.onFocus,
    required this.onDone,
  });

  final UiSettingsChanges changes;
  final FocusNode Function(String id) nodeOf;
  final ValueChanged<String> onFocus;

  /// Called after Restore or Apply, which leave nothing to restore.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final some = changes.count > 0;
    Widget button(String id, String label, VoidCallback onPressed) => UiControl(
      focusNode: nodeOf(id),
      enabled: some,
      onPressed: some
          ? () {
              onPressed();
              onDone();
            }
          : null,
      onSelected: () => onFocus(id),
      stateBuilder: (context, selected, pressed) => UiStoneButton(
        label: label,
        hover: selected,
        pressed: pressed,
        enabled: some,
        width: null,
      ),
    );
    return UiAt(
      left: UiSpace.margin,
      bottom: UiHintLine.bottom - (UiMetrics.control - UiHintGlyph.height) / 2,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(
            UiSettingsBarIds.restore,
            changes.restoreLabel,
            changes.restore,
          ),
          SizedBox(width: UiSpace.medium * px),
          button(UiSettingsBarIds.apply, changes.applyLabel, changes.apply),
        ],
      ),
    );
  }
}

/// The panel's row for the bar's button [id], with the changes listed.
UiSetting uiSettingsBarRow(String id, UiSettingsChanges changes) {
  final list = changes.lines.join('\n');
  final more = list.isEmpty ? '' : '\n\n$list';
  return id == UiSettingsBarIds.restore
      ? UiSettingButton(
          id,
          changes.restoreLabel,
          action: '',
          onPressed: () {},
          description:
              'Puts the changed settings back as they were before you changed '
              'them.$more',
        )
      : UiSettingButton(
          id,
          changes.applyLabel,
          action: '',
          onPressed: () {},
          description:
              'Keeps the settings that you changed. Restore puts them back as '
              'they were.$more',
        );
}

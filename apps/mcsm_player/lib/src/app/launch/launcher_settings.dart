// The launcher's own settings (not the game's prefs): kept as JSON in the
// data folder across launches.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_ui/mcsm_ui.dart' show UiPadStyle;

import 'args.dart' show InputDevice;

class LauncherSettings {
  LauncherSettings(this.path);
  final String path;

  Map<String, Object?> _read() {
    try {
      final v = jsonDecode(File(path).readAsStringSync());
      return v is Map<String, Object?> ? v : {};
    } on Object {
      return {};
    }
  }

  void _write(String key, Object? value) {
    final m = _read()..[key] = value;
    try {
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(m));
    } on Object {
      // A read-only data folder: the choice lasts this launch only.
    }
  }

  /// The Input device (Auto when never chosen).
  InputDevice get inputDevice => InputDevice.fromJson(_read()['input']);
  set inputDevice(InputDevice d) => _write('input', d.toJson());

  /// The style of a pad's glyphs that the player chose, null for the pad in
  /// use.
  UiPadStyle? get prompts =>
      UiPadStyle.values.where((s) => s.name == _read()['prompts']).firstOrNull;
  set prompts(UiPadStyle? s) => _write('prompts', s?.name);

  /// The graphics options: S2's render settings by the game's pref names
  /// (none chosen: each follows the render size).
  Map<String, String> get renderPrefs => {
    for (final MapEntry(:key, :value)
        in ((_read()['renderPrefs'] as Map?) ?? const {}).entries)
      '$key': '$value',
  };
  set renderPrefs(Map<String, String> p) => _write('renderPrefs', p);

  /// The player's remapping as `InputBindings.toJson` gives it, null when
  /// never changed.
  Object? get bindings => _read()['bindings'];
  set bindings(Object? b) => _write('bindings', b);
}

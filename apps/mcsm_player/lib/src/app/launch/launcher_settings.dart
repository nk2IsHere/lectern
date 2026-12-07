// The launcher's own settings (not the game's prefs): kept as JSON in the
// data folder across launches.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_ui/mcsm_ui.dart' show UiActiveInput, UiPadStyle;

import '../platform/bindings.dart' show InputBindings;
import 'args.dart' show InputDevice;

/// Shows the launcher's Button Prompts and bindings in the prompts of a run
/// that keeps the game's inputs (a capture or a replay) when
/// MCSM_PROMPT_BINDINGS is `launcher`, for a look at the prompts' pictures.
/// Returns whether it did.
bool showLauncherPrompts(LauncherSettings s) {
  if (Platform.environment['MCSM_PROMPT_BINDINGS'] != 'launcher') return false;
  UiActiveInput.prompts = s.prompts;
  UiActiveInput.bound.value = InputBindings.fromJson(s.bindings).shown;
  return true;
}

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
    final m = _read();
    value == null ? m.remove(key) : m[key] = value;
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

  /// The look of the main menu that the player chose, `s2` or `s1`, null
  /// when never chosen.
  Object? get menuLook => _read()['menuLook'];
  set menuLook(Object? l) => _write('menuLook', l);

  /// The audio output that the player chose as `AudioOutputChoice.toJson`
  /// gives it, null when never chosen.
  Object? get audioOutput => _read()['audioOutput'];
  set audioOutput(Object? o) => _write('audioOutput', o);

  /// The window mode that the player chose, `windowed`, `borderless` or
  /// `fullscreen`, null when never chosen.
  Object? get windowMode => _read()['windowMode'];
  set windowMode(Object? m) => _write('windowMode', m);

  /// The game's volume prefs set in the setup, by pref key, until the main
  /// menu writes them into the seasons' prefs. Empty when none waits.
  Map<String, double> get volumes => {
    for (final MapEntry(:key, :value)
        in ((_read()['volumes'] as Map?) ?? const {}).entries)
      if (value is num) '$key': value.toDouble(),
  };
  set volumes(Map<String, double> v) => _write('volumes', v.isEmpty ? null : v);

  /// The window's last place and size in windowed mode as
  /// `[left, top, width, height]` in logical pixels, null before the first.
  Object? get windowBounds => _read()['windowBounds'];
  set windowBounds(Object? b) => _write('windowBounds', b);
}

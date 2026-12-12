// The window mode's row of Settings, Display and the game's own Windowed
// pref that follows it. Both seasons' Options pages show that pref as
// their Windowed toggle on a PC [LOCAL S1 and S2 Menu_Options.lua].
import 'dart:async';
import 'dart:io';

import 'package:mcsm_ui/mcsm_ui.dart';

import '../platform/window_mode.dart';

/// The game's pref of the window, true for a framed window. S2's
/// `project_gamewindow.prop` sets it to true [LOCAL].
const windowedPref = 'Windowed';

/// Returns the row of Settings, Display that picks the window mode of
/// [modes]. The shortcut that the description gives is the OS's own.
UiSettingChoice windowModeRow(WindowModes modes) => UiSettingChoice(
  'windowMode',
  'Window Mode',
  values: [for (final m in WindowMode.values) m.label],
  index: WindowMode.values.indexOf(modes.mode),
  defaultIndex: WindowMode.values.indexOf(WindowMode.windowed),
  onChanged: (i) => unawaited(modes.set(WindowMode.values[i])),
  description: windowModeDescription(),
  disabled: modes.active
      ? null
      : 'This run keeps its window as it started. It is a test run that '
            'nobody watches.',
);

/// The description of the row on [os], this OS by default.
String windowModeDescription({String? os}) =>
    'Windowed is a window that you can move and resize, and it opens where '
    'you left it. ${switch (os ?? Platform.operatingSystem) {
      'macos' => 'Borderless fills the screen without a title bar and hides '
          'the menu bar and the Dock. Fullscreen is the full screen of '
          'macOS in a space of its own, which Control-Command-F also '
          'switches.',
      'windows' => 'Borderless fills the monitor with a window without a '
          'frame. Fullscreen is the full screen of Windows. Alt+Enter '
          'switches between Windowed and the last of the other two.',
      _ => 'Borderless fills the screen without a title bar and leaves the '
          'top bar of the desktop in view. Fullscreen is the full screen of '
          'the desktop. Alt+Enter switches between Windowed and the last of '
          'the other two.',
    }} Windowed by default.';

/// Sets the game's [windowedPref] in the stores through [setPref] when
/// [pref], its value there, disagrees with the mode of [modes].
void syncWindowedPref(
  WindowModes modes,
  Object? pref,
  void Function(String key, Object value) setPref,
) {
  if (!modes.active) return;
  final windowed = modes.mode == WindowMode.windowed;
  if (pref != windowed) setPref(windowedPref, windowed);
}

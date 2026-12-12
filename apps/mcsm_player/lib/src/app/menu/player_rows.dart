// The player's own options as settings rows, which the main menu's Settings
// and the game's settings pages in play both show. The declarations
// (settings_rows.yml of the base and the mods) put a row on a game's page by
// the id of its option here. A row of either place reads and sets the option
// through the same player's options, so a change in one shows in the other.
import 'package:mcsm_ui/mcsm_ui.dart';

import '../platform/mouse_sensitivity.dart';
import '../platform/ui_msaa.dart';

/// The rows of the player's options by their ids, built over the player's
/// options that they read and set.
final Map<String, UiSetting Function(UiOptions o)> playerOptionRows = {
  'mouseSensitivity': mouseSensitivityRow,
  'uiMsaa': uiMsaaRow,
};

/// The player's mouse sensitivity for the camera and the reticle in play.
UiSettingSlider mouseSensitivityRow(UiOptions o) {
  final p = mouseSensitivityOf(o.prefs);
  return UiSettingSlider(
    'mouseSensitivity',
    'Mouse Sensitivity',
    value: mouseSensitivityShare(p),
    step: mouseSensitivityStep,
    text: '$p %',
    defaultValue: mouseSensitivityShare(100),
    onChanged: (x) {
      final v = mouseSensitivityValue(x);
      o.setPref(mouseSensitivityKey, v == '100' ? null : v);
    },
    description:
        'The speed of the mouse as it turns the camera or moves the reticle '
        'in play, in percent of the game\'s own. The default is 100 %, the '
        'middle of the slider. The pointer in the menus keeps its speed.',
  );
}

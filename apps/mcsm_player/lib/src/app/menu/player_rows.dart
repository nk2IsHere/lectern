// The player's own options as settings rows, which Settings shows in the
// main menu and in play.
import 'package:mcsm_ui/mcsm_ui.dart';

import '../platform/mouse_sensitivity.dart';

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

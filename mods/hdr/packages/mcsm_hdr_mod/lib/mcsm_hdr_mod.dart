/// The HDR mod: the game's picture on a display of a high dynamic range. It
/// registers the output pass with the renderer's FrameOutputs and its rows
/// and setup page with the player's UiSettingsExtensions.
library;

import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'src/hdr_display.dart';
import 'src/hdr_settings.dart';

export 'src/exr.dart';
export 'src/hdr_curve.dart';
export 'src/hdr_display.dart';
export 'src/hdr_pattern.dart' show patternRect;
export 'src/hdr_settings.dart';

/// Registers the mod in the UI isolate. The game folder turns it on with its
/// pointer `hdr.yml`.
void registerHdrMod() {
  final display = HdrDisplay();
  if (!display.enabled) return;
  FrameOutputs.register(display);
  UiSettingsExtensions.register(HdrSettings(display));
}

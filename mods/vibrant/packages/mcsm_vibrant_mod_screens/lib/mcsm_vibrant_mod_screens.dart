/// The vibrant mod's rows in the player's Graphics tab.
/// [registerVibrantScreens] registers them and the asset folder of the look's
/// programs in the UI isolate.
library;

import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'src/vibrant_settings.dart';

export 'src/editor/field_rows.dart';
export 'src/editor/look_editor.dart';
export 'src/editor/look_edits.dart';
export 'src/editor/look_fields.dart';
export 'src/editor/look_topics.dart';
export 'src/editor/quick_rows.dart';
export 'src/vibrant_settings.dart';

/// The asset folder of the look's programs, the entry `vibrant` of the
/// player's prismarine.yaml.
const vibrantOutput = 'vibrant_generated';

/// Registers the screens when the game folder points to the mod. The
/// programs load with the app's own, which the first renderer loads. Call it
/// before that.
void registerVibrantScreens() {
  if (vibrantFolder() == null) return;
  if (!FramePrograms.outputs.contains(vibrantOutput)) {
    FramePrograms.outputs.add(vibrantOutput);
  }
  UiSettingsExtensions.register(VibrantSettings());
}

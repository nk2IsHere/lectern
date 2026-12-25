/// The vibrant mod's look. [registerVibrantMod] registers it with the looks
/// of the calling isolate. The shaders in `shaders/` are an entry of the
/// player's prismarine.yaml.
library;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'src/vibrant_look.dart';

export 'src/bounce_boxes.g.dart';
export 'src/bounce_grid.dart';
export 'src/bounce_store.dart';
export 'src/bounce_values.dart';
export 'src/bounce_volume.dart';
export 'src/fog_values.dart';
export 'src/look_layers.dart';
export 'src/look_shots.dart';
export 'src/look_times.dart';
export 'src/material_table.dart';
export 'src/sky_values.dart';
export 'src/vibrant_air.dart';
export 'src/vibrant_bounce.dart';
export 'src/vibrant_fog.dart';
export 'src/vibrant_look.dart';
export 'src/vibrant_presets.dart';
export 'src/vibrant_sky.dart';
export 'src/vibrant_states.dart';
export 'src/vibrant_values.dart';
export 'src/vibrant_weather.dart';
export 'src/weather_values.dart';

/// The mod's folder, or null when the game folder does not point to it with
/// its `vibrant.yml`.
String? vibrantFolder() =>
    SliceOverlays.pointedFolder('${gameDir()}/vibrant.yml');

/// The file of the values that the look's editor changed, in the player's data
/// folder.
String vibrantEditsFile() => mcsmPath('vibrant/edits.yml');

/// Registers the look in this isolate when the game folder points to the mod.
void registerVibrantMod() {
  if (vibrantFolder() case final folder?) {
    FrameLooks.register(VibrantLook('$folder/look', edits: vibrantEditsFile()));
  }
}

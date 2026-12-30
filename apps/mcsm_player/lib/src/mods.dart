// The build-time mods of the player. Their Dart is compiled into the app.
// Each isolate that makes sessions or views of the game registers their
// extensions (docs/areas/runtime.md "Extensions").
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_combat_mod_screens/mcsm_combat_mod_screens.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreenErrors;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:mcsm_vibrant_mod_screens/mcsm_vibrant_mod_screens.dart';

import 'app/mods/programs/mod_programs.dart';

/// Registers the game extensions of the build-time mods in this isolate.
/// With [screens] it also registers their screens with the UI layer, their
/// settings and their output pass, which the UI isolate needs, and keeps
/// error widgets out of the screens of the player's mods.
void registerBuildMods({bool screens = false}) {
  registerUiMod();
  registerCombatMod();
  registerVibrantMod();
  if (screens) {
    registerUiModScreens();
    registerCombatModScreens();
    if (vibrantFolder() case final folder?) {
      ModPrograms.registerInside(
        vibrantId,
        VibrantPlayer.new,
        folder: folder,
        log: debugPrint,
      );
    }
    registerVibrantScreens();
    ModScreenErrors.install();
  }
}

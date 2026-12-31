// The build-time mods of the player. Their Dart is compiled into the app.
// Each isolate that makes sessions or views of the game registers their
// extensions (docs/areas/runtime.md "Extensions").
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show mcsmRoot;
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreenErrors;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:mcsm_vibrant_mod_screens/mcsm_vibrant_mod_screens.dart';

import 'app/mods/programs/mod_programs.dart';
import 'app/mods/programs/running_mods.dart';

/// Registers the game extensions of the build-time mods in this isolate.
/// With [screens] it also registers their screens with the UI layer, their
/// settings and their output pass, which the UI isolate needs, and keeps
/// error widgets out of the screens of the player's mods. The mods in [running]
/// are programs of their own and take the place of the ones inside Lectern.
void registerBuildMods({
  bool screens = false,
  Iterable<RunningMod> running = const [],
}) {
  final programs = {for (final m in running) m.id};
  registerUiMod();
  if (!programs.contains(combatMod)) registerCombatMod();
  if (!programs.contains(vibrantId)) registerVibrantMod();
  for (final m in running) {
    m
      ..registerLook()
      ..registerGame();
  }
  if (screens) {
    registerUiModScreens();
    if (!programs.contains(combatMod)) {
      ModPrograms.registerInside(
        combatMod,
        FightPlayer.new,
        folder: '${mcsmRoot() ?? ''}/mods/$combatMod',
        log: debugPrint,
        game: registerCombatMod,
      );
    }
    if (vibrantFolder() case final folder? when !programs.contains(vibrantId)) {
      ModPrograms.registerInside(
        vibrantId,
        VibrantPlayer.new,
        folder: folder,
        log: debugPrint,
      );
    }
    registerVibrantScreens(asProgram: programs.contains(vibrantId));
    ModScreenErrors.install();
  }
}

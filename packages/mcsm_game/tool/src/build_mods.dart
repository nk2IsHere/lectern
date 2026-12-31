// The build-time mods that the tools register, as the player registers
// them. A tool that makes sessions of a game folder with a mod runs the mod's
// code only when it registers the mod.
import 'dart:io';

import 'package:combat_program/combat.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

/// Registers the extensions of the build-time mods in this isolate. The tools
/// run without the mods of a player. `MCSM_PLAYER_MODS=<folder>` runs them
/// with the mods that are on in that mods folder.
void registerBuildMods() {
  if (Platform.environment['MCSM_PLAYER_MODS'] case final dir?) {
    PlayerMods.root = dir;
  }
  registerUiMod();
  GameExtensions.replace(GameProgram.ofCode(combatMod, CombatPart.new));
  registerVibrantMod();
}

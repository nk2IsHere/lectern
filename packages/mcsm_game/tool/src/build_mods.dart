// The build-time mods that the tools register, as the player registers
// them. A tool that makes sessions of a game folder with a mod runs the mod's
// code only when it registers the mod.
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';

/// Registers the extensions of the build-time mods in this isolate.
void registerBuildMods() => registerUiMod();

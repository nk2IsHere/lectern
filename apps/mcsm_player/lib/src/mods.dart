// The UI mod, whose Dart is compiled into the app, and the mods that run as
// programs of their own. Each isolate that makes sessions or views of the game
// registers their extensions (docs/areas/runtime.md "Extensions").
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreenErrors;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';

import 'app/mods/programs/running_mods.dart';

/// Registers the game extensions of the UI mod and of the programs [running] in
/// this isolate. With [screens] it also registers the UI mod's screens with the
/// UI layer, which the UI isolate needs, and keeps error widgets out of the
/// screens of the player's mods.
void registerBuildMods({
  bool screens = false,
  Iterable<RunningMod> running = const [],
}) {
  registerUiMod();
  for (final m in running) {
    m
      ..registerLook()
      ..registerGame();
  }
  if (screens) {
    registerUiModScreens();
    ModScreenErrors.install();
  }
}

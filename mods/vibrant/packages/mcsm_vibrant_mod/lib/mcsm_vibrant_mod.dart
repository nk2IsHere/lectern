/// Vibrant Visuals inside a program of Lectern, for its tools and tests.
/// [registerVibrantMod] registers the look with the looks of the calling isolate.
library;

import 'package:lectern_mod/look.dart' show ModFolders;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:vibrant_program/vibrant.dart';

export 'package:vibrant_program/vibrant.dart';

/// The mod's folder, or null when the game folder does not point to it with
/// its `vibrant.yml`.
String? vibrantFolder() =>
    SliceOverlays.pointedFolder('${gameDir()}/vibrant.yml');

/// The file of the values that the look's editor changed, in the player's data
/// folder.
String vibrantEditsFile() => mcsmPath('vibrant/edits.yml');

/// The look with the files of the mod in [mod]. The player's edits are in [data]
/// and the kept cells in [cache], by default in the data folder.
ProgramLook vibrantLook(String mod, {String? data, String? cache}) =>
    ProgramLook(
      vibrantId,
      join: directLook(Vibrant.new),
      folders: ModFolders(
        own: mod,
        data: data ?? mcsmPath('vibrant'),
        cache: cache ?? mcsmPath('cache'),
      ),
    );

/// Registers the look in this isolate when the game folder points to the mod.
void registerVibrantMod() {
  if (vibrantFolder() case final folder?) {
    FrameLooks.register(vibrantLook(folder));
  }
}

// The mods that run as programs of their own, as the other isolates of a session
// get them.
import 'dart:convert';
import 'dart:io';

import 'package:lectern_mod/look_host.dart' show ModFolders, lookPart;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_programs/host.dart' show ProgramHandle;

/// A mod whose program runs. An isolate can receive it and make parts of it.
final class RunningMod {
  RunningMod(this.id, this.handle, this.folders)
    : _stages = _stagesOf(folders.own);

  final String id;
  final ProgramHandle handle;
  final ModFolders folders;

  /// The stages of the mod's own shaders.
  final Set<String> _stages;

  static Set<String> _stagesOf(String folder) {
    final records = File('$folder/shaders/records.json');
    return records.existsSync()
        ? {...(jsonDecode(records.readAsStringSync()) as Map).keys.cast()}
        : const {};
  }

  /// Registers the look of the mod with the looks of this isolate, when it has
  /// one.
  void registerLook() {
    if (!handle.parts.contains(lookPart)) return;
    FrameLooks.register(
      ProgramLook(
        id,
        join: programLook(handle),
        folders: folders,
        // FramePrograms has them with the mod's id in front.
        program: (stage) => _stages.contains(stage) ? '$id:$stage' : stage,
      ),
    );
  }
}

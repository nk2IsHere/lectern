// The mods that run as programs of their own, as the other isolates of a session
// get them.
import 'dart:convert';
import 'dart:io';

import 'package:lectern_mod/host.dart' show gamePart, playerPart;
import 'package:lectern_mod/look.dart' show Look;
import 'package:lectern_mod/look_host.dart' show ModFolders, lookPart;
import 'package:mcsm_game/mcsm_game.dart'
    show GameExtensions, GameProgram, GameSession, programGame;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:prismarine_programs/host.dart' show ProgramHandle;

/// A mod whose program runs. An isolate can receive it and make parts of it.
final class RunningMod {
  /// A call of the look that takes longer than [lookLimit] milliseconds ends the
  /// mod, 0 for never.
  RunningMod(
    this.id,
    ProgramHandle this.handle,
    this.folders, {
    int lookLimit = 250,
  }) : hasPlayer = handle.parts.contains(playerPart),
       _look = handle.parts.contains(lookPart)
           ? programLook(handle, limit: lookLimit)
           : null,
       _stages = _stagesOf(folders.own);

  /// A mod with [look] alone whose code is in Lectern, for tests.
  RunningMod.inside(this.id, this.folders, {required Look Function() look})
    : handle = null,
      hasPlayer = false,
      _look = directLook(look),
      _stages = _stagesOf(folders.own);

  final String id;

  /// The program, or null for a mod whose code is in Lectern.
  final ProgramHandle? handle;
  final ModFolders folders;

  /// Whether the mod has a part beside the game, which has its settings.
  final bool hasPlayer;
  final JoinLook? _look;

  /// The stages of the mod's own shaders.
  final Set<String> _stages;

  static Set<String> _stagesOf(String folder) {
    final records = File('$folder/shaders/records.json');
    return records.existsSync()
        ? {...(jsonDecode(records.readAsStringSync()) as Map).keys.cast()}
        : const {};
  }

  /// Whether the mod has a look that draws as long as the mod runs, as it has no
  /// settings to choose it.
  bool get hasLookAlone =>
      _look != null && !hasPlayer && !(handle?.isEnded ?? false);

  /// Whether the mod has a part of the game.
  bool get hasGame => handle?.parts.contains(gamePart) ?? false;

  /// Registers the mod's part of the game with the games of this isolate, when it
  /// has one. It takes part in the next game, while the mod is on.
  void registerGame() {
    if (!hasGame) return;
    GameExtensions.replace(
      GameProgram(
        id,
        join: programGame(handle!),
        applies: _isOn,
        hasScreen: hasPlayer,
        folders: folders,
      ),
    );
  }

  bool _isOn(GameSession session) =>
      PlayerMods.active(session.slice.root).any((m) => m.id == id);

  /// Registers the look of the mod with the looks of this isolate, when it has
  /// one.
  void registerLook() {
    if (_look case final join?) {
      FrameLooks.register(
        ProgramLook(
          id,
          join: join,
          folders: folders,
          // FramePrograms has them with the mod's id in front.
          program: (stage) => _stages.contains(stage) ? '$id:$stage' : stage,
        ),
      );
    }
  }
}

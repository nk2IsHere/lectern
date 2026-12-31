// The mod in Lectern's own isolate, for as long as its code is in Lectern.
import 'package:combat_program/combat.dart';
import 'package:lectern_mod/host.dart' show ModFolders;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// Registers the mod with the games of this isolate. [part] makes its part of a
/// game.
void registerCombatMod({CombatPart Function() part = CombatPart.new}) =>
    GameExtensions.replace(
      GameProgram(
        combatMod,
        join: directGame(part),
        applies: _isOn,
        hasScreen: true,
        folders: ModFolders(
          own: '${mcsmRoot() ?? ''}/mods/$combatMod',
          data: mcsmPath(combatMod),
          cache: mcsmPath('cache'),
        ),
      ),
    );

/// Whether the player has the mod on.
bool _isOn(GameSession session) =>
    PlayerMods.active(session.slice.root)
        .any((m) => m.shipped && m.id == combatMod);

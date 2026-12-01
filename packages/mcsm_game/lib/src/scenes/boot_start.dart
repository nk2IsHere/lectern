// How a run boots from its start (save/load spec R2–R3), shared by the
// player, its snapshot shadow and the headless tools.
import '../input/drive_script.dart';
import '../session/session.dart';
import '../walk/idle_pins.dart';

/// Boots [g] as a run's start says (spec R2–R3): `continue` (the store's
/// latest checkpoint, or its `save`), `episode` (a new game; `choices`
/// for a later episode, replaced by the set the game read), `debug` (a
/// shipped debug menu button: `script`, `command`), `menu` (the season's
/// own main menu with its key art) or the slice seed;
/// then its `lua`, if any, on the main state; its `idlePins` set the
/// oracle's idle phases into the run, its `drive` the steps a comparison
/// takes, `mainMenu` ends the slice where the game returns to its main
/// menu ([GameSession.endAtMainMenu]), `slot` plays in that save slot
/// ([GameSession.bootSlot]) and an `episode`'s `jesse` is the new
/// playthrough's Player Choice ([GameSession.bootEpisode]).
void bootStart(GameSession g, Map<String, Object?> start) {
  // A comparison run's oracle idle phases (walk/idle_pins.dart).
  if (start['idlePins'] case final Object pins) {
    g.idlePins = IdlePins.fromJson(pins)..attach(g);
  }
  // A comparison run's clock seed for every RandomSeed(0), as the oracle's.
  if (start['pinnedSeed'] case final int seed) g.pinnedSeed = seed;
  // A comparison run's drive script (input/drive_script.dart).
  if (start['drive'] case final Object steps) {
    g.drive = DriveScript.fromJson(steps);
  }
  // A run of the game-wide main menu ends where the game returns to its
  // own main menu.
  if (start['mainMenu'] == true) g.endAtMainMenu = true;
  // A playthrough of the main menu: the save slot the game plays in.
  if (start['slot'] case final String slot) g.bootSlot = slot;
  final set = g.bootEpisodeSet;
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'menu':
      g.bootMainMenu(set);
    case 'episode':
      // A later episode reads the earlier ones' choices (`choices`: random,
      // A, B or save); the start records what the game read, so a replay
      // takes the same set.
      final asked = start['choices'] as String? ?? 'random';
      final used = g.bootEpisode(
        set,
        choices: asked,
        jesse: (start['jesse'] as num?)?.toInt(),
      );
      if (used != null) {
        start['choicesAsked'] ??= asked;
        start['choices'] = used;
      }
    default:
      g.boot();
  }
  // A verification run's setup on the main state after the boot (the
  // oracle comparisons' fixed idles, tool/debug_run.dart).
  if (start['lua'] case final String code) g.runMain(code);
}

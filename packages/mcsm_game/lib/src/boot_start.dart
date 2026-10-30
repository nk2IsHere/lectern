// How a run boots from its start (save/load spec R2–R3), shared by the
// player, its snapshot shadow and the headless tools.
import 'session.dart';

/// Boots [g] as a run's start says (spec R2–R3): `continue` (the store's
/// latest checkpoint, or its `save`), `episode` (a new game; `choices`
/// for a later episode, replaced by the set the game read), `debug` (a
/// shipped debug menu button: `script`, `command`) or the slice seed.
void bootStart(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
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
    case 'episode':
      // A later episode reads the earlier ones' choices (`choices`: random,
      // A, B or save); the start records what the game read, so a replay
      // takes the same set.
      final asked = start['choices'] as String? ?? 'random';
      final used = g.bootEpisode(set, choices: asked);
      if (used != null) {
        start['choicesAsked'] ??= asked;
        start['choices'] = used;
      }
    default:
      g.boot();
  }
}

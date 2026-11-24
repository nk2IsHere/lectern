// The player's snapshot shadow process (mcsm_game
// lib/src/persist/snapshot_shadow.dart on prismarine_replay's shadowMain):
// its stdin is one JSON line of configuration, then the run's recording
// line by line as it is made; its stdout is log lines. It ends when stdin
// does.
// Built into a bundle with its native assets by the player's asset step
// `shadow` (apps/mcsm_player/tool/build_shadow.dart, `dart build cli`).
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show lowerThreadQos;

// Off the playing game's cores: each replayed frame's thread in the
// background role (prismarine_jobs; Dart may move the isolate between
// threads), never restored: the whole process is background work.
Future<void> main() => shadowMain(GameReplay(), beforeFrame: lowerThreadQos);

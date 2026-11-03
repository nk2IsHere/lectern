// The episode check: one unattended command that brings an episode up to
// the state an agent hands to the user, and writes one report of what is
// broken (docs/memory/status-episode-check.md).
//
// dart run tool/episode_check.dart <episode> [options]
//   <episode>            105, ep105 or Minecraft105
//   --slice=<dir>        the slice to check (default:
//                        $MCSM_DATA/converted/<season>/slices/ep<n>, the
//                        season from the number: 1xx s1, 2xx s2)
//   --reslice=<root>     slice the episode first (mcsm slice --episode
//                        --views) into <root>/slices/ep<n>, then check that
//   --install=<dir>      the game install (default <repo>/<season>): the slicing,
//                        and which files named by string the install has
//   --out=<dir>          report dir (default
//                        $MCSM_DATA/work/episode-check/ep<n>-<stamp>)
//   --only=<steps>       a comma list of slice,audio,boot,census,menu,newgame
//                        (default: all)
//   --jobs=<n>           probes at once (default 1; each takes ~1–2 GB)
//   --entry-limit=<s>    game seconds per debug-menu entry (default 400)
//   --newgame-limit=<s>  game seconds per new game (default 2400)
//   --prefer-A=<list>, --prefer-B=<list>
//                        episode_probe --prefer for the new games (a
//                        puzzle's order: agent[:verb],…); default from
//                        tool/episode_check_hints.json
//
// Steps:
//   slice    manifest/audit counts, unresolved and clip gaps by reason,
//            warnings, and files the episode's Lua and dialogs name by
//            string that the slice lacks (with --install: whether the
//            install has them at all)
//   audio    the banks the bank maps and scenes want against the slice's,
//            and every event the slice's chores, props, dialogs and Lua
//            name that no sliced bank defines
//   boot     the set config (number, title, first script), the recap's
//            adv_previouslyOn* copies, the shipped choice logs, and the
//            previous episodes' persistent.prop keys as choice sets A and
//            B leave them
//   census   engine names the episode's scripts and dialogs call that we
//            don't bind
//   menu     every debug-menu entry entered headless as the launcher does
//            (episode_probe --scene --command --freewalk --combat): crashes,
//            unbound names,
//            ScriptErrors, missing files, where it stopped
//   newgame  a new game with choices A and B, the free-walk driver, combat
//            and the QTE autopilot, as far as it goes
//
// Writes <out>/report.md and <out>/report.json, plus each probe's own
// output under <out>/menu/ and <out>/newgame/. Run it under
// data/work/coordinator/heavy.sh: it is a long, heavy step.

import 'episode_check/check.dart';

Future<void> main(List<String> args) => EpisodeCheck(args).run();

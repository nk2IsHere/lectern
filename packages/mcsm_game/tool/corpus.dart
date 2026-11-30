// The regression corpus: headless replays against a baseline (usage: --help).
import 'dart:io';

import 'corpus/diff.dart';
import 'corpus/replay.dart';
import 'corpus/runner.dart';
import 'src/build_mods.dart';

const _usage = r'''
The regression corpus: headless runs whose behaviour is fingerprinted per
frame and compared with a baseline, so a change that moves a camera, an
agent, an event, a dialog line or a sound anywhere in S1 shows up before
it lands (docs/areas/testing.md "The regression corpus").

  dart run tool/corpus.dart record   [--only=<ids>] [--jobs=n]
  dart run tool/corpus.dart baseline [--only=<ids>] [--jobs=n]
  dart run tool/corpus.dart check    [--only=<ids>] [--jobs=n]
      [--expect=<file>] [--tail=<s>] [--full] [--out=<dir>] [--gate]
      [--keep-fp] [--chunk=<s>]
  dart run tool/corpus.dart rebaseline --only=<ids>|--all [--jobs=n]
  dart run tool/corpus.dart snapshots [--only=<ids>] [--jobs=n]
  dart run tool/corpus.dart diff <a.fp.gz> <b.fp.gz> [--tail=<s>]
      [--at=<frame>,…] [--all] [--until=<s>] [--from=<frame>]
  dart run tool/corpus.dart replay <route> --slice=<dir> --out=<fp.gz>
      [--store=<dir>] [--baseline=<fp.gz>] [--result=<json>] [--until=<s>]
      [--from-snap=<snap> --to-frames=<n>] [--snaps=<dir> --snap-frames=<n>]

Common options: --corpus=<dir> (default $MCSM_DATA/corpus), --slices=<dir>
(default $MCSM_DATA/converted/s1/slices), --list=<corpus.json> (default
tool/corpus.json), --exe=<compiled corpus> (workers run it instead of
`dart run`; `record` and `check` compile one by themselves unless
--jit).

The corpus (tool/corpus.json) lists runs: new games (`newgame`: A or B,
the episode probe with the free-walk driver, recorded as a route with
`--record`) and recorded play routes (`route`: a data/runs route, its
user store copied with it). `record` writes each run's route under
<corpus>/runs/<id>/; `baseline` replays every route and writes
<corpus>/baseline/<id>.fp.gz plus BASELINE.json (commit, slices);
`check` replays them on this tree and compares frame by frame. Nothing in
<corpus> goes in git (routes and fingerprints name the game's agents).

A fingerprint is one line per change, `<frame> <t> <kind> <payload>`:
  G  the shown 3D scene (the player's firstDrawn3dScene)
  C  its camera: name, world position (0.1 mm), rotation, fov
  A+ / A-  a shown agent (mesh or character, alive, not hidden, in an
     active unhidden scene) placed or moved (1 mm, 1e-4) / no longer
     shown
  P  a hash of every agent's chore pose and absolute pose (exact bits);
     PA  each agent's own hash, every 30 frames, when it changed
  E  a runtime event-log line (the real-time-only hitch/held/host left
     out); D  the dialog ones (lines, choices, dialogs); S  an audio
     command the bridge sends (start/stop/snapshot/pause: the discrete
     ones; ids left out)
The check compares the two runs' states at every frame: cameras within
--cam-tol (m, default 0.001) and --cam-deg (0.05°), agents within
--agent-tol (0.005 m) and --agent-deg (0.2°), poses and each frame's
E/D/S lines exactly (a pose divergence names the agents at the next
30-frame mark). It reports the first divergence per run and per channel, and
stops a run --tail game seconds (default 15) after its first divergence.

--gate: the land gate's subset: runs marked `nightly` are left out and runs
with a `gateUntil` replay only that far (a full check runs everything). A check keeps only the diverging
runs' fingerprints (--keep-fp: all).

Chunks: `baseline` (and `snapshots`, for a baseline made before) writes
each run's snapshots every --snap-frames route frames (15000) to
<corpus>/baseline/snaps/<id>/, with each stretch's cost: its seconds as one
replay alone would take them, from how many ran beside it. `check` cuts a
run there into chunks of at most --chunk seconds (600) with every job
running (0: whole runs), each replayed from its snapshot to the next,
longest first, and reports the run as a whole run would. A diverging chunk
plays on as a whole run would; a snapshot this
build can't read makes its run replay whole.

--expect=<file>: the divergences a landing explains, one per line:
`<id or glob> [<channel>,…] # why` (channels camera, agents, events,
dialog, audio, poses, scene; none: any). A divergence not listed fails the check
(exit 1).
''';

Future<void> main(List<String> args) async {
  registerBuildMods();
  if (args.isEmpty) {
    stderr.write(_usage);
    exit(2);
  }
  if (args.first == '--help' || args.first == '-h') {
    stdout.write(_usage);
    exit(0);
  }
  final cmd = args.first, rest = args.sublist(1);
  switch (cmd) {
    case 'replay':
      exit(await replayMain(rest));
    case 'diff':
      exit(diffMain(rest));
    case 'record':
    case 'baseline':
    case 'check':
    case 'rebaseline':
    case 'snapshots':
      exit(await McsmCorpus(rest).run(cmd));
    default:
      stderr.writeln('unknown command $cmd');
      exit(2);
  }
}

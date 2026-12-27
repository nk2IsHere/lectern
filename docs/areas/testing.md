# Testing: unit suites, the D1 reference, routes, the corpus and the gate

## What it is

Changes are proven by layers of checks: package test suites, the treehouse D1 reference, exact route replays with
fingerprints, the regression corpus over every episode, the episode check for bringing up and sweeping an episode and
the landing gate that runs before anything reaches `main`. CI on GitHub runs the tests that need no game data and the
quick lints.

## Code

- Package tests: `dart test` (pure Dart) or `flutter test` (Flutter packages and the player) in each package, `cargo
  test` in a Rust crate. The tags are `gamedata` (needs `MCSM_S1` or `MCSM_S2`), `slicedata` (needs the game folder,
  `$MCSM_EP10<n>_SLICE`) and `oracle` (needs the reference Lua build in `$MCSM_DATA/tools/lua52f`,
  `research/2026-10-12/sp4`).
- `apps/mcsm_player/tool/d1_check.dart`: the D1 reference, run as `dart apps/mcsm_player/tool/d1_check.dart make <dir>
  [<player>] [<source tree>]` and `compare <ref> <new>`. The player is the one that `prismarine build` made in the
  repository by default.
- `packages/mcsm_game/tool/`: `route_check.dart`, `route_bench.dart`, `route_audio.dart`, `debug_run.dart`,
  `corpus.dart` with `corpus.json` and `corpus_ws.dart` (its libraries in `tool/corpus/`; the runner, the check, the
  chunks and the expected note are prismarine_replay's `Corpus`, its `docs/areas/replay.md`), `episode_check.dart` with
  `episode_check_hints.json` (one part per step in `tool/episode_check/`), `episode_probe.dart` (`ProbeRun` and its
  frame phases in `tool/episode_probe/`), `cut_probe.dart`, `snap_check.dart`, `placement_sweep.dart` (its checks in
  `tool/placement_sweep/`) and `branch_table.dart` ([branches](../formats/port/branches.md)). Every tool prints its
  usage with `--help`.
- `tools/lint/` (package `mcsm_lint`) holds the settings of prismarine's lints for this repository in `config.yaml`,
  their baselines and allocation roots, the shared analysis options in `tools/lint/analysis/` and `formats_facts.dart`.
  `lint.dart` runs a lint of the pinned prismarine checkout with these settings, as in `dart tools/lint/lint.dart
  code_shape`. The lints are `privacy_check`, `check_links`, `docs_index`, `code_shape`, `same_code`, `analyze` and
  `alloc`; their code and tests are prismarine's, described in its `docs/areas/lints.md`. `game_names` and
  `null_flag` are this repository's own, in `tools/lint/`.
- The gate scripts are the coordinator's, versioned in the private repo (`private/gate/`) and run from the
  coordinator's directory under `data/work/`. `pregate-ws.sh`, `gate-d1-ws.sh` and `prism-gate-ws.sh` send a commit
  to the Linux workstation and receive the verdict. `ws/gate.sh` and `ws/prism-gate.sh` run the gates there.
  `land-gate.sh`, `land-gate-corpus.sh` and `corpus-same.sh` are the gate of the Mac.

## How it works

### The D1 reference

D1 is the treehouse opening, from the scene's open through the first choice, captured at 24 times with the footage's
pick (`tool/d1_pick.json`) and the fixed time seed 1793318400. A reference holds the frames, `events.jsonl`,
`audio.wav`, `route_bench seed --until=40 --fingerprint` of the same scene, the slice's manifest hash and the commit.
`compare` byte-compares them and gives the pixel share of the frames that differ.

The current reference is `$MCSM_DATA/reference/d1/f8fb838a/`, the build of f8fb838a on the game folder's treehouse with the UI mod live. It differs from the one before it (5b29b26c) only at S1's character shadow edges, in 15 of the 24 frames (0.16 to 0.58 % of the pixels, 1.9 % in the 60 s frame, up to 102 levels), as S1's shadow edges are smooth by default since f8fb838a ([look](look.md)); its events, audio and fingerprint are 5b29b26c's. With the graphics option Shadow Edges at Original, D1 is 5b29b26c byte for byte. Captures draw the Flutter UI layer and its frames show S2's subtitles, choices, timer bar, notification
and the HUD's fade; S1's choices, timer and notification take S2's layout. In the 21 s frame S1's notification text is
at S2's rest Text Offset of 0.35. Its audio plays S2's notification sound for S1's tutorial notification from 19.13 s to
21.86 s; that sound starts aside and leaves the game's events' random picks as they are ([audio](audio.md) "Extra
banks"). D1 runs from the gated tree, as the player reads a mod pointer's path against the repository of its working
directory.

The landing gate runs D1 on the Linux workstation and compares it with a Vulkan reference made there by the Linux
release build on its RTX, `d1-vk/94b2ee65` of 94b2ee652. Its frames are Vulkan's and differ from the Metal reference's,
while its events and audio are the same bytes. Its fingerprint has the clips' ends of that commit, from 8.40 to 9.27 s,
which the Metal reference lacks. A change of the workstation's graphics driver can move its
pixels: the reference of `main` is then made again and checked against the old one.

D1 was accepted against public footage: 19 of 22 frames register at s = 1.000 ± 0.005 with the chore-aligned offset
(`private/archive/research/2026-10-11/sp3f/accept.py … auto`) and the three others are footage artefacts, checked
against frame-exact exe captures instead.

### Routes and replays

Every player run records `route.jsonl` and a route replays exactly on the build and slice that recorded it
([player](player.md) "Recordings and replays"). `route_check.dart <route> <dump dir>…` replays headless and compares the
game with each dump's `state.json`; `--compare-events=<run>/events.jsonl` prints the first line where the replay leaves
the run and `--watch` tracks agents and keys in a window. `route_bench.dart <route> [--from= --until=]
--fingerprint=<file>` writes per-frame chore-output hashes, the event log and placements; `cmp` of two builds' files
proves that a change does nothing. All three tools start at the latest snapshot before their target and
`--snapshots=off` replays in full, which a fix that acts before the snapshot needs.

To see a reported moment as the reporter saw it, replay on the run's commit (`git worktree add --detach <dir>
<commit>`); to see where today's code forks, use `--compare-events`. A replay that leaves the run first shows whether
the run's snapshots restore it: compare `--snapshots=off` from the start against `--snapshots=<dir>` with the one
snapshot before the moment, each with `--compare-events`. Replaying from each snapshot to the next one's time checks
them all (`$MCSM_DATA/evidence/rdet/chunks.sh`). `test/god_mode_test.dart` and `test/autopilot_patient_test.dart` hold
two leaks found this way: state that a restore lost and Lua object ids that only the live run took. Episode-end and
main-menu bugs usually come from `Menu_EndEpisode` → Credits → `Game_EndEpisode`; start there.

### The placement sweep

`placement_sweep.dart <route>` replays a route headless (any episode, from a run's snapshots or with `--snapshots=off`)
and, after each drawn frame, looks at the agents that the render step's view test sees (`DrawnAgents`); RenderDelay's
held frames show nothing new. It flags unattached agents at the world origin away from their scene entry, characters
within 2.5 m of it with their entry and the camera over 10 m away, agents at their parent's origin, moves and turns
between two drawn frames faster than a walk or chore carries an agent with no camera cut or scene change between (a prop
held on a bone only when its parent changes), props held on a bone over 5 m from their parent, agents whose node hangs
elsewhere than their Location Info says and props drawn on a hidden parent. Findings are grouped by kind and by the
chore that places the agent, one line a cause with its agents and its worst frame; `--track=<agent>` prints an agent's
place, view and chore each frame, `--lua=<chunk>` a Lua probe's results and `--all=<file>` every finding. A debug start
is swept from a route whose start is `{"kind": "debug", "script": …}`, with fixed-dt frames and a `drive` that plays the
chore in question (`data/evidence/origin/routes/` holds the ones behind Ep201's dumps). The oracle plays the same chore
from the same debug start and the two places compare frame by frame. Ep201's three play routes to the end of the episode
take about 3 minutes of replay per 10 minutes of game.

### Idle phases

A WalkAnimator idle starts at a random time and speed from the engine's unseeded second generator, whose state depends
on everything drawn since launch ([lua-runtime](../formats/telltale/lua-runtime.md) "The engine's second generator").
Animated objects and their keys thus differ in phase from the oracle's and normal play keeps its own random start. For a
comparison the oracle's phases go into the run. `private/oracle/harness/idle_pins/run.sh <harness script> <out>
PIN_AT=<chore>` (both seasons; `idle_pins.lua` as the script's `every` code, `treasure-room.txt` an S2 example) reads,
after the frame where `PIN_AT` first plays, every live WalkAnimator idle's time and its time scale from its advance over
the next 30 frames across loops (no engine function answers a scale), into `idle_pins.json`.

`debug_run.dart --pin-idles=<idle_pins.json>` sets them, after the frame where the run's log first shows that chore
start, into every idle that the run started at random ("Idle Force Start" < 0 with a real "Idle Scale Range"; a dialog's
or style's idle starts alike on both sides). It keeps them in the route's start as `idlePins`, which `bootStart` (the
tools and the player's `--route`) applies; `--idles-check=<n>` writes the pinned idles' times n frames later beside the
harness script's `idle_check.json`. In the treasure room's debug start, pinned at
`env_orderHallTreasureRoom_intro_cs_Enter_1.chore`, the four random idles (the treasures, the skydome, its clouds, the
redstone heart) are within 6e-6 s of the exe's 108 frames later. `idlePins` is only in a run's start, not in snapshots:
replay from the boot (`--snapshots=off`) when the target is before the pin's chore. A scale read over the first 30
frames after the chore's start can come out a frame short (CaveWonders' gauntlet: 0.961 read, 0.9941 over the next 7,500
frames); check a pin against the exe's time later in the run. `--fixed-idles` instead starts every idle at 0 at speed 1
on both sides (the S2g references, whose oracle run starts from the title).

### Drive scripts

A comparison run past a free walk drives it with the game's own Lua. `debug_run.dart --drive=<file>` takes `[{"at": <Lua
expression>, "do": <Lua code>}, …]`, tests the next step's condition after each frame and runs its code when it holds
(`input/drive_script.dart`) and keeps the list in the route's start (`drive`) for replays; normal play has none. The exe
takes the same file as harness `every` code (`research/2026-11-04/s2g1/drive_lua.py`, `DRIVE=<file>` to
`run_newgame.sh`). Steps quote with `"` only and `H` (the harness table) is nil in the session, which makes `if H then
H.emit(t) else print(…) end` record on both sides. `--window=<w>x<h>` and `--cursor=<x>,<y>` give the run the oracle's
window and pointer (1280x720, 0.5,0.5), which the reticle's screen-space selection reads.

### The regression corpus

`corpus.dart` replays 32 runs and diffs them frame by frame against `main`'s baseline: new games per episode and choice
set (`ep101-A` … `ep108-B`, episode_probe routes recorded with `--record`), scripted routes and play-test routes with
their stores; the data is in `$MCSM_DATA/corpus/` ([corpus](../formats/port/corpus.md)). The fingerprint holds the shown
3D scene, its camera, each shown agent's placement, pose hashes, runtime and dialog events and the audio bridge's
discrete commands. Cameras compare within 1 mm and 0.05°, agents within 5 mm and 0.2°, poses and events exactly. A check
reports each run's first divergence per channel and stops 15 game seconds after it (`--full` plays on); judge "later"
lines only after full replays of both sides. `--gate` is an 18-run set, about 30 min on the workstation at 16 jobs and
about 24 min on the Mac at 4. Mac and Linux fingerprints match. The fingerprints, `route_bench --fingerprint` and
`snap_check` hash every NaN as one value ([decisions](../memory/decisions.md) "Portable float").

A check is chunked. `baseline` (or `snapshots`, for a baseline made without them) writes each run's snapshots every
15000 route frames to `baseline/snaps/<id>/`, with each stretch's cost as one replay alone would take it. `check` cuts
the runs there into chunks of at most `--chunk` seconds (600) and replays all chunks in one pool, longest first, each
from its snapshot, comparing from that frame to the next chunk's start. A chunk that diverges plays on as a whole run
would and a run reports as a whole run would. A run whose snapshots this build cannot read (a new snapshot format)
replays whole and `--chunk=0` replays whole runs. A chunk starts from the baseline's state: a change whose effect stays
hidden from the fingerprint until after a chunk boundary is not seen there, which `--chunk=0` covers. The whole corpus
takes about 53 min on the workstation at 16 jobs chunked (113 replays, the longest 12 min), bounded by the total over
the jobs; a baseline, `snapshots` or an unchunked check takes about 84 min, bounded by the 594k-frame play route.

Run it before handing over anything that touches the game: `dart packages/mcsm_game/tool/corpus_ws.dart check <worktree>
--gate`, or `dart run tool/corpus.dart check --gate --jobs=4` locally under the heavy lock. Intended divergences go in
the coordinator's expected note, one line per run (`<id or glob> [<channels>] # <commit>: why`) and the corpus gate
fails on runs that it does not list. The coordinator baselines again after a landing's divergences are accepted, after a
reslice and after a change to episode_probe's driver, which also records the new-game routes again. `corpus.dart diff
<a.fp.gz> <b.fp.gz> --all|--at=<frame>` lists every stretch that differs (`--from=<frame>` for a chunk's fingerprint,
which starts at its snapshot); a divergence reproduces in the player with the run's route from
`$MCSM_DATA/corpus/runs/<id>/`.

### The episode check

`dart run tool/episode_check.dart <n> --reslice=<dir>` (or `--slice=<dir>`) brings up or sweeps an episode in one
unattended command: the slice's status, unresolved files and clip gaps by reason, every file that the scripts refer to
and the slice lacks, the boot and recap, the choice hand-over keys for sets A and B, the unbound-name census, every
debug-menu entry and new games A and B headless. The season follows the episode number (1xx S1, 2xx S2). `report.md`
lists Broken (fix generally, run again until empty) and To check (explain faithful absences); a real-time player run of
a new game is still done by hand.

Its free-walk driver handles deaths (checkpoint reload), Peek, crafting, inventory selections, free runs, the
end-of-episode popup and the main menu; a puzzle that it cannot solve gets a hint in `episode_check_hints.json`, not a
route. In S2 (`--choices=A --freewalk --combat`, the corpus's 7,200 s) it plays a timed peek (a step every 4 s, the
views not yet seen first) and a station under an ambient, background or timer beat after 2 s, answers a choice round
after a second when the round ran out to its default before in the scene, backs out of a crafting table that can make
nothing and removes a free build's wrong blocks by the faces it reaches. In a fight it closes in by the walk keys, as
`--person` does. It stands on the plates that the scene script answers (the enabled triggers for Jesse whose Entered
callback is the script's own), as `--stand` lists them and walks into a dialog trigger only while Jesse has no parent,
to the trigger's middle when its use position may fall outside it. While the `--prefer` queue holds entries, the agents
in it are used only through it and a puzzle's pieces wait for their turn and stay as laid; `episode_check_hints.json`
gives Ep201's, Ep203's and Ep204's puzzles their `--prefer`. S1's Jesse has no `Combat Character - Active Target` and
S1's runs keep the old driver's deaths, stalls and scenes on the same frames. Ep203 plays from the recap to the main
menu at 6,222 s and Ep204 at 5,104 s with two deaths.

The person autopilot (`--human --person`, with `--combat` for fights) plays with the device events that a window posts.
It walks along the walk boxes' path to a trigger or an agent and works along a wall that holds it back. A walk ends when
the path left stops falling for 8 s or the goal is off the walk boxes that Jesse is on; a target off the boxes waits
until Jesse is on other boxes. A dot, a beat, a fight or a cutscene on the way pauses a walk and a beat that shows a dot
lets the person use it. A choice is clicked 1.5 s after its buttons show: GameDialog.lua enables the choice input only
once `ui_dialog_mouseShow` has played and a click inside the show does nothing, in the exe as in the port. The builder
clicks only where Build.lua's preview is at the missing block or the cursor is on the block to remove, aims only at
faces turned to the camera and not behind another block and turns the orbit camera (OrbitCam.lua's arrow keys) when a
round places none. It knows S1's prompt agents and answers S1's keyed QTEs. With it Ep102's Soren interior plays to the
next-time-on scene at 489 s and the main menu at 809 s, Ep108's spleef opens `adv_snowyVillage` at 652 s, Ep104's
FarlandsMaze opens `adv_farlandsCottage` at 960 s with no death and in 600 s Ep104's SorenCourtyard104Destroyed reaches
the Witherstorm's interior and Ep106's CreepyGraveyardTrap the next-time-on scene with no death. Ep201's statue build
places 96 of the design's 107 blocks with no wrong block and is done at 491 s; the build and the closing credits count
as activity for the stall check. The watchdog's camera-near-the-origin notes in the spleef at 58.0 s and in Ep102's
next-time-on at 540 s are real shots of scenes built around the origin: one frame of a chore camera moving about 45 m/s
and a held key of `cam_cutscene` in `bg_nextTimeOn_cs_Enter_linearBlocker01.chore` (0.690, 0.371, −0.044).

Before an episode is offered for play, its bring-up lists the logic keys that its scripts, dialogs and chores branch on
(a choice's outcome, who went with whom, earlier episodes' choices) and the choices that set them. It then plays one new
game per combination that changes which scenes, cutscene variants or lines follow (the episode probe's choices, or a
drive's `LogicSet` at the split) and checks each against the exe at least once per branch: the same cutscene sequence
and lines and no line that contradicts the party or an earlier choice. A fixed drive proves one path only. `mcsm cook
<episode> --branches` cooks the episode's keys, choices and conditionals into its `cooked/branches.json` and
`branch_table.dart` adds the runs that cover each key combination, matched against the exe, in
`$MCSM_DATA/evidence/branches/<episode>.json` ([branches](../formats/port/branches.md)).

### The landing gate

The coordinator cherry-picks the branch onto `main` in the landing worktree and gates it on the Linux workstation. The
Mac pushes the commit and syncs the gate's copy of the data there (the game folder, `$MCSM_DATA/reference`, the save
stores, the reference Lua build and the corpus's runs and baseline), then waits for the verdict. On `GATE OK` and an
identical D1 it fast-forwards `main` and pushes. A landing builds, tests and runs no player on the Mac.

The gate (`gate-d1-ws.sh <branch> <tag>` on the Mac, after `pregate-ws.sh <branch>` for the quick checks) refuses a
tree with nothing beyond `main` and runs the code checks below, under two minutes, the first failure ending the gate.
Three chains then run side by side: the Dart suites (mcsm_audio, mcsm_chore, mcsm_runtime, mcsm_look, mcsm_game and
mcsm_ui_mod by default; `GATE_DART` replaces the list) and `alloc_check`; the corpus chain; and the app chain (clippy,
the mixer crate's `cargo test`, `mcsm_audio_out`'s tests, the Flutter packages' analysis, the player's tests, a Linux
release build, the real-time isolate integration test, the tests of `mcsm_look_scene`, `mcsm_ui` and the mods'
packages and the check of the player's committed lock). A chain stops at its first failure and the others start no
new step. The chains' logs follow one another in the output and `GATE OK` comes only when all three passed, about 19 minutes
after the start without the corpus (the dart chain with `alloc_check` is the longest). D1 of the release build then
runs in under a minute and compares with the Vulkan reference byte for byte ("The D1 reference").

Builds and tests run in a container of the image of `apps/mcsm_player/tool/linux/Dockerfile` with rustfmt, clippy and
make added, with a memory cap. The integration test runs as a debug build on the patched engine. It and D1 run their
players on the workstation's RTX, each under a headless GNOME Shell of its own. The whole run holds the workstation's
RTX timing lock, which the agents' timed runs take too.

The corpus runs unless the landing provably cannot change it (`corpus-same.sh`): the corpus tool compiled at `main` and
at the landing's head gives the same tree-shaken AOT kernel (both commits compile at one path, in 3 s each) and no
changed file is one that the compiler does not see (native code that the sim loads, pubspecs, build hooks, scripts). A
renderer-only or player-only landing skips the corpus with that proof in the log; `CORPUS=always` runs it regardless.
The gate runs the corpus only with `CORPUS=on` or `always` and otherwise warns when the proof fails. A branch whose
corpus run diverges on purpose lists it in its expected note.

### Code checks

All run from the repository root after `dart pub get` as `dart tools/lint/lint.dart <lint>`, in seconds except clippy's
first build and each prints its usage with `--help`. Run them before handing over a branch. A tree linked to a
prismarine worktree with `dart tools/pin.dart link` runs the lints of that worktree.

- `code_shape` checks our code under `packages/`, `apps/` and `tools/` (not `third_party/`, runner scaffolding, golden
  or generated files): files over 1,000 lines fail and over 500 warn; exe addresses in comments or strings, code names
  that hold a season ([design](../superpowers/specs/2026-11-13-season-neutral-code-design.md) rule 4), history in
  comments (dates, run ids, agent and branch names, commit hashes, narrative, plan, report, memory or research pointers,
  "the user") and comment blocks over 12 lines (a header: 20) are counted; functions over 150 lines warn. An exe address
  is an `[EXE …]` tag, a disassembler name (`sub_…`) or a 6 to 9 digit hex number where GameApp.exe, Minecraft2.exe or a
  DLL loads (0x401000–0xefffff, 0x140001000–0x14fffffff, 0x10001000–0x10ffffff), not 4 KiB aligned and not one repeated
  digit; hex literals in code are values and do not count.
- `analyze` runs `dart analyze` at the workspace root (every pure-Dart package) and in each resolved Flutter package
  (`--flutter-root=<mirror>` in the gate), `cargo clippy --all-targets` per crate and `dart format` and `cargo fmt` as
  checks; `--apply-format` formats in place. A check that it cannot run, such as a Flutter package without `flutter pub
  get` or a crate whose cargo fails, fails the lint unless `analyze.allowed_skips` in `tools/lint/config.yaml` lists it;
  mcsm lists none. Every package's `analysis_options.yaml` includes `tools/lint/analysis/dart.yaml` or `flutter.yaml`:
  `package:lints/recommended` or `flutter_lints` plus the rules in `rules.yaml` (unawaited futures, open sinks and
  subscriptions, a few zero-cost guards and the tree's directive order, quotes and final locals). The build mirrors sync
  `tools/lint/analysis` with the packages.
- Both are ratchets. `code_shape` lets no file over 1,000 lines grow and no package's counts grow (per package, which
  lets verbatim moves between files pass); `analyze` lets no package's count per diagnostic code grow. Both fail on new
  violations and print when counts went down. `--update-baseline` rewrites the baseline only when nothing grew
  (`code_shape --update-baseline --allow-moves` for a move between packages, `--force` for a commit that same_code
  proves layout-only, as formatting adds lines).
- `alloc` lists the places where per-frame code allocates
  ([design](../superpowers/specs/2026-11-16-allocation-lint-design.md)). It resolves the pure-Dart workspace with
  `package:analyzer` and walks every call from the frame's entry points in `tools/lint/alloc_roots.txt`: an instance
  call reaches the overrides in the receiver's subtypes, a closure's body belongs to the function that makes it, a
  tear-off makes its target reachable and a call through a function value is followed no further. Its kinds are `new`,
  `literal`, `string`, `closure`, `box`, `iterate`, `async`, `dynamic` and `sdk` for a `dart:` member on which
  `tools/lint/alloc_sdk.txt` has no verdict. `// alloc: <reason>` accepts a place, `// alloc-cold: <reason>` above a
  function ends the walk there and `// alloc-setup: <reason>` marks a function that runs once with only its closures per
  frame. Its options are `--list[=<kind>]`, `--summary`, `--why=<file>:<line>` (the calls from a root) and
  `--sdk-unknown`. It is a ratchet on `tools/lint/alloc_baseline.json` per package and kind, takes about 30 s and does
  not see the Flutter packages (the runner, the player).
- `packages/mcsm_game/tool/alloc_check.dart` checks the bytes a frame that the sim, the build isolate and the UI
  allocate over fixed windows of both seasons against the budgets in `tool/alloc_budget.json`, in KB a frame per
  isolate. It builds `tool/alloc_run.dart` as a product AOT bundle, which allocates as the release player does. The
  bundle replays each window headless with the three isolates' parts of a frame one after another, each send copying its
  message as a send between isolates does. Each part is counted to 256 bytes: the run empties the new space before the
  part and fills it after. The room that the part left gives its bytes. A frame with a part that outgrew the new space
  (8 MB) is a burst: its bytes are only known to be over that, and whether a load's burst falls inside a window depends
  on timing, so bursts are reported and left out of the mean (one in the escape's sim put it 14 % over its budget).
  Two runs of one build agree within about 2 %. The gate runs the check in its dart chain. The UI's part covers its replica and the
  plan's read, not its record or Flutter's work. The draw request asks for the overlay model only for a slice whose UI
  scenes have no assets of their own, as the player's does. The windows are Ep102's courtyard and Witherstorm escape, Beacon Town
  and Fred Town (from a snapshot) on routes in `$MCSM_DATA/reference/alloc/`. A window over a budget, a replay that
  reaches another scene and a failed run exit with 1. `--update` writes the measured bytes with 5 % and 2 KB of margin,
  `--only=<id>,…` picks windows and `--exe=<bundle's alloc_run>` skips the build.
- `same_code <base> [<head>] [--each]` proves that a range changes only comments, whitespace and docs in Dart, Rust and
  C-like files by comparing token streams. Layout from `dart format`, `cargo fmt` and `dart fix` for directive order and
  quotes passes; any other change, or a file of another type, fails. Such a landing skips the corpus.
- `game_names` refuses the game's own names in code outside tests and `research/`: string literals that are a
  declared season's id, or hold its label or exe, a slice's name, an episode set or an option's overlay suffix of
  `mods/base/`, the start of an episode's name or set before its last digit, a season's id or set made from a number
  (`'s$season'`, `'Minecraft$…'`), lists such as `[1, 2]` and comparisons of a season with a number other than 0.
  `tools/lint/game_names.yaml` lists the files that keep their names with the reason, such as the developer tools and
  the tables of the traced exes, and a line keeps its names with `// game-name: <reason>` on it or above it.
- `null_flag` refuses a loop that reads a nullable variable whose only guard is a flag from ahead of the loop, such as
  `final textured = texture != null && uv != null;` and `if (textured)` in the loop. The release compiler of Dart 3.13
  reads the variable's fields ahead of the loop, where nothing guards them, and a null there ends the program without
  an error. Tests run on the JIT, which does not. A test for null in the loop itself holds the read back.
- The gate runs `dart pub get` and `dart tools/pin.dart check`, which fails unless the pinned commit is in prismarine's
  `main` and pub resolved the tree to it. Then it runs privacy (`--strict`), links, the docs index, code_shape, alloc
  and analyze (Dart and format), then the Dart suites, clippy and the Flutter analysis in the land tree in place of the
  player-only `flutter analyze`. The tests of the lints run in prismarine's gate.

### CI

The workflows in `.github/workflows/` run the checks that need no game data, no private configuration and no build of
the player. `lints.yml` runs on every push to `main` and every pull request, docs included: `tools/pin.dart check`,
the generic patterns of `privacy_check`, `check_links`, `docs_index --check`, `code_shape`, `alloc` and `analyze
--only=dart,format`, in a few minutes on Linux x64. `test.yml` runs on the pushes and pull requests that change code
(`apps/`, `mods/`, `packages/`, `tools/mcsm/`, `tools/ci/` or the workspace's pubspecs):

| Job | Runners | Checks |
|---|---|---|
| Dart packages | Linux x64 | `tools/ci/dart_tests.sh`: `dart test -x gamedata -x slicedata -x oracle` in every pure-Dart package with tests |
| Flutter packages and the player | Linux x64 | the patched engine through `tools/ci/prismarine.sh`, the resolves and the player's programs cooked, the player's committed lock, `analyze --only=flutter` and `flutter test` without the data tags in the Flutter packages and the player |
| native | x64 and arm64 of Linux, macOS and Windows | the Enlighten crate's build, `cargo test` and clippy, `mcsm_math`'s UCRT tests, the audio engine's parity on the synthetic slice with the render checksum `SYNTH_RENDER`, `mcsm_lua`'s native tests, the tests of the player's mods (their folder, the installer and `mcsm mods`) and the Enlighten library through its build hook |
| Miri | Linux x64 | `cargo miri test` over the Enlighten crate |

Only the native job runs on every OS and CPU. Native code builds per platform, and the portable maths must give the
same bits on every machine ("Portable float" in [decisions](../memory/decisions.md)). The player's bundles are built
by `release.yml` ([player](player.md) "Making a release").

### Test data

A pure test runs on any checkout: it reads the repository alone, its sources and the fixtures in the packages'
`test/fixtures/`. An install test reads the player's own game installs (`MCSM_S1`, `MCSM_S2`, tag `gamedata`) or the
game folder converted from them (tag `slicedata`) and skips with the reason when they are absent.

- No test reads `$MCSM_DATA/evidence`, `research` or `reference`. A value measured on the oracle is a committed fixture
  beside its test: our own numbers with a source tag that gives the oracle run and the research script that derives the
  fixture from the private capture (`dsp109_test`, `s2_enlighten_data_test`, the preshader tests, the `mcsm_enlighten`
  crate's stage tests).
- A fixture holds numbers and names, kilobytes and not megabytes: no meshes, textures, audio, game Lua, dialog text or
  frames. A value made of game content is read from the installs or the game folder at test time, as the preshader tests
  read the game's programs by a key and a long run of the exe's values is kept as samples or hashes.
- Our own reference runs are fixtures too: the recorded route and the exe's events of the same drive, without subtitle
  text and with the save slot's dialog nodes as hashed runs
  ([research/2026-12-02/references](../../research/2026-12-02/references/README.md)).
- Random inputs of an oracle run come from a generator that the test repeats draw for draw
  (`research/2026-11-03/s2h4/portable_rng.py`) and the fixture keeps only the exe's results.
- A capture that a research script reads is one archive, `evidence/<capture>.zip` with the folder's paths inside
  ([research/2026-12-02/evidence](../../research/2026-12-02/evidence/README.md)) and the script that makes the capture
  writes the archive.
- A prune of `$MCSM_DATA/evidence` keeps whole every folder and archive that code, a research script or a doc gives by
  path.

### Known differences

Residuals found only by frame comparison are recorded in `docs/known-differences/` (scene, moment, size, evidence), not
sent to a new agent.

## How to check it

- After editing a tool here, run it on one episode and compare its report or fingerprint with the previous run's.
- A changed gate script is tested on a no-op landing before use and scripts are not edited while they run.

## Open items

- The workflows have not run on GitHub. Without game data the lints and `tools/ci/dart_tests.sh` pass on the Mac. The
  steps of the Flutter job and `dart_tests.sh` pass in the container of `tool/linux/Dockerfile` on Linux x64.
- Tests that still need private data, against "Test data": the `mcsm_enlighten` crate's `duster_oracle` needs a
  RenderDoc capture of the duster pass in `$MCSM_DUSTER_CAPTURE` (Cave Wonders' `cap3` is no longer kept; a new capture
  and a fixture of its words would make it an oracle fixture test) and its `slice_same` reads the `.enl` files extracted
  from the install into `$MCSM_DATA/s2enl/`. `mcsm_game`'s `season_import_data_test` and the player's
  `game_menu_data_test`, `menu_delete_data_test` and `save_delete_data_test` read the save stores
  `$MCSM_DATA/saves/default` and `saves/s2` and skip without them; a store that a scripted run makes would turn them
  into install tests.
- Some captures have no copy left: the RenderDoc state of the `s2r/oracle/<tag>` captures (`st/blob` and part of
  `st/target`; the draw lists in `st/frame.jsonl` remain), `s2d1/oracle2/passes`, `s2d1/raw` and `ep201play/sbs` (only
  `scA_all.png` remains). The shockwave quaternions of [particles](../formats/s2/particles.md) (rest2-exit, eid 3307)
  rest on the values written down from that state.
- Most multi-file folders of `$MCSM_DATA/evidence` are still folders (`s2native`, `ep205b`, `s2r`, `glass`, `e6` hold
  thousands of files each). Packing each capture into its archive, with the scripts that read them taught to extract, is
  the next step of "Test data".
- The ratchets' baselines are not at zero: `analyze_baseline.json` counts 57 diagnostics in 12 packages, `baseline.json`
  season names in 7 packages and `alloc_baseline.json` about 7,000 places.
- New-game corpus routes stop where the driver loops (Ep101 Wilderness, Ep103 TheEndMansionLab, Ep104 FarlandsMaze).
- The player does not replay a probe route's `probe` lines yet.
- S2's free-walk new games stop short of the end: Ep201 in SeaTempleInteriorCenter from 6,173 s, where the free walk
  cycles the four flights' stair triggers, the runes, the terminal and the artifact talk (not looked into or compared
  with the exe); Ep202 in Ride A from 3,642 s with a death every ~145 s. Ep205's montage alone reaches the control
  center at 276 s after one death; Ep205 was not run again whole.
- Ride A's item frames want spider eyes on frames 1, 3 and 5 (the conditional that opens the chest compares the five
  frames' keys to eye, diamond, eye, diamond, eye). The free walk has no reader for such a goal and the corpus's runner
  passes no `--avoid` or `--prefer` beyond the hints. The sea temple's door wants dark prismarine, sea lantern, sea
  lantern, dark prismarine, dark prismarine in slots 1 to 5 (SeaTempleInterior.lua's `kDoorPuzzleSolution`), the order
  that Ep201's hint lays.
- Ride A's script error at its first reload (build.lua:745 in UpdateProp) is the shipped Lua's own path
  ([quirk](../quirks/Q-ep202-statue-continue-script-error.md)); not compared with the exe.
- The probe's camera-at-origin check skips frames under an opaque `ui_overlay`: the recaps' scene switches (Ep202 at
  16.2 and 25.0 s, Ep203 at 23.3 and 35.6 s) and Ep201's treasure room after cs_getSword_9, where `cam_cutsceneChore`
  glides to the origin under the scene's camera idle in Minecraft2.exe as in the port, under the fade's black. The
  port's picture there is not rendered and Ep202's 66.6 s is not checked.
- Still reported and not looked into: Ep203's PrisonOffice at 826 s (15 frames, a cutscene) and PrisonMushRoom at 2,089
  to 2,097 s (three times, in Navigate).
- The statue's last 11 blocks, at the back row and the top, show no face that the builder reaches within the orbit
  camera's limits.
- The workstation's gate has not run the corpus itself (`CORPUS=on` or `always`) there yet; it runs `corpus-same.sh` in
  every gate.
- alloc_check's routes in `$MCSM_DATA/reference/alloc` give their save stores by the Mac's absolute data path. The
  workstation's gate mounts its copy of the data at that path in its containers. A route that gave its store relative to
  the data folder would need no such mount.

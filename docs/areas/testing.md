# Testing: unit suites, the D1 reference, routes, the corpus and the gate

## What it is

Changes are proven by layers of checks: package test suites, the treehouse D1 reference, exact route replays with fingerprints, the regression corpus over every episode, the episode check for bringing up and sweeping an episode, and the landing gate that runs before anything reaches `main`.
CI is paused, so the local gate on macOS is the only automatic check.

## Code

- Package tests: `dart test` (pure Dart) or `flutter test` (Flutter packages and the player) in each package, `cargo test` in a Rust crate; tags `gamedata` (needs `MCSM_S1`/`MCSM_S2`), `slicedata` (needs the game folder, `$MCSM_EP10<n>_SLICE`), `oracle` (needs the reference Lua build in `$MCSM_DATA/tools/lua52f`, `research/2026-10-12/sp4`).
- `apps/mcsm_player/tool/d1_check.dart` — the D1 reference, run as `dart apps/mcsm_player/tool/d1_check.dart`: `make <dir> [<player>] [<source tree>]` and `compare <ref> <new>`; the player is the one `prismarine build` made in the repository by default.
- `packages/mcsm_game/tool/` — `route_check.dart`, `route_bench.dart`, `route_audio.dart`, `corpus.dart` (+ `corpus.json`, `corpus_ws.dart`; libraries in `tool/corpus/`: fingerprint, compare, replay, diff, runner (`McsmCorpus`), io; the runner, the check, the chunks and the expected note are prismarine_replay's `Corpus`, its `docs/areas/replay.md`; `corpus_ws.dart` ships the tree and the pin to the workstation and runs the corpus there), `episode_check.dart` (+ `episode_check_hints.json`; `EpisodeCheck` and one part per step in `tool/episode_check/`), `episode_probe.dart` (`ProbeRun` and its frame phases in `tool/episode_probe/`), `cut_probe.dart`, `snap_check.dart`, `placement_sweep.dart` (its checks in `tool/placement_sweep/`), `branch_table.dart` ([branches](../formats/port/branches.md)); every tool prints its usage with `--help`.
- `tools/lint/` (package `mcsm_lint`) holds the settings of prismarine's lints for this repository in `config.yaml`, their baselines and allocation roots, the shared analysis options in `tools/lint/analysis/` and `formats_facts.dart`. `lint.dart` runs a lint of the pinned prismarine checkout with these settings, as in `dart tools/lint/lint.dart code_shape`. The lints are `privacy_check`, `check_links`, `docs_index`, `code_shape`, `same_code`, `analyze` and `alloc`. Their code and tests are prismarine's, described in its `docs/areas/lints.md`.
- The gate scripts are the coordinator's: `land-gate.sh`, `land-gate-corpus.sh` and `corpus-same.sh` run from the coordinator's directory under `data/work/`, copies of the versioned ones in the private repo (`private/gate/`).

## How it works

### The D1 reference

- D1 is the treehouse opening: scene open through the first choice, captured at 24 times with the footage's pick (`tool/d1_pick.json`) and the fixed time seed 1793318400.
- A reference holds the frames, `events.jsonl`, `audio.wav`, `route_bench seed --until=40 --fingerprint` of the same scene, the slice's manifest hash and the commit; `compare` byte-compares them and gives the pixel share of differing frames.
- The current reference is `$MCSM_DATA/reference/d1/9dc8a6d6/` (the build of 9dc8a6d6 on the game folder's treehouse episode with the UI mod live, 2026-11-30; against 7bb3dcd6 only its 21 s frame differs, where S1's notification text sits at S2's rest Text Offset of 0.35, 5 px further left): captures draw the Flutter UI layer, so its frames show S2's subtitles, choices, timer bar, notification and the HUD's fade. Against 306ed8ae, with the old UI scenes, 19 of 24 frames differ only where the UI draws; events and fingerprint are the same. Its audio differs from 16a698bd's (before the mod's sounds) only from 19.13 s to 21.86 s, where S1's tutorial notification plays S2's sound: the mod's sound starts aside and leaves the game's events' random picks as they were. Its 1 s frame is byte-identical to 306ed8ae's (the HUD's fade drawn once), and S1's subtitles draw their dark box as the renderer did; S1's choices, timer and notification take S2's layout. D1 runs from the gated tree, as the player reads a mod pointer's path against the repository of its working directory. The treehouse slice has no UI scene assets, so 306ed8ae shows the overlay model's stand-ins for the UI scenes, whose choice timer is above the choices: the game's `ui_dialog` scene puts `ui_dialog_timerParent` 4.7 units under its parent, under the fourth choice, where the UI's dialog screen draws the bar and where the renderer draws it in Ep101 with the scene's assets (`$MCSM_DATA/evidence/u6a/ep101A_first_choice_133-140.png`).
- D1 was accepted against public footage: 19 of 22 frames register at s = 1.000 ± 0.005 with the chore-aligned offset (`research/2026-10-11/sp3f/accept.py … auto`); the three others are footage artefacts, checked against frame-exact exe captures instead.

### Routes and replays

- Every player run records `route.jsonl`; a route replays exactly on the build and slice that recorded it ([player](player.md)).
- `route_check.dart <route> <dump dir>…` replays headless and compares the game with each dump's `state.json`; `--compare-events=<run>/events.jsonl` prints the first line where the replay leaves the run; `--watch` tracks agents and keys in a window.
- `route_bench.dart <route> [--from= --until=] --fingerprint=<file>` writes per-frame chore-output hashes, the event log and placements; `cmp` two builds' files to prove a change does nothing.
- To see a reported moment as the reporter saw it, replay on the run's commit (`git worktree add --detach <dir> <commit>`); to see where today's code forks, use `--compare-events`.
- A replay that leaves the run first shows whether the run's snapshots restore it: `--snapshots=off` from the start against `--snapshots=<dir>` holding the one snapshot before the moment, each with `--compare-events`; replaying from each snapshot to the next one's time checks them all (`$MCSM_DATA/evidence/rdet/chunks.sh`). `test/god_mode_test.dart` and `test/autopilot_patient_test.dart` hold the two leaks found so (state a restore lost, Lua object ids only the live run took).
- All three tools start at the latest snapshot before their target; `--snapshots=off` replays in full (needed when a fix acts before the snapshot).
- Episode-end and main-menu bugs usually come from `Menu_EndEpisode` → Credits → `Game_EndEpisode`; start there.

### The placement sweep

- `placement_sweep.dart <route>` replays a route headless (any episode, from a run's snapshots or `--snapshots=off`) and, after each drawn frame (RenderDelay's held frames show nothing new), looks at the agents the render step's view test sees (`DrawnAgents`): unattached agents at the world origin away from their scene entry, characters within 2.5 m of it with their entry and the camera over 10 m away, agents at their parent's origin, moves and turns between two drawn frames faster than a walk or chore carries an agent with no camera cut or scene change between (a prop held on a bone only when its parent changes), props held on a bone over 5 m from their parent, agents whose node hangs elsewhere than their Location Info says, and props drawn on a hidden parent.
- Findings are grouped by kind and the chore placing the agent, one line a cause with the agents it holds and its worst frame; `--track=<agent>` prints an agent's place, view and chore each frame, `--lua=<chunk>` a Lua probe's results, `--all=<file>` every finding.
- A debug start is swept from a route whose start is `{"kind": "debug", "script": …}` with fixed-dt frames and a `drive` that plays the chore in question (`data/evidence/origin/routes/` holds the ones behind Ep201's dumps); the oracle plays the same chore from the same debug start, so the two places compare frame by frame.
- On Ep201's three play routes (to the end of the episode) about 3 minutes of replay per 10 minutes of game.

### Idle phases

- A WalkAnimator idle starts at a random time and speed from the engine's never-seeded second generator, whose state depends on everything drawn since launch ([lua-runtime](../formats/telltale/lua-runtime.md) "The engine's second generator"), so animated objects and their keys differ in phase from the oracle's; normal play keeps its own random start.
- For a comparison, the oracle's phases go into the run: `private/oracle/harness/idle_pins/run.sh <harness script> <out> PIN_AT=<chore>` (both seasons; `idle_pins.lua` as the script's `every` code, `treasure-room.txt` an S2 example) reads, after the frame `PIN_AT` first plays, every live WalkAnimator idle's time, and its time scale from its advance over the next 30 frames across loops (no engine function answers a scale), into `idle_pins.json`.
- `debug_run.dart --pin-idles=<idle_pins.json>` sets them after the frame the run's log first shows that chore start, into every idle the run started at random ("Idle Force Start" < 0 with a real "Idle Scale Range"; a dialog's or style's idle starts alike on both sides), and keeps them in the route's start as `idlePins`, which `bootStart` (the tools and the player's `--route`) applies; `--idles-check=<n>` writes the pinned idles' times n frames later beside the harness script's `idle_check.json`.
- In the treasure room's debug start, pinned at `env_orderHallTreasureRoom_intro_cs_Enter_1.chore`, the four random idles (the treasures, the skydome, its clouds, the redstone heart) are within 6e-6 s of the exe's 108 frames later.
- `idlePins` lives only in a run's start, not in snapshots: replay from the boot (`--snapshots=off`) when the target is before the pin's chore.
- A scale read over the first 30 frames after the chore's start can come out a frame short (CaveWonders' gauntlet: 0.961 read, 0.9941 over the next 7,500 frames): check a pin against the exe's time later in the run.
- `--fixed-idles` instead starts every idle at 0 at speed 1 on both sides (the S2g references, where the oracle run starts from the title).

### Drive scripts

- A comparison run past a free walk drives it with the game's own Lua: `debug_run.dart --drive=<file>` takes `[{"at": <Lua expression>, "do": <Lua code>}, …]`, tests the next step's condition after each frame and runs its code when it holds (`input/drive_script.dart`), and keeps the list in the route's start (`drive`), so replays take it too; never in normal play.
- The exe takes the same file as harness `every` code (`research/2026-11-04/s2g1/drive_lua.py`, `DRIVE=<file>` to `run_newgame.sh`); steps quote with `"` only, and `H` (the harness table) is nil in the session, so `if H then H.emit(t) else print(…) end` records on both sides.
- `--window=<w>x<h>` and `--cursor=<x>,<y>` give the run the oracle's window and pointer (1280x720, 0.5,0.5), which the reticle's screen-space selection reads.

### The regression corpus

- `corpus.dart` replays 32 runs and diffs them frame by frame against `main`'s baseline: new games per episode and choice set (`ep101-A` … `ep108-B`, episode_probe routes recorded with `--record`), scripted routes and play-test routes with their stores; data lives in `$MCSM_DATA/corpus/`.
- The fingerprint holds the shown 3D scene, its camera, each shown agent's placement, pose hashes, runtime and dialog events and the audio bridge's discrete commands; cameras compare within 1 mm and 0.05°, agents within 5 mm and 0.2°, poses and events exactly.
- A check reports each run's first divergence per channel and stops 15 game s after it (`--full` plays on); judge "later" lines only after full replays of both sides.
- `--gate` is an 18-run set (about 30 min on the workstation at 16 jobs, about 24 min on the Mac at 4); Mac and Linux fingerprints match.
- A check is chunked: `baseline` (or `snapshots`, for a baseline made without them) writes each run's snapshots every 15000 route frames to `baseline/snaps/<id>/`, with each stretch's cost as one replay alone would take it; `check` cuts the runs there into chunks of at most `--chunk` seconds (600) with every job running and replays all chunks in one pool, longest first, each from its snapshot, comparing from that frame to the next chunk's start.
- A chunk that diverges plays on as a whole run would and a run reports as a whole run would; a run whose snapshots this build can't read (a new snapshot format) replays whole; `--chunk=0` replays whole runs.
- The whole corpus takes about 53 min on the workstation at 16 jobs chunked (113 replays, the longest 12 min), bounded by the total over the jobs; unchunked it took about 84 min, bounded by the 594k-frame play route; a baseline or `snapshots` (full replays) takes about as long as an unchunked check.
- A chunked check compares the same per-frame data, but starts each chunk from the baseline's state: a change whose effect stays hidden from the fingerprint until after a chunk boundary is not seen; `--chunk=0` checks whole runs.
- Run it before handing in anything that touches the game: `dart packages/mcsm_game/tool/corpus_ws.dart check <worktree> --gate` (or `dart run tool/corpus.dart check --gate --jobs=4` locally under the heavy lock).
- Intended divergences go in the coordinator's expected note, one line per run: `<id or glob> [<channels>] # <commit>: why`; the corpus gate fails on unlisted ones.
- The coordinator re-baselines after a landing's divergences are accepted, after a reslice, and after a change to episode_probe's driver (then the new-game routes are re-recorded).
- `corpus.dart diff <a.fp.gz> <b.fp.gz> --all|--at=<frame>` lists every differing stretch (`--from=<frame>` for a chunk's fingerprint, which starts at its snapshot); a divergence reproduces in the player with the run's route from `$MCSM_DATA/corpus/runs/<id>/`.

### The episode check

- `dart run tool/episode_check.dart <n> --reslice=<dir>` (or `--slice=<dir>`) brings up or sweeps an episode in one unattended command: slice status, unresolved files and clip gaps by reason, every file the scripts name that the slice lacks, the boot and recap, the choice hand-over keys for sets A and B, the unbound-name census, every debug-menu entry and new games A and B headless.
- Its free-walk driver handles deaths (checkpoint reload), Peek, crafting, inventory selections, free runs, the end-of-episode popup and the main menu; a puzzle it can't solve gets a hint in `episode_check_hints.json`, not a route.
- `report.md` lists Broken (fix generally, rerun until empty) and To check (explain faithful absences); a real-time player run of a new game is still done by hand.
- Branches (the owner, 2026-11-20, after Ep202's Ride C played the cutscene for another party): a fixed drive proves one path. Before an episode is offered for play, the bring-up lists the logic keys its scripts, dialogs and chores branch on (a choice's outcome, who went with whom, earlier episodes' choices) and the choices that set them, then plays one new game per combination that changes which scenes, cutscene variants or lines follow (the episode probe's choices, or a drive's `LogicSet` at the split), and checks each against the exe at least once per branch: the same cutscene sequence and lines, and no line contradicting the party or an earlier choice.
  `mcsm cook <episode> --branches` cooks the episode's keys, choices and conditionals into its `cooked/branches.json`, and `packages/mcsm_game/tool/branch_table.dart` adds the runs that cover each key combination, matched against the exe, in `$MCSM_DATA/evidence/branches/<episode>.json` ([branches](../formats/port/branches.md)).
- The season follows the episode number (1xx S1, 2xx S2).

### The landing gate

- The coordinator cherry-picks the branch onto `main` in the landing worktree and runs the gate with an idle mirror's name.
- The gate (`land-gate-corpus.sh <mirror name>`, for every landing) refuses a tree with nothing beyond `main`, runs the code checks below (under a minute; the first failure ends the gate), then three chains side by side: the Dart suites (default mcsm_audio, mcsm_chore, mcsm_runtime, mcsm_look, mcsm_game; `GATE_DART` replaces the list); the regression corpus on the workstation; and the app chain (clippy, the mixer crate's `cargo test`, the build mirror's sync, `mcsm_audio_out`'s tests, the Flutter packages' analysis, the player's tests, a release build, the real-time isolate integration test, `mcsm_look_scene`'s tests). A chain stops at its first failure and the others start no new step; the chains' logs follow one another in the output, and `GATE OK` comes only when all three passed (about 7 minutes without the corpus, about 20 with it; 15 and 28 when the steps ran one after another).
- The corpus runs unless the landing provably cannot change it (`corpus-same.sh`): the corpus tool compiled at `main` and at the landing's head gives the same tree-shaken AOT kernel (the compiler keeps exactly the code the tool can reach, deterministically; both commits compile at one path, in 3 s each), and no changed file is one the compiler does not see (native code the sim loads, pubspecs, build hooks, scripts). A renderer-only or player-only landing is skipped with that proof in the log; `CORPUS=always` runs it regardless. `land-gate.sh` alone runs no corpus and warns when the proof fails.
- A branch whose corpus run diverges on purpose lists it in its expected note.

### Code checks

- All run from the repository root after `dart pub get` as `dart tools/lint/lint.dart <lint>`, in seconds except clippy's first build. Each prints its usage with `--help`. Run them before handing in. A tree linked to a prismarine worktree with `dart tools/pin.dart link` runs the lints of that worktree.
- `code_shape` checks our code under `packages/`, `apps/` and `tools/` (not `third_party/`, runner scaffolding, golden or generated files): files over 1,000 lines fail and over 500 warn; exe addresses cited in comments or strings, history in comments (dates, run ids, agent and branch names, commit hashes, narrative, plan/report/memory/research pointers, "the user") and comment blocks over 12 lines (a header: 20) are counted; functions over 150 lines warn.
- An exe address is an `[EXE …]` tag, a disassembler name (`sub_…`) or a 6–9 digit hex number where GameApp.exe, Minecraft2.exe or a DLL loads (0x401000–0xefffff, 0x140001000–0x14fffffff, 0x10001000–0x10ffffff), not 4 KiB aligned and not one repeated digit; hex literals in code are values and don't count.
- `analyze` runs `dart analyze` at the workspace root (every pure-Dart package), `dart analyze` in each resolved Flutter package (`--flutter-root=<mirror>` in the gate), `cargo clippy --all-targets` per crate, and `dart format`/`cargo fmt` as checks; `--apply-format` formats in place. A check that it cannot run, such as a Flutter package without `flutter pub get` or a crate whose cargo fails, fails the lint unless `analyze.allowed_skips` in `tools/lint/config.yaml` lists it. mcsm lists none.
- Every package's `analysis_options.yaml` includes `tools/lint/analysis/dart.yaml` or `flutter.yaml`: `package:lints/recommended` or `flutter_lints` plus the rules in `rules.yaml` (unawaited futures, open sinks and subscriptions, a few zero-cost guards, and the tree's directive order, quotes and final locals); the build mirrors sync `tools/lint/analysis` with the packages.
- Both are ratchets: `code_shape` lets no file over 1,000 lines grow and no package's comment counts grow (per package, so verbatim moves between files pass); `analyze` lets no package's count per diagnostic code grow; both fail on new violations, print when counts went down, and `--update-baseline` rewrites the baseline only when nothing grew (`code_shape --update-baseline --allow-moves` for a move between packages, `--force` for a commit same_code proves layout-only, as formatting adds lines).
- `alloc` lists the places per-frame code allocates ([design](../superpowers/specs/2026-11-16-allocation-lint-design.md)): it resolves the pure-Dart workspace with `package:analyzer` and walks every call from the frame's entry points in `tools/lint/alloc_roots.txt` (an instance call reaches the overrides in the receiver's subtypes, a closure's body belongs to the function making it, a tear-off makes its target reachable; a call through a function value is followed no further). Kinds: `new`, `literal`, `string`, `closure`, `box`, `iterate`, `async`, `dynamic`, and `sdk` for a `dart:` member `tools/lint/alloc_sdk.txt` has no verdict on. `// alloc: <reason>` accepts a place, `// alloc-cold: <reason>` above a function ends the walk there, `// alloc-setup: <reason>` says a function runs once and only its closures per frame. `--list[=<kind>]`, `--summary`, `--why=<file>:<line>` (the calls from a root), `--sdk-unknown`. A ratchet on `tools/lint/alloc_baseline.json` (per package and kind); it does not see the Flutter packages yet (the runner, the player), and it takes ~30 s.
- `same_code <base> [<head>] [--each]` proves a range changes only comments, whitespace and docs in Dart, Rust and C-like files, by comparing token streams; layout from `dart format`, `cargo fmt` and `dart fix` for directive order and quotes passes, any other change (or a file of another type) fails; such a landing skips the corpus.
- The gate runs `dart pub get` and `dart tools/pin.dart check`, which fails unless the pinned commit is in prismarine's `main` and pub resolved the tree to it. Then it runs privacy (`--strict`), links, the docs index, code_shape, alloc and analyze (Dart and format), then the Dart suites, clippy and the Flutter analysis in the land tree in place of the player-only `flutter analyze`. The tests of the lints run in prismarine's gate.

### Test data

- A pure test runs on any checkout: it reads the repository alone, its sources and the fixtures in the packages' `test/fixtures/`.
- An install test reads the player's own game installs (`MCSM_S1`, `MCSM_S2`, tag `gamedata`) or the game folder converted from them (tag `slicedata`), and skips with the reason when they are absent.
- No test reads `$MCSM_DATA/evidence`, `research` or `reference`. A value measured on the oracle is a committed fixture beside its test, our own numbers with a source tag that gives the oracle run and the research script that derives the fixture from the private capture (`dsp109_test`, `s2_enlighten_data_test`, the preshader tests, the `mcsm_enlighten` crate's stage tests).
- A fixture holds numbers and names, kilobytes and not megabytes: no meshes, textures, audio, game Lua, dialog text or frames. A value made of game content is read from the installs or the game folder at test time, as the preshader tests read the game's programs by a key; a long run of the exe's values is kept as samples or hashes.
- Our own reference runs are fixtures too: the recorded route and the exe's events of the same drive, without subtitle text and with the save slot's dialog nodes as hashed runs ([research/2026-12-02/references](../../research/2026-12-02/references/README.md)).
- Random inputs of an oracle run come from a generator the test repeats draw for draw (`research/2026-11-03/s2h4/portable_rng.py`), and the fixture keeps only the exe's results.
- A capture that a research script reads is one archive, `evidence/<capture>.zip` with the folder's paths inside ([research/2026-12-02/evidence](../../research/2026-12-02/evidence/README.md)), and the script that makes the capture writes the archive.
- A prune of `$MCSM_DATA/evidence` keeps every folder and archive that code, a research script or a doc gives by path, whole.

### Known differences

- Residuals found only by frame comparison are recorded in `docs/known-differences/` (scene, moment, size, evidence), not sent to a new agent.

## How to check it

- After editing a tool here, run it on one episode and compare its report or fingerprint with the previous run's.
- A changed gate script is tested on a no-op landing before use; scripts are never edited while they run.

## Open items

- CI (macOS, Linux, Windows builds, cross-arch checksums, Miri) is paused; re-enable it only on the owner's word.
- Tests that still need private data, against the rule of "Test data": the `mcsm_enlighten` crate's `duster_oracle` needs a RenderDoc capture of the duster pass in `$MCSM_DUSTER_CAPTURE` (Cave Wonders' `cap3` is no longer kept; a new capture and a fixture of its words make it an oracle fixture test), and its `slice_same` reads the `.enl` files extracted from the install into `$MCSM_DATA/s2enl/`. `mcsm_game`'s `season_import_data_test` and the player's `game_menu_data_test`, `menu_delete_data_test` and `save_delete_data_test` read the player's save stores `$MCSM_DATA/saves/default` and `saves/s2` (an S1 slot and an autosave) and skip without them; a store a scripted run makes would turn them into install tests.
- Some captures have no copy left: the RenderDoc state of the `s2r/oracle/<tag>` captures (`st/blob` and part of `st/target`, while the draw lists in `st/frame.jsonl` remain), `s2d1/oracle2/passes`, `s2d1/raw` and `ep201play/sbs` (only `scA_all.png` remains).
  The shockwave quaternions of [particles](../formats/s2/particles.md) (rest2-exit, eid 3307) rest on the values written down from that state.
- Most multi-file folders of `$MCSM_DATA/evidence` are still folders (`s2native`, `ep205b`, `s2r`, `glass`, `e6` hold thousands of files each); packing each capture of them into its archive, with the scripts that read them taught to extract, is the next step of "Test data".
- New-game corpus routes stop where the driver loops (Ep101 Wilderness, Ep103 TheEndMansionLab, Ep104 FarlandsMaze).
- The player doesn't replay a probe route's `probe` lines yet.
- S2's new games with the free-walk driver (`--choices=A --freewalk --combat`, the corpus's 7,200 s), Ep201 to Ep205.
  The driver plays a timed peek (a step every 4 s, the views not yet seen first, back to the middle from a side) and a
  station under an ambient, background or timer beat after 2 s, answers a choice round after a second when it ran out to
  its default before in the scene, backs out of a crafting table that can make nothing and removes a free build's wrong
  blocks by faces it reaches. In a fight it closes in by the walk keys, as `--person` does. It stands on the plates the
  scene script answers (the enabled triggers for Jesse whose Entered callback is the script's own), as `--stand` names
  them. It walks into a dialog trigger only while Jesse has no parent (a chase's bounds agent holds him), and to the
  trigger's middle when its use position may fall outside it (a thin trigger across a way). The fight change leaves S1
  as it was: FarlandsMaze, SorenCourtyard104Destroyed, CreepyGraveyardTrap, Ep108's spleef and Ep101's Wilderness give
  the old driver's deaths, stalls and scenes on the same frames (S1's Jesse has no `Combat Character - Active Target`).
  While the `--prefer` queue holds entries, the agents it names are used only through it. A puzzle's pieces then wait
  for their turn and stay as laid. `episode_check_hints.json` gives Ep201's, Ep203's and Ep204's puzzles their
  documented `--prefer`. Ep203 plays from the recap to the main menu at 6,222 s. Ep204 plays from the recap to the main
  menu at 5,104 s with two deaths. Ep205's montage, alone, reaches the control center at 276 s after one death; Ep205
  was not run again whole. Where the runs stop: Ep201 in SeaTempleInteriorCenter from 6,173 s (the door opens it at
  6,082 s; the probe ends the run at 6,569 s), Ep202 in Ride A from 3,642 s (a death every ~145 s). Ride A's item frames
  want spider eyes on frames 1, 3 and 5 (the conditional that opens the chest compares the five frames' keys to eye,
  diamond, eye, diamond, eye); the free walk has no reader for such a goal and the corpus's runner passes no `--avoid`
  or `--prefer` beyond the hints. The sea temple's door wants dark prismarine, sea lantern, sea lantern, dark
  prismarine, dark prismarine in slots 1 to 5 (SeaTempleInterior.lua's `kDoorPuzzleSolution`), the order Ep201's hint
  lays. In SeaTempleInteriorCenter the free walk cycles the four flights' stair triggers, the runes, the terminal and
  the artifact talk; not looked into or compared with the exe. Ride A's script error at its first reload (build.lua:745
  in UpdateProp) is the shipped Lua's own path: WonderlandRideA.lua sets the statue's "Free Build - Load" on a loaded
  game once "2 - Completed Statue" is set, the loaded blocks raise "Free Build - Number of Blocks", its OnBlocksChanged
  finds the design matched and calls Build_OnComplete. SaveData's `agent or mBuildAgent` is then nil with no build open
  (the log prints an empty agent name before the error). Not compared with the exe. The probe's camera-at-origin check
  skips frames under an opaque `ui_overlay`: the recaps' scene switches (Ep202 at 16.2 and 25.0 s, Ep203 at 23.3 and
  35.6 s) and Ep201's treasure room after cs_getSword_9, where `cam_cutsceneChore` glides to the origin under the
  scene's camera idle in Minecraft2.exe as in the port, lie under the fade's black (the exe's frames black, the port's
  overlay at alpha 1; the port's picture not rendered, Ep202's 66.6 s not checked). Still reported and not looked into:
  Ep203's PrisonOffice at 826 s (15 frames, a cutscene) and PrisonMushRoom at 2,089–2,097 s (three times, in Navigate).
- The person autopilot (`--human --person`, with `--combat` for fights) walks along the walk boxes' path to a trigger or
  an agent and works along a wall it is held against. A walk ends when the path left stops falling for 8 s or the goal
  is off the walk boxes Jesse is on. A target off the boxes is passed over until Jesse is on other boxes. A dot, a beat,
  a fight or a cutscene on the way pauses a walk. A beat that shows a dot lets the person use it. It plays Ep102's
  Soren interior to the next-time-on scene at 489 s and the main menu at 809 s, past the closing credits that the stall
  checks count as activity. In Ep108 the spleef's in-world prompts are answered, the person presents items at the
  inventory station and `adv_snowyVillage` opens at 652 s. In Ep104's FarlandsMaze the vines station's Climb dot is
  clicked within its 8 s, the maze top is walked to the jump-down at 517 s, the barge's flint and steel is used within
  its 5 s and `adv_farlandsCottage` opens at 960 s with no death. A choice is clicked 1.5 s after its buttons show.
  GameDialog.lua enables the choice input only once `ui_dialog_mouseShow` has played. A click inside the show does
  nothing, in the exe as in the port. Ep201's statue build counts as activity for the stall check. The builder clicks
  only where Build.lua's preview stands at the missing block, or the cursor is on the block to remove, and aims only at
  faces turned to the camera and not behind another block. When a round places none it turns the orbit camera
  (OrbitCam.lua's arrow keys). It places 96 of the design's 107 blocks with no wrong block and is done at 491 s. S1's
  keyed QTEs are answered since the autopilot knows S1's prompt agents: in 600 s, Ep104's SorenCourtyard104Destroyed
  goes on to the Witherstorm's interior and Ep106's CreepyGraveyardTrap to the next-time-on scene with no death,
  against 39 and 16 deaths with the old prompt check. The watchdog's camera-near-the-origin notes in the spleef at
  58.0 s and in Ep102's next-time-on at 540 s are real shots of scenes built around the origin. The spleef's is one
  frame of a chore camera moving about 45 m/s through it. The next-time-on's is a held key of `cam_cutscene` in
  `bg_nextTimeOn_cs_Enter_linearBlocker01.chore` (0.690, 0.371, −0.044). Open: the statue's last 11 blocks, at the
  back row and the top, show no face the builder reaches within the orbit camera's limits.
- The code-check baselines go down with the restructure's code phases: one formatting commit (`analyze.dart --apply-format`, proven layout by same_code), `dart fix --apply` per package for the fixable lints, then splits and comment cleanup per package group; exe addresses fail outright once phase 5 has cleaned them.

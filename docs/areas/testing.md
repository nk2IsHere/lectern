# Testing: unit suites, the D1 reference, routes, the corpus and the gate

## What it is

Changes are proven by layers of checks: package test suites, the treehouse D1 reference, exact route replays with fingerprints, the regression corpus over every episode, the episode check for bringing up and sweeping an episode, and the landing gate that runs before anything reaches `main`.
CI is paused, so the local gate on macOS is the only automatic check.

## Code

- Package tests: `dart test` (pure Dart) or `flutter test` (Flutter packages and the player) in each package; tags `gamedata` (needs `MCSM_S1`/`MCSM_S2`), `slicedata` (needs live slices, `$MCSM_EP10<n>_SLICE`), `oracle` (needs the reference Lua build).
- `apps/mcsm_player/tool/d1_check.sh` — the D1 reference: `make <dir> [<player>] [<source tree>]` and `compare <ref> <new>`.
- `packages/mcsm_game/tool/` — `route_check.dart`, `route_bench.dart`, `route_audio.dart`, `corpus.dart` (+ `corpus.json`, `corpus_ws.sh`), `episode_check.dart` (+ `episode_check_hints.json`), `episode_probe.dart`, `cut_probe.dart`, `snap_check.dart`.
- The gate scripts are the coordinator's: `land-gate.sh` and `land-gate-corpus.sh` run from the coordinator's directory under `data/work/`, with versioned copies in the private repo (`private/gate/`) that will replace them.

## How it works

### The D1 reference

- D1 is the treehouse opening: scene open through the first choice, captured at 24 times with the footage's pick (`tool/d1_pick.json`) and the fixed time seed 1793318400.
- A reference holds the frames, `events.jsonl`, `audio.wav`, `route_bench seed --until=40 --fingerprint` of the same scene, the slice's manifest hash and the commit; `compare` byte-compares them and gives the pixel share of differing frames.
- The current reference is `$MCSM_DATA/reference/d1/6b38a813/` (main's build on the 2026-11-02 treehouse slice); make a new one with main's build after a landing that changes D1 or a reslice; references from another slice or seed don't compare.
- D1 was accepted against public footage: 19 of 22 frames register at s = 1.000 ± 0.005 with the chore-aligned offset (`research/2026-10-11/sp3f/accept.py … auto`); the three others are footage artefacts, checked against frame-exact exe captures instead.

### Routes and replays

- Every player run records `route.jsonl`; a route replays exactly on the build and slice that recorded it ([player](player.md)).
- `route_check.dart <route> <dump dir>…` replays headless and compares the game with each dump's `state.json`; `--compare-events=<run>/events.jsonl` prints the first line where the replay leaves the run; `--watch` tracks agents and keys in a window.
- `route_bench.dart <route> [--from= --until=] --fingerprint=<file>` writes per-frame chore-output hashes, the event log and placements; `cmp` two builds' files to prove a change does nothing.
- To see a reported moment as the reporter saw it, replay on the run's commit (`git worktree add --detach <dir> <commit>`); to see where today's code forks, use `--compare-events`.
- All three tools start at the latest snapshot before their target; `--snapshots=off` replays in full (needed when a fix acts before the snapshot).
- Episode-end and main-menu bugs usually come from `Menu_EndEpisode` → Credits → `Game_EndEpisode`; start there.

### The regression corpus

- `corpus.dart` replays 32 runs and diffs them frame by frame against `main`'s baseline: new games per episode and choice set (`ep101-A` … `ep108-B`, episode_probe routes recorded with `--record`), scripted routes and play-test routes with their stores; data lives in `$MCSM_DATA/corpus/`.
- The fingerprint holds the shown 3D scene, its camera, each shown agent's placement, pose hashes, runtime and dialog events and the audio bridge's discrete commands; cameras compare within 1 mm and 0.05°, agents within 5 mm and 0.2°, poses and events exactly.
- A check reports each run's first divergence per channel and stops 15 game s after it (`--full` plays on); judge "later" lines only after full replays of both sides.
- `--gate` is an 18-run set (about 30 min on the workstation at 16 jobs, about 24 min on the Mac at 4); the whole corpus takes about 100 min; Mac and Linux fingerprints match.
- Run it before handing in anything that touches the game: `packages/mcsm_game/tool/corpus_ws.sh check <worktree> --gate` (or `dart run tool/corpus.dart check --gate --jobs=4` locally under the heavy lock).
- Intended divergences go in the coordinator's expected note, one line per run: `<id or glob> [<channels>] # <commit>: why`; the corpus gate fails on unlisted ones.
- The coordinator re-baselines after a landing's divergences are accepted, after a reslice, and after a change to episode_probe's driver (then the new-game routes are re-recorded).
- `corpus.dart diff <a.fp.gz> <b.fp.gz> --all|--at=<frame>` lists every differing stretch; a divergence reproduces in the player with the run's route from `$MCSM_DATA/corpus/runs/<id>/`.

### The episode check

- `dart run tool/episode_check.dart <n> --reslice=<dir>` (or `--slice=<dir>`) brings up or sweeps an episode in one unattended command: slice status, unresolved files and clip gaps by reason, every file the scripts name that the slice lacks, the boot and recap, the choice hand-over keys for sets A and B, the unbound-name census, every debug-menu entry and new games A and B headless.
- Its free-walk driver handles deaths (checkpoint reload), Peek, crafting, inventory selections, free runs, the end-of-episode popup and the main menu; a puzzle it can't solve gets a hint in `episode_check_hints.json`, not a route.
- `report.md` lists Broken (fix generally, rerun until empty) and To check (explain faithful absences); a real-time player run of a new game is still done by hand.
- The season follows the episode number (1xx S1, 2xx S2).

### The landing gate

- The coordinator cherry-picks the branch onto `main` in the landing worktree and runs the gate with an idle mirror's name.
- `land-gate.sh` refuses a tree with nothing beyond `main`, then runs the Dart suites (default mcsm_audio, mcsm_chore, mcsm_runtime, mcsm_look, mcsm_game; `GATE_DART` replaces the list), the mixer crate's `cargo test`, `mcsm_audio_out`'s tests, `flutter analyze`, the player's tests, a release build, the real-time isolate integration test and `mcsm_look_scene`'s tests; it prints `GATE OK` only at the end.
- Branches that touch the game also pass the corpus gate with their expected note; docs-only landings skip the corpus with a stated reason.
- The privacy check and the size and comment lint join the gate in restructure phase 3.

### Known differences

- Residuals found only by frame comparison are recorded in `docs/known-differences/` (scene, moment, size, evidence), not sent to a new agent.

## How to check it

- After editing a tool here, run it on one episode and compare its report or fingerprint with the previous run's.
- A changed gate script is tested on a no-op landing before use; scripts are never edited while they run.

## Open items

- CI (macOS, Linux, Windows builds, cross-arch checksums, Miri) is paused; re-enable it only on the owner's word.
- New-game corpus routes stop where the driver loops (Ep101 Wilderness, Ep103 TheEndMansionLab, Ep104 FarlandsMaze).
- The player doesn't replay a probe route's `probe` lines yet.
- Snapshot sharding to bring the long corpus runs down.

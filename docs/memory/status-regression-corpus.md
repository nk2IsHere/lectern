---
name: status-regression-corpus
description: tool/corpus.dart — the regression corpus gate: headless new games A/B of Ep101–108, scripted routes and the user's play-test routes replayed and compared frame by frame with a baseline of main (camera, shown agents, poses, events, dialog, audio); first divergence per run; runs on the workstation (corpus_ws.sh) or locally; expected-divergence notes and re-baselining
type: project
---

Since 2026-10-30 (branch `fix-regress1`). The user, 2026-10-29: fixes keep breaking other scenes ("we've been having this a lot lately"). The land gate ran only unit/data tests and the treehouse D1 capture; episode_check's new games only checked that play went on.

**What it is** (`packages/mcsm_game/tool/corpus.dart`, list `tool/corpus.json`, data `$MCSM_DATA/corpus/`, gitignored):
- **Runs:** new games per episode and choice set (`ep101-A` … `ep108-B`: episode_probe with the free-walk driver, `--record` writes the run as a route), scripted routes (`script-ep101`, `script-ep103-A`: the player's input scripts), and the user's play-test routes (`run-<stamp>`, with their user store copied into `corpus/runs/<id>/store`).
- **episode_probe --record=<route.jsonl.gz>:** the InputRecorder's frames plus the driver's own calls into the game under each frame's `probe` (every Lua chunk it runs, reads included, interned in the header's `probeChunks`; `["select", instance, choice]` for its direct choice picks). The replay makes them before the frame. Checked: a replay gives the probe run's event log line for line. The player doesn't replay `probe` yet (InputReplay would need the same three lines in beforeTick; left out while snap1 owns recording.dart).
- **Fingerprint** (one gz line per change, `<frame> <t> <kind> <payload>`): `G` the shown 3D scene (firstDrawn3dScene), `C` its camera (name, world position 0.1 mm, rotation, fov), `A+`/`A-` each shown agent (mesh or character, alive, not hidden, in an active unhidden scene) placed/moved or gone, `P` a hash of every agent's chore pose and absolute pose (exact bits) and `PA` each agent's own hash every 30 frames, `E` runtime events (hitch/held/host left out), `D` the dialog ones, `S` the audio bridge's discrete commands (start/stop/snapshot/pause, no ids).
- **Compare:** both states at every frame: cameras within 1 mm / 0.05° / 0.05° fov, agents within 5 mm / 0.2°, poses and each frame's E/D/S lines exactly. Reports per run the first divergence and the first per channel (scene, camera, agents, poses, events, dialog, audio) with time, scene and what differs; a run stops 15 game s after its first divergence (`--tail`, `--full` plays on).
- **Bit-identical across machines:** a Linux AOT (`dart build cli`) replay and a Mac JIT replay write the same fingerprint (checked on run-20261017-103705), and the workstation's slice copy without media (`*.ogg`, `*.mp3`, `*.png` left out) gives the same results.

**Run:**
```
cd packages/mcsm_game
dart run tool/corpus.dart check [--only=ep106-*,run-*] [--jobs=n] [--expect=<file>] [--full]
dart run tool/corpus.dart diff <a.fp.gz> <b.fp.gz> [--at=<frame>,…]   # two runs; states at dump frames
tool/corpus_ws.sh sync                       # live slices (no media) + corpus -> workstation
tool/corpus_ws.sh check <tree> [--expect=…]  # ship <tree>'s HEAD, build, check on 16 threads, report back
tool/corpus_ws.sh rebaseline <tree> --only=<ids>|--all   # after the coordinator accepts; pulls the baseline back
dart run tool/corpus.dart record [--only=…]  # (re)record new-game routes / re-import play routes
```
The workstation side lives in `/mnt/storagelinux/mcsm/corpus` (container `mcsm-linux-player`, `indocker.sh`, trees/<name>-<commit>, data/converted/s1/slices without media, data/corpus).

**Re-baseline when:** a landing's expected divergences are accepted (`rebaseline --only=<the ids its note lists>` at the new main); after a reslice (the check notes "its slice changed since the baseline": `rebaseline --all` or the episode's runs); after editing episode_probe's driver (re-record the new games: `record --only=ep*`, then rebaseline). `BASELINE.json` holds the baseline's commit and each run's slice identity.

**Expected divergences:** the landing agent writes `data/work/coordinator/expected/<mirror>.txt`, one line per run: `<id or glob> [<channel>,…] # why` (e.g. `ep105-* poses # 5b93d9e8: equal-priority additive layers in mixer order`). land-gate-corpus.sh passes it as `--expect`; a divergence not listed fails the gate.

**Numbers (2026-10-30):**
- Corpus: 32 runs, 3.84 M frames: new games ep101-A (Ep101 has no earlier choices: A = B), 102–106 A and B, 107-A (A and B play the same), 108 A and B; script-ep101, script-ep103-A; 16 play-test routes (Ep101–106). New games are capped where the driver loops (Ep101 1700 s in Wilderness, Ep103 4100 s in TheEndMansionLab, Ep104 2500 s in FarlandsMaze); the others play to the main menu. `$MCSM_DATA/corpus`: runs 338 MB (routes, stores), baseline 570 MB.
- Gate set (`--gate`): 18 runs, 1.28 M frames (the B runs and the long play-test routes are `nightly`).
- Wall: the whole corpus took 100 min on the workstation at 16 jobs (critical path the 594 k-frame Ep105 play-test route, 65 min; the new games 45–56 min each with 16 jobs sharing 8 cores: ~15 ms a frame per job, vs ~2.3 ms a frame for one job on a quiet M2); the gate set 29.8 min on the workstation (16 jobs, shipping and building included) and 23.9 min on the Mac (4 jobs under heavy.sh, the M2 runs a job ~2–4x faster); both checks of the gate set against the workstation-made baseline came back 18/18 same, so Mac and Linux fingerprints match over the whole set. The replay itself is the cost: fingerprinting and the audio bridge add nothing measurable. Snapshot sharding (snap1) is the way to bring the long runs down; the design keeps runs independent (a run is a route + its store), so a shard is a snapshot + the route's tail.
- AOT (`dart build cli`) and JIT run at the same speed; bigger new-gen sizes didn't help.

**First result (baseline 67428fe4 vs main f4f0179c, 2026-10-30):** every run diverged (poses from 0939f422/5b93d9e8 are everywhere). Bisected per landing with per-commit fingerprints and `diff --all`, then side-by-sides (`67428fe4 | main`) of the big stretches. 174517f6 (Location Info capture) broke cutscene and dialog cameras in Ep102 SorenInterior, Ep103 SorenGrinder, Ep104 ForestChasm, Ep105 JungleFortressNight, Ep106 CreepyMansionInterior and moved Jesse out of the Ep106 swamp free run's view, while fixing many one-frame origin pops; 2920ef26 puts several props at the scene origin (the crown's rule) — see the regress1 report. The Ep106 recap's static camera (run 20261029-233917 dump 1) is the same at 67428fe4, at the Ep106 bring-up 7e505ddb and with the 10-27 slice: not a 10-29 regression.

**The divergences regress1 left unjudged (check1, 2026-10-30, Wine oracle):** bisected with per-commit replays (`/mnt/storagelinux/mcsm/agents/check1/bisect.sh`, `at.py` prints an agent's placement at given times per commit), then the exe; side-by-sides (exe | 67428fe4 | main) in `data/work/check1/sbs/final`.
- Ep102 run 20261021-173527 dump 6, Reuben (174517f6): main right. The exe plays `timer_chooseBetweenGriefers_2` over Reuben and, when it goes, puts him back where he stood at its play; 67428fe4 sent him to his scene-file spot (1.759, 0, 0).
- Ep105 run 20261027-213511 t 4358–4778, obj_mineCart and Ivor/Lukas/Milo after `cs_mineCarts_2` (the cart 2920ef26, the friends 174517f6): main right. The exe returns the cart (−13.493, 0.007, 7.806) and each friend to their placement at the chore's play; 67428fe4 left the cart at the bottom of the ride (y −42.9) and sent the friends to their scene-file spots.
- Ep105 same run, dumps 49–52, Skeleton01's bow after `cs_ivorRescue_1` (174517f6): **main wrong**. Replaying the run's chore order in the exe, the bow ends identity-attached to Skeleton01's hand (67428fe4's result, within 1 cm); main puts back its pre-chore local transform, 94.6° turned. Handed to loc1; the bow is not on screen at the four dumps.
- Ep107 ep107-A t 1660–1752, 18 townspeople after `amb_dodgeTownspeople_1_1` (174517f6): **main wrong**. The exe re-attaches them to `group_townspeople` at their scene-file local transforms; at 1660.7 and along their walk (1680) the exe's positions equal 67428fe4's to the millimetre. 174517f6's capture takes the attachment from E (the chore's detached value) and re-captures at the chore's second play, so Townsperson09/12/17 stay at their group-local transforms as world positions near the scene origin. Handed to loc1.
- Ep108 ep108-A arenaSpleef, Red01 at 148.9 and the redstone heart at 739.8 (174517f6): main right. The exe starts `amb_gamesBegin_1` with Red01 at (8.707, 0.168, 3.800), main's value bit for bit; `cs_negotiateTerms_15` shows the heart where `cs_negotiateTerms_1`'s absoluteNode left it (0.013, −0.387, 0.363), main's value.

**How to apply:** before landing anything that touches the game (sim, chore engine, runtime, Lua bindings, slicer output), run `corpus_ws.sh check <your worktree>`; read every divergence; explain the intended ones in the expected note with the commit; fix the rest. A divergence's frame and time reproduce in the player with the run's route (`$MCSM_DATA/corpus/runs/<id>/route.jsonl.gz`, gunzip; play-test routes play as is, new-game routes need the probe replay).

---
name: status-debug-tools
description: Player debug tools — F1 panel (pause/step/speed, dump+screenshot, skip/restart-at, frame graph, tracer), exact per-run input recordings, --start-at/--route fast-forward; real-time clock is the exe's wall-clock dt (audio follows)
type: project
---

As of 2026-10-13 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-13-player-debug-tools-design.md`. Plan: `docs/superpowers/plans/2026-10-13-player-debug-tools.md`. User decisions: a docked panel, and fast-forward rather than save states.

- **Clock:**
  - Real time steps the exe's frame dt (0x5ab110) from a Stopwatch; the Ticker's timestamps lagged on slow frames.
  - The audio no longer paces the game. Its commands are heard FMOD's ring after the audio position at which they're issued.
- **Recordings:**
  - `InputRecorder`/`InputReplay` (mcsm_game) record per frame the dt, gate, host cursor, keys and posted events.
  - Real-time `os.time` = seed + floor(game clock); the seed is in the route header.
  - Every run writes `runs/<stamp>/route.jsonl`. An app run replays headless to the identical frame and time.
  - A recording is exact only on the build and slice that made it: game-logic fixes or a re-slice (more files for the Lua to find) shift timing, and a free walk then diverges. Checked 2026-10-13: run 20261013-171851 stalled in free walk after the 4f fixes. To revisit beats on a new build, use the golden route with `--autopilot=on` (or `--start-at=chore:…`).
- **Fast-forward:**
  - `fastForwardGame` takes `chore:`, `line:` and `t:` targets, with a route or script and a 1,200 s limit. It runs about 8× real time: the forest walk at 211 s is reached in 27 s.
  - Launch flags: `--start-at` and `--route`. `tool/routes/adv_forestTreehouse.json (the golden route; --start-at uses it by default)` is the free-walk route.
- **Panel** (F1): pause/step/speed (audio pauses with the game; at speed ≠ 1 audio plays at 1×), dump (F12), skip forward, restart at (along this run's recording), the frame graph and the tracer.
- **Profiling** (perf spec R2): `--profile=<dir>` (per-frame sections, `load.*`, `gap`, `loop.lag`, summary.txt); `tool/run.sh` runs are unattended (`--background=on`: no focus or pointer, near-invisible floating window, no App Nap, forced frames); `packages/mcsm_game/tool/bench.dart` headless. See [[status-perf]].
- **Build:** `sync.sh` no longer bumps pubspec mtimes. A no-change build takes 22 s, a Dart edit about 38 s.
- **Open:**
  - music restarts from its event start after a skip;
  - save states (declined for now);
  - audio render blocks of 20–44 ms (underruns);
  - Restart-at re-opens the slice, about 10–20 s.

**How to apply:** for a play-test report, ask for the dump folder (state, screenshot and route). `--route=<dump>/route.jsonl --start-at=t:<time>` reproduces it.

Related: [[status-sp4e]], [[status-particles]].

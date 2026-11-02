# Player debug tools

Status: decided 2026-10-13; built 2026-10-13 and extended since (frame recorder, F7 review, window catcher, route host state, D1 reference).

## Decision

Decided 2026-10-13: play-testing gets a control panel docked inside the player window (toggled with F1, not a separate window or browser page), deterministic recordings of every run, and fast-forward to any point instead of save states.

Rulings:

- **The real-time clock is the exe's wall-clock frame dt** (0x5ab110), not audio-paced; audio follows the game.
  Fast-forward and replay depend on game logic never reading audio time.
- **Debug time scale** multiplies the frame dt after the 0.1 s clamp, as the exe's global time scale does (0–10 in the exe; 0.1–8× in the panel); audio keeps playing at 1×.
- **Pause** gives dt = 0 and pauses audio; **Step** advances one 1/30 s frame.
- **Every real-time run is recorded** and replays exactly on the same build and slice.
- **Fast-forward runs the game tick only** (no render, audio, particles or look) to a target, then normal play resumes.
- **F1 and F12 are consumed by the player.** S1's `UI.imap` binds F1/F2 to developer debug toggles, which the panel replaces; F2 still reaches the game.

Alternatives considered: save states (rejected for now: fragile, and not how the exe saves; see the save/load record); an external debug window (rejected: one window is simpler to drive unattended).

## Current design

- **Recordings:** `InputRecorder` / `InputReplay` (`packages/mcsm_game/lib/src/recording.dart`) write `$MCSM_DATA/runs/<stamp>/route.jsonl`.
  - Header: slice, time seed, start (new, continue with a store snapshot, debug entry).
  - One line per frame: dt, focus, host cursor, held keys, posted events (agents by name), and the host's changes to the game between frames (property-view touches, Render Quality).
  - Lua's `os.time` is the seed plus the game clock; the seed is the replayed route's, else `--seed`, else a fixed seed for captures, else the run's start epoch.
- **Fast-forward** (`fast_forward.dart`): targets `chore:<name>`, `line:<text>`, `t:<seconds>`; a route or input script; a 1,200 s limit; about 8× real time.
  A recorded route keeps playing after the target with its own dt and input until it ends; then the window's input takes over.
  Flags: `--start-at=<target>`, `--route=<file>`, `--dump-at=<t>`; with state snapshots, `--start-at=t:` starts from the latest snapshot before the target.
- **Panel** (`apps/mcsm_player/lib/src/app/debug/debug_panel.dart`): pause, step, speed, dump, record frames, skip, restart at (along this run's recording), saves, game state (scenes, chores, agents, Lua threads, dialogs, facts), the frame graph and the tracer.
  It rebuilds at most every 250 ms behind its own repaint boundary.
  Keys while the game area has focus: P pause, `[` step, 1–8 speed only while the panel is open.
- **Dump** (F12, `dump.dart`): `runs/<stamp>/dumps/<n>/` with a screenshot, `state.json` (time, scenes, chores, agents, camera, dialog node, input, log tail), `route.jsonl` so far and a README naming the command that reproduces it.
- **Frame graph:** the last 240 frames, game phases folded into input / scenes / scripts / chores / apply / other, plus bridge, particles, binding, look, paint and Flutter raster time; "other" is split by a loop monitor.
- **Frame recorder** (F6, `frame_recorder.dart`): ~2 s of painted frames as PNGs with UI layers, plus `frames.jsonl` of per-frame look inputs; no cost when off.
- **Review** (F7, `frame_history.dart`, `review_view.dart`): an always-on GPU ring of the last 3 s of shown frames; scrub, mark and save an issue with an exact-replay README (see the frame-history review record).
- **Window catcher** (`--catch`, `glitch_catcher.dart`): the window's own composited frames, for one-frame artefacts that F12 and F7 can't show.
- **Replays:** `packages/mcsm_game/tool/route_check.dart` replays a route headless against dumps or a recorded event log (`--compare-events`).
- **D1 reference:** `apps/mcsm_player/tool/d1_check.sh make|compare` is the "D1 unchanged" check.

## Links

- docs/areas/player.md, docs/areas/testing.md
- docs/superpowers/specs/2026-10-21-frame-history-review-design.md, docs/superpowers/specs/2026-10-29-state-snapshots-design.md, docs/superpowers/specs/2026-10-14-save-load-design.md
- docs/formats/telltale/engine-api/frame.md "The frame", docs/formats/telltale/engine-api/scenes.md "Scene time scale"

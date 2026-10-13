# Player debug tools — design

2026-10-13. Requested by the user during play-testing. The decisions they made are in **Decided**; everything else is a ruling.

## Goal

Make play-testing fast and debuggable:
- a control panel in the player;
- deterministic recordings of every run;
- fast-forward to any point instead of replaying ten minutes by hand.

## Decided (user)

- **Panel:** docked inside the player window, toggled with **F1**. It is not a separate window or a browser page.
- **Skip:** fast-forward. The game's own logic runs headless at full speed to a target, then normal play resumes. There are no save states for now.

## Rulings

- **R1. Clock.** Real time steps the exe's frame dt from a real-time clock (0x5ab110). Audio follows the game; this replaced the audio-paced clock in commit 665dfb5. Fast-forward and replay depend on it, because game logic no longer reads audio time.
- **R2. Debug time scale.** It multiplies the frame dt after the 0.1 clamp, as the exe's global time scale `[0xd892e4]` does (SetTimeScale clamps it to 0–10). The range is 0.1–8×. Audio keeps playing at 1×; a dump notes when sound and picture may disagree because the speed isn't 1×.
- **R3. Pause.** The debug pause gives dt = 0 and pauses the audio stream. The picture still renders, and the panel stays live. **Step** advances exactly one frame of 1/30 s.
- **R4. Recordings.** Every real-time run writes `route.jsonl` next to its `trace.jsonl` in `/Volumes/external/mcsm-data/runs/<stamp>/`:
  - **Header:** the slice path, the time seed, and the time and frame where the run started.
  - **One line per frame:** dt, focus, the host cursor, the held keys, and the input events posted that frame (code, type, x, y, the picked agent by name).
  - **Seed:** the real-time player seeds `os.time` with a fixed value per run (the run's start epoch, recorded in the header), so replays draw the same random numbers.
- **R5. Replay** feeds a recording frame by frame: the same dt, focus, cursor, keys and events, with agents resolved by name. Given the slice, the seed and the recording, the game's event log is reproduced exactly; a test proves it.
- **R6. Fast-forward** (`Session.fastForward`) runs `game.tick` only:
  - No render, no audio bridge, no particles, no look.
  - It stops when the target is reached, the route runs out, or 1,200 game seconds pass.
  - Without a route, frames are 1/30 s with no input: the timed choices take their defaults, and free walk waits.
  - The bridge resumes from the current state afterwards. Music starts from its event start, not mid-track, which is noted in the panel.
  - **Targets:**
    - `chore:<name>`: the next start of that chore;
    - `line:<text>`: a voice line whose text contains it;
    - `t:<seconds>`: runtime time.
- **R7. Restart at.** From the panel, the session is rebuilt in-process (slice, look, audio), then fast-forwarded along a route: by default the current run's own recording up to now, or a route file.
  - **CLI:** `--start-at=<target>` and `--route=<file>`. A route file is a recording (`.jsonl`) or an input script (`.json`).
- **R8. Dump** (button, or F12) writes `runs/<stamp>/dumps/<n>/`:
  - `screenshot.png` (offscreen, current camera, with the overlay);
  - `state.json`: time and frame, scenes (active, hidden, priority, time scale), playing chores (name, time, length, priority, contribution, agents), agents (scene, world position and rotation, visible, attachment), camera, the dialog's current node, focus and cursor, and the last 300 log lines;
  - `route.jsonl` up to now (enough to reproduce the frame with `--route` and `--start-at=t:<time>`);
  - a one-line `README` naming the command that reproduces the state.
- **R9. Frame graph and tracer.**
  - **Frame graph:** the last 240 frames as stacked bars:
    - game phases from `GameSession.onPhase`, folded into input / scenes / scripts / chores / apply / other;
    - the audio bridge, particles, scene binding and look update;
    - raster time from Flutter's `FrameTiming`.
  - **Tracer:** a scrolling, filterable list of the runtime log (chore starts and ends, lines, choices, warnings) and the dev log.
- **R10. Keys.** F1 (toggle the panel) and F12 (dump) are consumed by the player and never reach the game.
  - S1's `UI.imap` maps F1/F2 to `UI_OnButtonDebugButtons` / `UI_OnButtonDebugIcons`, the developer debug toggles, which the panel replaces.
  - F2 still reaches the game.

## Components

- `packages/mcsm_game/lib/src/recording.dart`: `InputRecorder` (hooks `post` and `tick`) and `InputReplay` (`beforeTick` feeds a frame and returns its dt). Pure Dart, tested.
- `apps/mcsm_player/lib/src/app/debug/`:
  - `debug_state.dart`: pause, speed, step, frame timings and the tracer buffer (pure, tested);
  - `dump.dart`: the state dump;
  - `debug_panel.dart`: the widget;
  - `fast_forward.dart`: targets and the loop.
- `Session` gains `fastForward`; `realtime_mode` gains the panel, the dt scaling, the recorder and `restartAt`.

## Testing

- Recording round-trip: a scripted headless run is recorded, then replayed, and the event logs and Jesse's final position match.
- Fast-forward targets: `chore:` and `t:` on the treehouse slice.
- Debug state: the time scale and step arithmetic, the frame graph's phase folding, and the tracer filter.
- The player builds; a manual check of the panel follows.

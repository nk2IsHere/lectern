# Player debug tools — implementation plan

**Goal:** the F1 debug panel, per-run recordings with exact replay, fast-forward and restart-at, dumps, frame graph and tracer.

**Spec:** `docs/superpowers/specs/2026-10-13-player-debug-tools-design.md`.

**Execution:** native (inline). Each task ends green on its tests and is committed.

## Global constraints

- Data goes only under `/Volumes/external/mcsm-data/`. Commits carry the Co-Authored-By line.
- Flutter builds and tests run on the toolchain image (`apps/mcsm_player/tool/sync.sh`). Close every player window after a run.
- Game logic stays the exe's. The tools only drive input, dt and observation.

## Tasks

### T1. Recording and replay (`packages/mcsm_game/lib/src/recording.dart`)

- **`InputRecorder(session)`:**
  - collects every event `post` queues in a frame; `GameSession` gets an `onPost` hook;
  - `frame(dt)` writes one record per tick: `{dt, focus, cursor, keys, events:[{code,type,x,y,agent}]}`, with a header `{slice, seed, t0, frame0}`;
  - `toJsonLines()`, plus an append-to-file sink.
- **`InputReplay(records)`:** `beforeTick(session)` sets focus, host cursor and keys, posts the frame's events (agents by name), and returns the dt; null when the recording is exhausted.
- **Test** (`recording_data_test.dart`): play the free-walk script from frame 4900 to 175 s while recording, then replay from a fresh boot with the same seed. The chore/line logs from 163 s on are equal, and Jesse's position is equal.

### T2. Debug state (`apps/mcsm_player/lib/src/app/debug/debug_state.dart`)

- `DebugState`:
  - `paused`, `speed` (0.1–8), `stepOnce`;
  - `dt(frameDt)`: 0 when paused, 1/30 on a step, else `frameDt × speed`;
  - `FrameSample` ring (240): phase ms by group, raster ms;
  - the tracer buffer (2,000 lines) with a filter.
- Unit tests for each.

### T3. Fast-forward (`debug/fast_forward.dart`, `Session.fastForward`)

- `Target.parse('chore:…' | 'line:…' | 't:…')`.
- `Session.fastForward(target, {InputReplay? route, limit = 1200})`:
  - loop `game.tick(route dt or 1/30)` without the bridge, particles or look, until reached or the limit;
  - then `binding.apply`, plus one bridge update.
- Route files: `.jsonl` → `InputReplay`; `.json` → `InputScriptRunner`.
- **CLI:** `--start-at`, `--route`.
- **Data test:** `chore:env_forestTreehouse_cs_forestWalk_1.chore` along `forestwalk.json` is reached at about 211 s.

### T4. Dump (`debug/dump.dart`)

- `state.json` per spec R8, `screenshot.png` via `renderOffscreen`, `route.jsonl`, `README`.
- Unit test: the state JSON from a booted session has the expected keys and the playing chores.

### T5. Panel and wiring (`debug/debug_panel.dart`, `realtime_mode.dart`)

- F1 toggles the docked panel (360 px, right), and F12 dumps; both keys are consumed.
- **Controls:** pause, step, speed slider, dump button (shows the path), skip-forward field (chore names autocomplete from the slice's chore records) with "Skip forward" and "Restart at", the frame graph (CustomPainter) and the tracer list (filter field).
- **Real-time loop:** uses `DebugState.dt`, pauses audio (`AudioOutput.setPaused`), times the phases and steps, records the route, and seeds the time from the start epoch.
- **Restart at:** dispose the session, open a new one (same args), fast-forward along the current route to the target, swap it in.

### T6. Docs and status

- A status memory and the `CLAUDE.md` line; a README note in `apps/mcsm_player` (keys, flags).

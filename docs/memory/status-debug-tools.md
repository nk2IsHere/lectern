---
name: status-debug-tools
description: Player debug tools — F1 panel (pause/step/speed, dump+screenshot, skip/restart-at, frame graph, tracer), F7 review (frame history ring, marks, issues), F6 frame recorder (PNGs + per-frame look inputs), exact per-run input recordings, --start-at/--route fast-forward; real-time clock is the exe's wall-clock dt (audio follows)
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
  - **What else a route carries (2026-10-29, fix-replay5):** a frame line's `host` holds the changes the player made to the game between frames: touches (the player's copy of the game made a property view or agent set on a read; the sim makes it too, and which agents have views decides what the attachment scan reads) and Render Quality changes. The replay makes them before that frame; a real-time replay drops the live ones while the route plays. The player's draw no longer resolves world texts: the tick's own resolve of shown texts (session.dart, the render step) is the only one, so what the player has loaded, and when, can't move the game.
  - **Checked on run 20261027-213511** (Ep105, recorded on bd1c74da): replayed headless on bd1c74da, all dumps 1–46 come back `same`, and the event log to 4990 s is identical line for line (43,988 lines) except the dialog `instance` ids of 158 choice lines, off by 1–29: the player's draw-side text resolves (a dialog evaluation each) had moved the instance counter in real time. Nothing else in that run depended on real-time timing (speed changes, the 3× span, loads, the isolate). Since fix-replay5 the draw doesn't resolve, so real time and headless agree on the ids too. Checked: a real-time replay of that route on fix-replay5 (`--start-at=t:4865 --until=4995`, the isolate sim, preload on; run 20261029-200922) and a headless replay of the route it recorded have the same event log line for line, dialog ids included (44,796 lines, four timed choices in the real-time stretch); the treehouse D1 capture keeps its frames and audio byte-identical, and its first choice's instance id goes 12 → 11 (the player's layout no longer resolves hidden UI texts).
  - **Old routes on today's code:** a game-logic change forks the run where it first acts, legitimately. Run 20261027-213511 on main 67428fe4 forks at t 0.016 s (audio5's ce882aef: hidden agents start no base layers, so fewer idles start and the random idle start times differ from then on); its dialog and choices still play through, but Ep105's adv_newWorld then has no falling mobs before 4980 s (the exe agrees: Wine oracle, group_mobs hidden, no mobsFall at cs_splashdown_13 3.70 s). To see a user's moment as they saw it, replay headless on the run's commit (`git worktree add --detach <dir> <commit>`, then route_check there); to see where today's code forks, `route_check --compare-events`.
  - A recording is exact only on the build and slice that made it: game-logic fixes or a re-slice (more files for the Lua to find) shift timing, and a free walk then diverges. Checked 2026-10-13: run 20261013-171851 stalled in free walk after the 4f fixes. To revisit beats on a new build, use the golden route with `--autopilot=on` (or `--start-at=chore:…`).
- **Fast-forward:**
  - `fastForwardGame` takes `chore:`, `line:` and `t:` targets, with a route or script and a 1,200 s limit. It runs about 8× real time: the forest walk at 211 s is reached in 27 s.
  - Launch flags: `--start-at` and `--route`. `tool/routes/adv_forestTreehouse.json (the golden route; --start-at uses it by default)` is the free-walk route.
  - The F1 god mode switch (2026-10-18, `fix-ghastqte`) shows the value that was asked until the game's snapshot echoes it (or for 3 frames, when a replaying route keeps its own). It used to show only the snapshot's value: a flip showed the old state for the two pipelined frames and, while paused, for good, so the switch seemed not to take. The op itself reaches the game with the next frame (paused: after unpause), and the route records it. The autopilot switch already kept the asked value.
  - A recorded route (`.jsonl`) keeps playing after the fast-forward (2026-10-16, branch fix-replay): each sim tick plays the route's next frame with its recorded dt, host state and events, whatever dt the player asked for, so real time shows the run's own frames. The window's keys, pointer, focus and god mode are dropped until the route ends (logged as `route: its last frame plays at …`); then the window's input takes over. Before, real time stopped replaying at the fast-forward target: a replay from before a click missed it and a free walk stood still. A panel "Restart at" along this run's recording still plays live from its target.
  - The fast-forward runs the autopilot only past the route's end: the route already holds the run's presses.
  - `--dump-at=<t>`: the sim writes an F12-like dump (state, route, no screenshot) at the frame that reaches t.
  - Captures take `--start-at` (fast-forward first; `audio.wav` starts there) and apply a `--route`'s frames, on the route's seed and clock.
  - The first real-time frame after a fast-forward loads the scene (about 3 s of wall time in TownFair); a replay steps the recorded dt through it, but an F6 recording started at the same moment shows the stall. Start a few seconds earlier.
  - `packages/mcsm_game/tool/route_check.dart <route.jsonl> <dump dir>…` replays a route headless and compares the game with each dump's `state.json` at its frame (time, scenes, chores and their times, placement, log tail; `--track=<agent>:<file>`, `--events=<file>`, `--preload`).
    - `--compare-events=<run>/events.jsonl` compares the replay's whole event log with the recorded run's, line by line (time, type and every field; the real-time-only `hitch`/`held`/`host`/`warning` lines left out), and prints the first line that differs with the lines before it: where the replay left the run. Without dump dirs the whole route plays (or to `--until=<t>`). `--ignore=instance` for runs recorded before 2026-10-29. `--watch=<from>:<until>:<agent>,…[:<key>,…]` prints the agents' hidden flag, base layers and the given keys whenever they change in that window.
  - Checked 2026-10-16 on run 20261015-185315 with sp4 73089de: real-time replays (`--route=<dump>/route.jsonl --start-at=t:<T−20> --dump-at=<T>`) reach the user's state at dumps 10, 24 and 40, and the same state as the headless replay at dumps 5 and 58. Dumps 5, 53 and 58 differ from the user's because game logic changed after that run (565c174 the backstage lever at 547.6 s; an emitter Axel carries is detached at 2566 s; 9672cd1 the templeHubNight dummy at 2474 s). A route is exact only on the build and slice that recorded it.
- **Panel** (F1): pause/step/speed (audio pauses with the game; at speed ≠ 1 audio plays at 1×), dump (F12), record frames (F6), skip forward, restart at (along this run's recording), the frame graph and the tracer.
  - Sections collapse; the left edge drags to resize.
  - The panel rebuilds at most every 250 ms (each frame while paused, at once after a panel action) behind its own `RepaintBoundary`; rebuilt every frame it halved TownFair's frame rate (2026-10-15, [[status-perf]]). `--panel=on` opens it at start (profiling).
  - Player keys (game area focused; no S1 imap binds them): P pause, [ step (held repeats), 1–8 speed n× **only while the panel is open** (2026-10-28, fix-audio5: bare digits had set the user's game to 2–5× in play, a finger slipping from W/A/S/D onto a digit, run 20261027-213511; with the panel closed digits go to the game, which binds none). A speed other than 1× shows a "speed n×" badge over the game.
  - While the panel is open, Lua cursor warps don't move the OS pointer, so it can leave the game.
  - Game state (`debug/game_info.dart`, every 250 ms or every step when paused): scenes, chores, agents, Lua threads (wait flags + `file:line fn` frames), dialogs, choices (from the event log), facts, input, movement.
  - Facts are the `logic_*` agents' keys owned by their runtime set. Names come from the slice's Lua string constants, flow Symbols and `symbols.json`; keys only our boot writes stay hex.
- **Frame recorder** (2026-10-15; `debug/frame_recorder.dart`): F6, the panel's "Record frames (F6)" or `--record-frames=<t>[:<s>]` records the next ~2 s (wall clock) into `runs/<stamp>/frames/<n>/`.
  - `NNNN.png`: each painted frame, half size and at most 1280 wide. `NNNN.ui<i>.png` (2026-10-16): each UI scene drawn over it, in draw order, from its own surface (the 3D frame's copy holds no UI: an earlier "arrow logged visible but not drawn" was this). Layers count toward the 240 images. A GPU copy of the swapchain image is made per paint; read-back and PNG encoding (two worker isolates, zlib level 1) start only after the recording, so the recorded frames keep their timing. At most 240 images are kept per recording.
  - `frames.jsonl`: one line per game tick. It holds `t`, `frame`, `dt`/`wall`, `presented` (false while RenderDelay holds), `painted`/`png`/`paced`, the camera (eye, forward, up, fovY), every light's keys, position and direction, and `objects`.
    - `objects` covers each shown, non-lightmapped look object in the camera's frustum: centre and radius, `reused` (perf A2 solve reuse), `prevSlot0`, probe cell, slots (light, fade, lit), the 9 SH, sSHMin, the packed constants, `mismatch` (a packed key its material doesn't hold) and `sharedWith` (another object writing one of its materials).
    - The paint adds `shadow`: the casters drawn (atlas tile order), the light, each drawn caster's fit, and `paintMismatch`.
  - Not recording costs nothing: the hooks return at once.
  - Cost while recording: a full-size GPU copy per frame. Wilderness at 1800×1039, unattended: median frame 26.7 ms (31.0 ms without recording), p95 89 ms (39 ms without). The spikes are presumably the per-frame copy texture allocations (INFERRED).
  - The status line shows in the panel only. A rebuild of the player repaints the scene, so during a RenderDelay hold it would show the held frame.
  - Analysis helpers are not in the repo; frames.jsonl is plain JSON.
- **Frame history and review** (2026-10-21; spec `docs/superpowers/specs/2026-10-21-frame-history-review-design.md`; `debug/frame_history.dart`, `debug/review_view.dart`, `debug/issue.dart`):
  - **The ring:** always on. It keeps the last 3 s of shown frames (`--history=<s>`, `0` off) on the GPU: up to 120 entries a second (the player draws a new frame per display refresh), 640×360, ~0.9 MB each, textures made as it fills (~330 MB at most).
  - **What goes in it:** each entry is the 3D image with every UI scene blended over it (FullscreenVertex + CopyFragment blits after the render). Nothing is read back while playing. Repeats (paced or held frames), paused frames and frames during the review are skipped.
  - **Cost:** paint.overlay +0.02–0.03 ms (p50 and p95, treehouse, measure.sh).
  - **The review:** F7 (or the panel's "Review last frames (F7)") pauses the game and opens it.
    - Scrub with the strip, ←/→ (Shift: 10 frames).
    - Mark with point, arrow, pen or box (keys 1–4), add a note, undo with ⌘Z.
    - Save (⌘S) writes an F12 dump plus `issue.json` (marks as 0–1 fractions of the 16:9 frame), `frame_<n>.png` / `frame_<n>.marked.png` per marked frame, and README lines that re-render each marked frame at full quality (`--capture --at`) and write its state (`--dump-at`) by exact replay.
    - While it's open, keys and clicks don't reach the game.
  - **Checks:** `--review-at=<t>[:save]` opens it by itself (`:save` marks the frame 10 back and saves). Checked on the treehouse and on Ep102 dump 2 (the prompt with its icon and the subtitle are in the ring image).
- **Profiling** (perf spec R2): `--profile=<dir>` (per-frame sections, `load.*`, `gap`, `loop.lag`, summary.txt); `tool/run.sh` runs are unattended (`--background=on`: no focus or pointer, near-invisible floating window, no App Nap, forced frames); `packages/mcsm_game/tool/bench.dart` headless. See [[status-perf]].
- **Build:** `sync.sh` no longer bumps pubspec mtimes. A no-change build takes 22 s, a Dart edit about 38 s.
- **Open:**
  - music restarts from its event start after a skip;
  - save states (declined for now);
  - audio render blocks of 20–44 ms (underruns);
  - Restart-at re-opens the slice, about 10–20 s.
  - A rebuild of the player widget during a RenderDelay hold (F1, F3, pause, a panel action) repaints the scene in its held state with the last presented camera. The exe draws nothing while holding. The fix would be to re-present the last image.

**How to apply:** for a play-test report, ask for the dump folder (state, screenshot and route). `--route=<dump>/route.jsonl --start-at=t:<time>` reproduces it.

Related: [[status-sp4e]], [[status-particles]].

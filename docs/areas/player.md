# Player: the app, its launcher and its debug tools

## What it is

`apps/mcsm_player` is the Flutter app that plays a slice in real time or captures it frame by frame.
It hosts the game session (on its own isolate in real time), binds the session's agents to flutter_scene scenes, draws the look and the UI scenes, plays audio and reads keyboard, mouse and pads.
It also carries the debug tools used for play-tests: the F1 panel, F12 dumps, F7 review, frame recording, exact recordings and replays.

## Code

- `lib/src/app/` — `capture_mode.dart`, `player_host.dart`, `run_trace.dart`, and:
  - `realtime/` — `realtime_mode.dart` (the real-time loop) with its parts: `realtime_tick.dart` (the tick's phases), `realtime_input.dart` (keys, cursor and pointer), `player_stack.dart`, `log_overlay.dart` and `panel_dock.dart` (the widgets), `realtime_debug.dart` (F1/F12/F7 actions and the panel view), `scene_painter.dart`;
  - `session/` — `session.dart` (the player's session: hosts, steps, apply) with its parts, `scene_host.dart` and `scene_hosts.dart` (one flutter_scene scene per open 3D scene), `render_host.dart` (S2's renderer), `frame_plan_maker.dart` (S2's frame plan from a replica) and `build_isolate.dart` (the S2 build isolate);
  - `launch/` — `args.dart`, `launcher.dart`, `launcher_settings.dart`;
  - `platform/` — `input_map.dart`, `pointer_travel.dart` (the game's cursor from the pointer's travel), `viewport.dart`.
- `lib/src/app/debug/` — the panel, dumps, fast-forward, frame history and review, frame recorder, glitch catcher, game info, saves, profiler, GPU bench and pass log, draw census.
- `lib/src/binding/` — the scene binding (`scene_binding.dart` with its parts: agents, joints, shared poses, camera facing, the apply phases), camera, particles, world text, the overlay view.
- `lib/src/sim/` — `sim_host.dart` and `isolate_sim.dart` (the sim isolate), `sim_client.dart`, `audio_preload.dart`, `snapshot_shadow.dart`.
- `apps/mcsm_shadow` — the snapshot shadow process ([runtime](runtime.md)); built by `tool/build_shadow.sh`, which `play.sh` runs.
- `packages/mcsm_slice_scene` — the shared slice loader; `prismarine_scene` (prismarine) — the file asset bundle and paced loading; `prismarine_jobs` (prismarine) — the worker pool for loads and preloads; `prismarine_pad` (prismarine) — SDL3 game pads in Rust.
- `prismarine_loop` (prismarine, its `docs/areas/loop.md`) — GC pacing, frame pacing, the macOS frame limiter, the memory census, the JSON-lines writer, window focus, the OS cursor, mouse look and the Objective-C bridge. The runners' side of focus, cursor and mouse look stays in `macos/`, with the channels `mcsm/window` and `mcsm/cursor` and the class `McsmMouseLook`.
- Runners: `macos/` (Swift), `linux/` (GTK), `windows/` (Win32); see [engine](engine.md).
- Scripts in `apps/mcsm_player/tool/`: `play.sh`, `run.sh`, `profile.sh`, `sync.sh`, `scene_bench.sh`, `d1_check.sh`, `universal_app.sh`, `build_shadow.sh`, `linux/`, `windows/`, and the routes in `routes/`.

## How it works

### Building and running

- Flutter apps build in a mirror under `data/work/` (`sync.sh` mirrors the repo and strips `resolution: workspace`); `tools/toolchain/env.sh` puts the local Flutter (`data/flutter`) and pub cache on the path.
- `play.sh` builds HEAD only (`--tree` builds the working tree) into the owner's play build and opens the launcher; agents build in their own mirrors.
- `run.sh <timeout> <args>` runs a built player unattended (`--background=on`) and kills only its own PID on exit.
- Unattended windows float at 1 % opacity off the screen except for one point, never take focus or the pointer and read no pads; `tools/toolchain/env.sh` exports `MCSM_BACKGROUND=1` so scripted runs default to it.

### Starting

- The launcher offers New game (choice sets random, A or B), Continue, the store's game saves, recent debug saves, the shipped debug menu and the input device (Auto, keyboard and mouse, or one connected controller; kept in `$MCSM_DATA/launcher.json`).
- S2's graphics options (ambient occlusion and its detail, render scale, depth of field, bokeh; `launch/graphics_options.dart`) are the game's own prefs, which S2's Options menu sets too, and two of the player's own ("Render - HBAO Work Size", ambient occlusion detail: full or half size; "Render - Scale", the 3D view worked out at 100, 85, 75, 67 or 50 % of its size in both seasons, `--render-scale=<0.25-1>` on the command line): the renderer reads `prefs.prop` from the replicas each frame. The launcher's choices and `--render-pref=<key>=<value>` go over them for the run; the F1 panel writes the game's prefs (saved, kept by a route as host changes) and the run's choice at once, so a change shows from the next frame. A default left unset is the exe's, or follows the view's size (`RenderPrefs.atHeight`): the ambient occlusion is worked out at half size from 1,800 lines up ([perf](perf.md)).
- Command line: `--slice=`, `--start=episode|treehouse|continue`, `--choices=random|A|B|save`, `--load=<debug save>`, `--input-device=`, `--pad=on|off`, `--saves=off`, `--autopilot=on`, `--render-quality=<1-9>`, `--pace=auto|display|<2-4>` (frame pacing, [perf](perf.md)), `--audio=on|off|mute`, `--mixer=native|dart`, `--sim=isolate|inline`, `--plan-build=isolate|inline`, `--snapshots=`, `--preload=`, `--panel=on`.

### Real time and capture

- Real time steps the exe's frame dt from a stopwatch; audio follows the game, heard FMOD's ring after each command.
- A frame whose first active 3D scene isn't the one shown when it was asked waits, so picture and sound switch scenes together.
- A crash on the sim isolate fails its outstanding requests; the step that hears it shows "The game stopped" once with the panel still live, and closing the dead session ends quietly.
- A preloaded scene parses on worker isolates and builds its GPU side paced over frames; every UI scene loads at startup under the loading screen.
- A scene switch holds the game (no tick) while the new host loads (for an S2 slice only its agents' nodes), its pipelines prewarm and S2's renderer makes ready what the scene's agents could draw and its background warm-up has not (a scene added in the background is made ready a little each frame before it shows; in the hold the build isolate lists the rest in chunks while the UI makes the chunk before ready), so a scene's loads land before its first game frame, as in the exe's blocking open, and none waits in play while the clamped dt loses the wall time; the sim's tick that adds a scene waits first for the scene's reads on the workers (`load.adds`), which S2 starts as soon as the scene before it is opened or added ([perf](perf.md)), so that wait is mostly gone.
- S2's frame plan is built on the S2 build isolate when the sim runs on its own isolate (`--plan-build=isolate`, the default then): the UI forwards each snapshot and draw answer to the build isolate's replica just before its own replica applies it, holds its pose releases until the build isolate has applied that frame, posts the build replica's touches to the sim, and records the newest plan landed, no more in a UI frame than a 60 Hz frame's recording (a plan that lands later waits for the frame's end, and a newer one landing meanwhile replaces it; `MCSM_RENDER_PACE=off` records every plan as it lands); a frame is skipped, its step carried into the next, while three frames are between their build request and the GPU's end, and a plan waits until fewer than two frames are on the GPU.
- With the shown 3D scene hidden (the pause menu) or no 3D camera, S2's frame is its UI scenes alone, in real time and in captures.
- An inline sim (a capture's default) builds S2's plans on the UI isolate, since its replica resolves texts live in the sim; a capture with `--sim=isolate` uses the build isolate and awaits each plan.
- The renderer draws every frame (both seasons; `RenderHost` with S1's or S2's plan maker, on the build isolate with an isolate sim, else on the UI isolate): S2's slices from their shaders, S1's from the programs `mcsm cook --programs` wrote into the slice's `cooked/` (a slice without them doesn't open). The shown 3D scene, then each UI scene and other drawn 3D scene over it as its own layer, in the game's scene order. The scene hosts hold the agents' nodes only; the session paints the cursor and the overlay model over the frame. S1's particle emitters step on every game frame's own dt (the snapshot's), paused or not; a capture builds the second before each shot. A device that renders only with OpenGL ES can't play (the player says so at start).
- On macOS a frame waits for the marker of two frames before on the engine's Metal queue, so Impeller never reuses a composite's buffers in flight ([perf](perf.md)).
- Capture mode (`--capture=<dir> --at=<times>`) renders every requested frame inline with `events.jsonl` and a lockstep `audio.wav`; captures take `--start-at` and `--route`.
- A capture steps at 1/60 s (`MCSM_CAPTURE_DT`), its route was recorded at 1/30 s, and its clock runs one route frame behind: for a frame-for-frame comparison with the exe at 1/30 s, capture with `MCSM_CAPTURE_DT=0.033333335` and ask for headless frame f at `--at=(f−1)/30`. At 1/60 s steps the RenderDelay holds land a frame off the route's, so a camera cut the exe holds shows the port's next, already cut, frame; stepped at 1/30 s the rebuilt town's opening cuts and Ride C's cut at 123.5 s fall on the exe's frames (`$MCSM_DATA/evidence/ep202x/fight/dense.sh` with `DT30=1`, `sbs/rcc_cut30_00.png`).
- Capture frames are a pure function of the game state on the mcsm9 engine and later: Impeller's text-shadow cache reuses a blurred text only for the same text, style and sub-pixel position ([engine](engine.md) patch 0019); on an older engine it found shadows by the text frame's heap address, so an overlay text could draw another line's shadow.

### Recordings and replays

- Every run writes `runs/<stamp>/route.jsonl`: per frame the dt, focus, cursor, keys, posted events, pad state and the host's changes (touches, Render Quality); the header holds the seed and the start (with a store snapshot); the format is in [route](../formats/port/route.md).
- A replay reopens the header's store snapshot read-only; on another machine, where that path does not exist, it looks for the same `saves/snapshots/<stamp>` under that machine's data folder (`localStorePath`), so a run copied there takes its store snapshot along. Without it the game boots on an empty store and the run's snapshots, which name the store's bundles, are not read ("no store bundle"); the player says so.
- A real-time run also writes `trace.jsonl` (`run_trace.dart`, a line per tick: game time, wall step (clamped at 0.1 s, as the game's dt), `clock` (wall seconds since the start, unclamped), focus, keys, cursor, Jesse's and the camera's place, S2's pictures shown and what the next waits on) and `events.jsonl` (the event log, appended every 10 s).
  Each cut (the game's RenderDelay hold after a camera cut) and scene switch rides on a tick's line as a `switch` event (`SwitchClock`): `ms` from its request to the first picture of a plan asked for after it, `frozen` from the last picture before it, the ticks and game time it held, the frame sections summed inside it (the sim's, the hosts', the build's and the record's) and the runner's loads made in it by kind and by who asked (`LoadTally`: shards, textures, meshes, pipelines and pipeline states, in a frame's record, its new draws' prepare or a background warm-up); a hold of 250 ms or more is also logged (`slow switch`). `apps/mcsm_player/tool/switches.py <trace> [min ms]` lists the slow ones and sums cuts and switches. In older traces the audio device's clock (`audible`, which runs with the wall clock while the game plays and stops with it) times a stall. Once a second a tick's line carries `mem` in MB: `rss` (the resident set), `footprint` (macOS: what Activity Monitor shows, swapped and compressed pages and the GPU's allocations included), `gpu` (textures and buffers made through Flutter GPU, alive or not yet finalized) and `pcm` (the decoded-audio cache). The Dart heap needs an engine call the release engine lacks ([perf](perf.md) "Memory over an episode").
- `MCSM_HEAP_SNAPSHOT=<dir>:<t>,<t>…` writes the isolate group's whole Dart heap (sim, build isolate and UI) at the first tick at or past each game time, as `<dir>/heap-<t>.dartheap` in the VM service's snapshot format (`heap_snapshot.dart`); profile and debug builds only (a release VM has no snapshot writer), each write holding the game ~7–25 s ([perf](perf.md) "How to check it").
- `PRISMARINE_MEM_LOG=<seconds>` (or `MCSM_MEM_LOG`) logs each isolate's memory census that often (`mem ui|build|sim <wall ms> …`): the resident set, the decoded-audio cache (bytes, entries, sounds ready and late at their start, waits), render targets, pipelines, plan buffers, textures and meshes held and let go, Flutter GPU's memory by kind (device buffers by owner: `buffer.mesh`, `.inline`, `.inlineVertex`, `.perInput`, `.plan`, `.ring`, `.ringLarge`, `.store`, `.pulledPool`, `.pulledRows`; `GpuMemory.tag`); the builder's per-agent memos, mesh reads and skinning places; the sim's parsed chores and clips held and let go, agents, material runtimes and event log.
- A route replays exactly, headless or in the player, on the build and slice that recorded it; a game-logic fix or reslice forks it where it first acts. Everything the live sim does to the game goes through the route (input, the host's changes) or happens in replays too (god mode); the live autopilot's reads of the game's Lua leave its object ids as they were ([runtime](runtime.md) "Lua").
- `--route=<route.jsonl> --start-at=t:<s>|chore:<name>|line:<id>|scene:<name>` fast-forwards (about 8× real time, from the latest snapshot when there is one), then plays the route's own frames until it ends and the window's input takes over.
- While a route replays in real time, the game's device is the route's recorded window and the renderer draws at that window's screen (the draw answer's `routeScreenWidth`/`Height`), scaled into whatever window the replay runs in: a replay goes through the recorded run's render-size changes (the F1 panel docking and undocking, window resizes) at their frames, as a bug that needs a resize needs. Captures keep their `--size`.
- `--dump-at=<t>` writes an F12-like dump at the frame that reaches t; `--until=<s>` stops.

### Debug tools

- The app's icon (macOS icon set, Windows `.ico`, the Linux window's icon) and the README's `docs/logo.png` are a prismarine warrior's head with glowing eyes: `apps/mcsm_player/tool/make_icon.py --slice=<slice>` renders it from the slice's head, brow and tentacle meshes with the warrior's skin, the eyes from the skin's glow mask. Every size is drawn for itself, each texel a whole number of pixels on a flat dark green tile, and nothing is resampled (the README shows the logo at half its width, an exact 2:1). It is the one piece of game art in git ([rules](../memory/rules.md)); without a slice the script draws a stand-in.
- F1 panel: pause (P), step ([), speed 1–8 (only while the panel is open), skip, restart at, god mode (no combat damage or stamina loss; turns the autopilot on), autopilot (QTEs and struggles, played to be watched: [runtime](runtime.md)), keep the selection between two verbs (S2's reticle; off by default, the exe drops it there: [quirk](../quirks/Q-ui-s2-reticle-verb-gap.md); written to the game's prefs and kept by a route as a host change, as the graphics options), Render Quality, S2's graphics options, the frame graph and the tracer, game state (scenes, chores, agents, Lua threads, dialogs, choices, facts).
- F12 dump: `screenshot.png`, `state.json`, `route.jsonl`, a README with the reproduce command, and the window's last eight frames.
- F5 debug save: a route and the moment's game save; a load replays the route and falls back to the game save.
- F6 records the next ~2 s of painted frames, each UI layer and `frames.jsonl` (camera, lights, look objects, shadows) into `runs/<stamp>/frames/<n>/`.
- F7 opens the review of the last 3 s of shown frames (a GPU ring): scrub, mark with point, arrow, pen or box, add a note, save an issue with re-render commands.
- `--catch=on` reads back every frame and the window's own surface and flags bright one-frame patches into `<run>/caught/` (glitches that only the window shows).
- `--profile=<dir>` writes per-frame sections, loads, gaps and loop lag ([perf](perf.md)).

### Controls

- The game's own input maps take the keys and the pad: in S2's free walk W/A/S/D, the arrows and the d-pad or the left stick walk Jesse camera-relative, Shift or the right bumper/trigger runs, and the reticle's click uses an object (Minecraft2Navigate.lua over the new walk animator, [s2/walk-animator](../formats/s2/walk-animator.md)).
- The mouse: the game's cursor is the pointer in the 16:9 render area. When Lua moves it (CursorSetPos) the runner warps the OS pointer there while the window has focus and the F1 panel is closed, as the exe's SetCursorPos; without a warp a hidden cursor keeps its offset from the pointer and a visible one goes under it.
  The window has focus while the app is resumed and its window is the key window (`WindowFocus`): on macOS a panel of another process (Spotlight, a screenshot's overlay) takes the key window while the app stays active, so the macOS runner reports the key window on `mcsm/window` and Windows' engine its view focus; the input gate and the warps follow it. Back in focus or in the render area, the pointer's first event counts where the pointer is, whatever its stamp, and a hidden cursor keeps its place.
  The cursor follows the pointer's travel since the game's last read, in whole device pixels with the remainder carried, as the exe's GetCursorPos after its re-centring (`Q-input-s2-reticle-pointer-speed`): the macOS runner answers each warp with the time it jumped and the place it left, so an event stamped before the warp (which arrives after it with the old position) is placed by that jump, and the travel between the frame's read and the warp counts in the next read (`PointerTravel`). The Windows and Linux runners answer nothing; there events count from the warp's target.
- Mouse-look on macOS (S2's free walk, stations and peeks: ReticleController hides the cursor and re-centres it every frame) warps nothing: after a frame that hid the cursor and re-centred it, with focus and neither the F1 panel nor the F7 review open, the runner holds the pointer where the game set it (one warp, then `CGAssociateMouseAndMouseCursorPosition(0)`, the OS cursor hidden) and sums every mouse-move and drag event's `deltaX`, `deltaY` (points, with the system's pointer acceleration), which keep coming while the pointer is held (`McsmMouseLook` in `MainFlutterWindow.swift`).
  The player reads the sums through the Objective-C runtime at every pointer event and at each frame's read, and `MouseLook` (`prismarine_loop`) makes them the game's cursor: the place the game set plus the travel in whole device pixels (points times the backing scale, the remainder carried), the travel made after the frame's read counting from the next re-centre, stopping at the render area's edge; the cursor and a move event per pointer event are posted as before, so routes record what the game read and replays never use the runner.
  It lets go, putting the pointer where the game's cursor is, when the cursor shows, a frame passes without a re-centre, the game pauses or stops, the F1 panel or the F7 review opens, focus is lost or the view goes away; the runner itself re-associates the pointer when its window resigns key or the app resigns active or quits.
  Unattended runs never install it, so the hold is refused and they keep the warps, which the runner ignores.
  Warping every frame instead fights the hand: the pointer stands still for frames mid-motion after warps and the events around each warp disagree with its place, so at 100–120 frames a second the reads overshoot and swing back ([spec](../superpowers/specs/2026-11-20-mouse-look-capture-design.md)).

### Pads

- `prismarine_pad` (prismarine) runs SDL3's gamepad subsystem on its own thread (SDL built from source and linked in; no unsafe of ours) and returns the pad in use each frame; every pad counts as an Xbox pad, by button position.
- The player turns it into a `PadState`; the game's pad poll, dead zones and pad mode are the exe's and S1's Lua ([input](../formats/telltale/engine-api/input.md) "Game pads").
- Building SDL3 needs CMake and a C compiler on every OS.

## How to check it

- `flutter test` in the app and the integration tests (`integration_test/realtime_isolate_test.dart`, `look_shadow_pass_test.dart`) on a desktop target.
- The D1 reference and capture sets ([testing](testing.md)); real-time checks with recorded frames, one player at a time on the Mac.
- `cargo test` in `prismarine_pad/native` starts the real SDL with virtual pads; `cargo run --release --example pad_probe` prints what a real pad gives.

## Open items

- Restart-at reopens the slice (10–20 s); music restarts from its event start after a skip.
- A widget rebuild during a RenderDelay hold repaints the held state; the exe draws nothing while holding.
- A physical-pad check on the owner's machines; PlayStation and Switch glyphs are a mod.
- `realtime_mode.dart`'s tick and build are split in the restructure's code phase.
- On an engine before mcsm9, overlay mode (slices without UI scenes) may show another overlay text's shadow in real time and in captures (Impeller's text-shadow cache keyed by heap address).

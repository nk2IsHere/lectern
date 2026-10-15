# Performance: responsive UI, 60 fps, job system and streaming — design

2026-10-13. Requested by the user after the SP4f play-tests. The user's decisions are in **Decided**; everything else is a ruling.

## Goal

- **UI always responsive:** the Flutter UI (window, debug panel, input) never waits on game work.
- **Game at ≥ 60 fps:** a 16.7 ms frame, and "as fast as possible".
- **Job system:** a multithreaded job system for I/O, decoding and similar work.
- **Streaming:** background streaming and preloading, so play has no load hitches.

Fidelity does not change: the game's logic, frame order and outputs stay as they are.

## Decided (user)

- Performance comes before the remaining QTE kinds and the wilderness slice.
- **Targets:** the UI is always responsive; the game runs at ≥ 60 fps (16 ms window).
- A job system with I/O streaming and background preloading is in scope.

## Baseline (measured 2026-10-13)

**Setup:** M2 Pro (8P + 4E cores, 16 GB), Dart 3.13.5, release build, treehouse slice, golden route with the autopilot. Data: `/Volumes/external/mcsm-data/research/2026-10-13/perf/runs/{release-full,profile-full}`.

- **Frame rate:** about **25 fps**. Every phase runs in sequence on the UI isolate, and the UI isolate takes **35 ms per frame** (p50; p95 41). GPU raster is < 1 ms, so the problem is entirely CPU.

| Phase (UI isolate) | p50 ms | p95 ms |
|---|---|---|
| look: lighting solve (`LookFrame.solve`) | 9.2 | 10.8 |
| look: material constants (`look.apply`) | 6.3 | 7.4 |
| look: agent and scene key refresh | 1.2 | 1.7 |
| scene binding (`binding.apply`) | 5.5 | 6.6 |
| game tick (chores 2.7–3.3, scripts 0.2–1.2, render 0.9, input 0.4) | 4.9–6.8 | 7.7–10.9 |
| particles step | 2.0 | 2.9 |
| shadow maps (paint) | 1.0–2.6 | 2.0–3.4 |
| input script and autopilot | 0.9 | 1.4 |

- **CPU profile** (free walk, 21k samples): about **30 %** of UI-isolate time is spent turning property-key names into keys, via `keyOf` → `symbolOf`. Each call compiles a `RegExp`, UTF-8-encodes the name, builds the CRC64 as a hex string, and `parseKey` parses it back. The look reads about 30 keys per agent per frame by name (`AgentLook.read`, `valueOf`). The binding reads keys the same way. The per-texture `textureTransform` lookups alone take 13 %.
- **Hitches:** 97 of 11,323 frames exceed 50 ms. The dominant phases are the look solve (51 frames), chores (28: lazy chore and clip loads, up to 800 ms in the profile build), periodics (6), scripts (4: lazy Lua loads, up to 100 ms) and scenes (2). There are also single 0.5–1.1 s stalls in shadow and scene paint, and in Flutter build.
- **Synchronous loads during play:**
  - in mcsm_chore: chores, clips, props, `SliceIndex`;
  - in mcsm_game: Lua scripts, dialogs, style, resource sets, input maps;
  - in mcsm_look: probes and shadows;
  - in mcsm_audio: models and the bridge;
  - in the player: particles and world text.
- **Audio isolate:** renders a block in 2.7 ms (p50), 3.9 ms (p95), 6.4 ms (p99). 41 of 22,284 blocks exceed 10 ms; the worst is 114 ms.
- **Memory:** peak RSS is 974 MB.
- **Isolates** (Dart 3.13.5, measured):
  - `Isolate.run` costs 0.06 ms, and its result returns through `Isolate.exit` without a copy.
  - `SendPort` copies typed data at about 0.1 ms/MB.
  - `TransferableTypedData` is about 4× cheaper than a copy.
  - Shared memory (`@pragma('vm:shared')`) is unsupported: the `shared-memory` experiment is unknown and the VM aborts.
  - `Isolate.create` is unavailable inside an isolate.

## Budgets (acceptance)

Measured with the built-in profiler (R2) on a release build, over three stretches: D1 0–60 s, free walk 170–260 s, montage 380–430 s.

- **B1. UI isolate:** per-frame work stays ≤ 8 ms at p95 once the simulation is off it (phase C), and ≤ 14 ms at p50 after phase A. The panel and window input respond within one display frame.
- **B2. Game frame:** ≥ 60 fps. The simulation frame plus presentation is ≤ 16.7 ms at p95 at 60 Hz, and the game runs uncapped when vsync allows more.
- **B3. No hitches in play:** no frame > 33 ms outside a scene load. No synchronous asset load happens in a frame after warm-up (zero logged `hitch` events on the three stretches).
- **B4. Fidelity:**
  - every existing suite passes;
  - recordings replay to the same event log;
  - the D1 footage registration (SP3f) and pixel tests are unchanged;
  - capture output is unchanged.

## Rulings

- **R1. Three phases, in order:** A (hot paths on the current architecture), B (job system, async I/O, preloading), C (the simulation isolate). Each has its own plan and ships green. A delivers most of the frame time quickly. B removes the hitches. C guarantees UI responsiveness and lets the simulation and the UI use two cores.

- **R2. Measurement stays in the repo.**
  - **`--profile=<dir>`** on the player writes:
    - per-frame phase timings (the `onPhase`/`onTiming` sections, the look's sub-laps, Flutter `FrameTiming`) to `frames.jsonl`, plus RSS;
    - audio block times;
    - a `summary.txt` with p50/p95/max per phase for each stretch.
  - **`mcsm_game` bench** (`tool/bench.dart`, headless) times the game-side phases on the same stretches, for quick regression checks without a build.
  - Every phase reports its budget in the plan.

- **R3. Phase A: hot paths, no behaviour change.**
  - **A1. Interned keys.**
    - `symbolOf` / `keyOf` are pure, so they are memoised: a `String → int` cache, with no `RegExp` per call and no hex round trip. The hex form is derived only where a string is needed.
    - Hot callers (look, binding, particles, overlay) take precomputed `int` keys.
  - **A2. Look.**
    - `AgentLook` is rebuilt only for agents whose property sets changed since the last frame (a per-`PropSet` version bumped by writes and parent changes). Texture transforms are cached per (agent, texture) under the same version.
    - `LookFrame.solve` reuses an object's lighting when its inputs are unchanged: the object transform, the light set with each light's values and transform, the LightEnv node and the probe.
    - Material writes stay change-only.
  - **A3. Binding:** only agents whose runtime state changed are applied (a version per agent state from the runtime). Property reads use int keys.
  - **A4. Profile-guided micro-optimisations** in particles, chores and the game tick: allocation-free inner loops and cached lookups. No behaviour change. Every change is checked against the existing tests.

- **R4. Phase B: job system and streaming.**
  - **B-a. `packages/mcsm_jobs`** (pure Dart, no Flutter):
    - a pool of long-lived worker isolates (default 6 = performance cores − 2, configurable), plus `Isolate.run` for one-shot jobs that return large object graphs (`Isolate.exit`, no copy);
    - a job is a top-level function and its arguments; typed results travel as `TransferableTypedData`;
    - three priorities: `frame` > `preload` > `background`;
    - cancellation tokens;
    - each job's queue wait and run time are reported to the profiler.
  - **B-b. Async assets.** `SliceIndex` and the other lazy loaders (chores, clips, props, Lua chunks, dialogs, fonts, particles, probes, textures, voice files) get `prefetch`/async variants that read and parse on workers.
    - The synchronous getters remain and serve the cache.
    - A synchronous miss after warm-up still loads in place, so the game's logic never sees a difference. It is logged as a `hitch` with its cost and counted by the profiler.
  - **B-c. Preloading, driven by the game's own signals:**
    1. the slice's boot set at open;
    2. the game's preload calls (`PreloadBundle`, `Preload_Scene`, `Game_PreloadScene`, `ResourceSetEnabled`, `SceneAdd`/`SceneOpen` targets) enqueue their resource closures from the slice manifest;
    3. a played chore enqueues its nested chores and clips;
    4. a dialog start or node change enqueues the chores of the nodes reachable within two steps of the flow.
    - Decoded assets live in an LRU with a budget (default 2 GB), and assets of open scenes are pinned.
  - **B-d. Exe semantics.** The exe streams resources on its own loader thread, and its Lua waits through the preload APIs. A resource the logic asks for is "ready" at the same game moment as before, and the logic never observes load timing. So recordings stay exact.
  - **B-e. Audio:** voice and bank decodes in the audio isolate move to workers; the render loop only mixes. The 41 blocks over 10 ms must go.

- **R5. Phase C: the simulation isolate.**
  - **C-a. The sim isolate** owns:
    - `GameSession` (Lua, flow, chores, runtime, triggers, walk boxes);
    - the audio bridge, which sends commands directly to the audio isolate;
    - the particle simulation;
    - the look's CPU side: `LookFrame` refresh and solve, and the material-constant computation.
    - `mcsm_lua_native` (FFI) loads per isolate; this is checked in the plan's first task.
  - **C-b. The UI isolate** owns:
    - the window, input, the Flutter widgets (panel, overlay paint) and the flutter_scene graph;
    - all GPU work: shadows, glow and render.
  - **C-c. Frame snapshot (sim → UI)**, one binary message per frame (`TransferableTypedData`) holding:
    - per-agent node transforms and skinned poses, as float arrays in a fixed agent/joint order fixed at slice open;
    - visibility and mesh swaps;
    - per-draw material constant blocks (only the changed ones);
    - the camera and view;
    - the overlay model;
    - particle vertex data and world-text quads;
    - deltas for the log and tracer;
    - debug-state echoes.
    - The size estimate goes in plan C; the measured transfer cost is about 0.03 ms/MB.
  - **C-d. UI → sim:**
    - input events, with the picked agent resolved by name on the UI side from the latest snapshot, as today's recordings do;
    - focus and the host cursor;
    - debug commands: pause, step, speed, dump, skip and restart-at, autopilot, `--until`.
  - **C-e. Pipelining.** In real time the sim computes frame N+1 while the UI presents frame N.
    - Input is applied at the next sim frame, so latency is ≤ 1 frame (≤ 16.7 ms at 60 Hz). This is the price of responsiveness.
    - Capture and headless modes run in lockstep, with no pipelining, so captures and recordings stay bit-exact.
    - The sim keeps the exe's frame order and its clock (R1 of the debug-tools spec): dt comes from its own wall clock and is clamped as the exe does.
  - **C-f. Failure:** if the sim isolate dies, the error is shown on the UI and the panel stays live, so the user can restart.

- **R6. Out of scope:** GPU-side work (raster is < 1 ms), new rendering features, and save states.

- **R7. Phase D: the render's CPU cost per draw** (added 2026-10-15, after TownFair: ~2,300 draws a frame at ~6 µs each on the UI isolate). Plan: `docs/superpowers/plans/2026-10-15-perf-d-draw-cost.md`.
  - **flutter_scene is vendored** (`third_party/flutter_scene`, 0.24.3 plus numbered patches in `PATCHES.md`), so engine-side cuts are reviewable patches in the repo rather than pub-cache edits.
  - **Draw order is made run-stable first** (patch P1: keys in first-use order instead of `identityHashCode`). Captures then compare byte for byte across builds; P1 itself is checked against HEAD's run-to-run variants.
  - **Cuts are exact:**
    - fewer bindings per draw, where a pass's shader reads less than the material binds;
    - no work for skins no pass draws;
    - no per-draw allocation.
    - Shader rewrites keep the arithmetic text and are accepted only on byte-identical captures.
  - **Not cut:** passes the exe draws, and pixels.
  - **The remaining per-draw floor is Flutter GPU's native draw.** A patched engine is a separate decision.

## Order and deliverables

1. **Plan A** (`docs/superpowers/plans/2026-10-13-perf-a-hot-paths.md`): the profiler and bench (R2), then A1–A4. Accept with B1 (≤ 14 ms p50) and B4.
2. **Plan B:** `mcsm_jobs`, async assets, preloading, audio decode off the render loop. Accept with B3 and B4.
3. **Plan C:** the sim isolate split. Accept with B1 (≤ 8 ms p95), B2 and B4.
   - C1 (GC) is measured and closed.
   - C2 (the isolate) is assessed and planned in `docs/superpowers/plans/2026-10-15-perf-c2-sim-isolate.md`, not yet implemented. On its own it doesn't bring TownFair to 60 fps (R7's floor).
4. **Plan D** (R7): the render's per-draw cost. Done 2026-10-15.

Status memory goes in `docs/memory/status-perf.md`, updated per phase with measured numbers.

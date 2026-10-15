# Performance C2: the simulation isolate (assessment and plan)

> Status 2026-10-15: assessed and planned, **not implemented**. Read "Assessment" first: C2 alone doesn't bring TownFair to 60 fps, and its first stage is a refactor of the whole player/game boundary.

**Goal (spec R5):** the game tick (Lua, flow, chores, runtime, particle simulation, the look's CPU side) runs on its own isolate. The UI isolate only applies a frame's result and renders, so the two overlap on two cores. Determinism stays exact: routes replay identically, `route_bench` fingerprints and capture events are unchanged, and audio and input keep their timing.

## Assessment (measured, TownFair dump route, after plan D)

**What the UI isolate does per frame (ms, p50):**
- `tick.total` 8.9:
  - game phases ≈ 5.0: chores 2.6–3.0, `g.render` 1.3, `postUpdate` 0.65, triggers, periodics;
  - look 1.5;
  - binding 1.05;
  - particles 1.1 (simulation and upload).
- `paint` ≈ 12.5: shadows 5.2, scene render 6.5, scene update 0.4, overlay 0.4.
- **Timed sections ≈ 21.7 ms of CPU.** Another ~4 ms between ticks: Flutter's build, the profiler, the event loop and the vsync wait.

**Gap vs CPU.** Measured after D, the frame gap is about the UI CPU + 4 ms (Flutter's build and the event loop, plus the wait for the next 120 Hz vsync). At a constant CPU cost the gaps alternate 22/28 ms with the vsync phase: CPU 27.4 → 21.7 ms took the gap from 29.6 to 25.6 ms. **60 fps needs ≲ 13 ms of UI CPU per frame.**

**After C2:**
- If only the game phases and the particle simulation move, the UI keeps: paint 12.5 + binding apply ~1 + look apply ~0.5–1.5 + particle upload ~0.5 + snapshot decode ~0.5 ≈ 15–16 ms. That gives a ~19–20 ms gap, about 50 fps.
- With the look's CPU side (refresh, solve, constant packing) also on the sim, the UI is ≈ 14 ms: a ~18 ms gap, about 55 fps.

**So 60 fps in TownFair needs C2 *and* ~1–2 ms more off the paint.** The paint is now dominated by Flutter GPU's fixed per-draw native cost: per draw, the pipeline descriptor is rebuilt and looked up, and every bound resource re-sent with a fresh metadata copy (plan D, "Profile evidence"). The candidates are:
- **A patched Flutter GPU** (the engine is prebuilt; a local engine build is a project of its own): cache the pipeline per `RenderPipeline` and render target, and skip the per-draw `ShaderMetadata` copies. Estimated 3–5 ms in TownFair, from the `sample` breakdown.
- **Fewer bindings in the colour pass:** a TtMesh vertex stage without the 40-member block for objects that are lit per pixel. This needs the fmat emitter to split the block (vendored flutter_scene).

The other scenes are already at 60 fps after D: the treehouse D1 and the WildernessMine are well under 16.7 ms (status-perf).

**Cost of C2.** The player reads the game directly everywhere:
- `Session` (scene hosts follow `game.scenes`, `preloadRequests`, `visibilityChanged`, UI scenes; `settleRuntimeAgents` awaits loads between ticks);
- `SceneBinding` (closures `localOf` / `anchorOf` / property lookups into the runtime);
- `LookBinding` (LookFrame over runtime properties; CPU constants and flutter_scene material writes interleaved);
- particles, world text, the overlay model and cursor;
- the debug panel, tracer, frame recorder and F12 dumps.

Each needs a sim-side extractor and a UI-side applier with the same results bit for bit. The loads the game waits on need a request/acknowledge handshake at the same game frame. This is the bulk of the work: about 3–5k lines across `mcsm_game`, `mcsm_look_scene` and the player. It is not a session's change if every stage must stay byte-identical.

## Design

- **C-a. `SimHost`** (`mcsm_game`, pure Dart). It owns `GameSession`, the audio bridge (it sends to the audio isolate itself), the particle simulation and the look's CPU side. `step(FrameInput) → FrameSnapshot`.
- **C-b. `FrameSnapshot`** (plain data; typed lists in `TransferableTypedData`). It holds:
  - per shown host: changed agent locals and joint poses in the binding's agent and joint order (fixed when the host is loaded), visibility and mesh-key changes, `Scene: Location Info` re-parents, and render scale;
  - per look object: the packed material constants that changed, plus the frame's light and shadow values;
  - particle quads per emitter and world-text quads;
  - the overlay model, cursor and UI scenes' visibility;
  - load requests (hosts to preload or show, runtime agents to realize, texture swaps);
  - log, tracer and debug deltas;
  - `presenting` and the camera.
- **C-c. `FrameInput`:**
  - real-time dt (the sim's own clock is a later option);
  - input events, with the picked agent resolved on the UI;
  - focus, window size and the host cursor;
  - load acknowledgements (host N applied, agent X realized);
  - debug commands.
- **C-d. Loads:** today the game frame after a load request waits for it (`Session.step` awaits). The sim emits the request and blocks its next tick until the acknowledgement arrives, so the logic sees the load at the same game frame. Real time pays the wait as today; captures are unchanged.
- **C-e. Modes:**
  - **Capture and headless** run the `SimHost` in-process and lockstep.
  - **Real time** runs it on an isolate with one frame of pipelining: the sim computes N+1 while the UI presents N, and input applies at the next sim frame.
  - **Route replay** feeds the recorded inputs and dts per sim frame, so it is exact in either mode.
- **C-f. Failure:** a dead sim isolate shows its error and keeps the panel alive.

## Stages

1. **C2-1, the boundary in-process (the big one).** Introduce `SimHost`, `FrameSnapshot` and `FrameInput`, with extractors for the binding, look, particles, world text, overlay and UI scenes, and appliers on the UI side. Lockstep, same isolate.
   - **Accept:**
     - captures (TownFair, treehouse, run 013210) are byte-identical to the plan D build;
     - fingerprints are identical;
     - every suite passes;
     - the per-frame cost does not regress by more than 0.5 ms.
2. **C2-2, the isolate:**
   - `Isolate.spawn` of the `SimHost` (same group). Check per-isolate FFI first: `mcsm_lua_native`'s compiler, `mcsm_audio_out`.
   - The job pool is spawned by the sim; the audio bridge gets its `SendPort`.
   - Real-time pipelining; the panel reads the debug echo.
   - **Accept:** a route recorded in real time replays to the same events; the UI isolate is ≤ 16 ms p50 in TownFair; audio is unchanged (audible clock).
3. **C2-3, the look's CPU side on the sim.** If not already part of C2-1.
4. **D2, paint:** the remaining ~2 ms for 60 fps (above).

## Risks

- The `LookBinding` split: it writes material parameters while it computes constants. The extractor must produce exactly the values `update` writes today. A per-frame A/B against the in-process path, comparing each material's block bytes, should land in C2-1.
- Snapshot size in TownFair (587 agents, ~50 skinned in view): joint poses as float32, about 0.3–0.5 MB a frame, i.e. 0.03 ms at the measured 0.1 ms/MB. Send only the agents that changed.
- GC: workers share the heap with the UI isolate (plan B lesson). The sim allocates ~1 GB/s today, and its scavenges still pause the UI. C1's measured young-GC cost is ~0.7 ms a frame.

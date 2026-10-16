# Performance C2: the simulation isolate (assessment, plan and execution)

> Status 2026-10-15: **C2-1 and C2-2 done** (see "Execution" at the end): real time runs the game on its own isolate, one frame ahead of the paint; captures stay byte-identical. TownFair 39 → 46 fps (UI tick 9.0 → 4.5 ms); 60 fps there still needs the paint and the look off the UI isolate (C2-3, D2). Read "Assessment" for why C2 alone doesn't reach 60.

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

## Execution (2026-10-15)

Ledger: `.superpowers/sdd/2026-10-15-perf-c2-sim-isolate/progress.md` (git-ignored). Three code stages, each green on its own.

**The boundary is a replica, not per-consumer extractors (ruling).** The look, the binding, particles and world text read arbitrary property keys through `valueOf`/`versionOf` closures, so the UI isolate keeps a *replica* of what they read and runs unchanged on it:
- **`Runtime.replica`** (mcsm_runtime) over the player's own `SliceIndex`:
  - the property store, fed by the sim store's coalesced deltas (`PropertyStore.startTracking`/`takeDelta`/`applyDelta`: each changed set once — whole when new or cleared, else its changed keys, and its parents, write target and flags when they changed; sets by id or store key);
  - agent states (changed by identity, the key order when it changed);
  - placement (`AgentWorld.takeDelta`/`applyDelta`: attachments, poses, anchors);
  - the event log (one isolate: the sim's own; across isolates a replica fed by tails, whose adds are forwarded).
- **`GameView`** (mcsm_game `sim/`): the active scenes, live agents (by `SliceAgent.index`), run-time entries, property agents, visibility and preload drains, texture overrides, and the draw answers (`DrawFrame`: the shown scene's and each drawn UI scene's camera view, world texts, cursor, overlay).
- **`FrameExtractor`** (sim side): `extract()` after the tick; `extractDraw(DrawRequest)` for the hosts the player has.

**Reads with game side effects keep HEAD's order.** Property views and agent sets the replica makes are *touches* the game repeats (at once inline; before the next tick across isolates). `Scene::GetCamera` caches its answer and `AgentText.resolve` evaluates a dialog, so the draw answers are taken at each apply for the hosts the player actually has (a single-scene slice loads UI hosts only at open), and inline the world texts resolve as the layout makes them (`GameView.liveText`): an apply-time resolve changed TownFair's dialog instance ids (12 → 13), because HEAD's layout pass is async.

**Stages:**
1. **C2-1a, replication primitives** (mcsm_chore, mcsm_runtime, mcsm_game): the above, `applyInput` (the player's ops: keys, posts with a pick resolved when applied, host cursor, focus, touches, log lines, flags), `mirrorDiff` and `route_bench --mirror=<n>`.
2. **C2-1b, the player on the boundary, one isolate:** `SimHost` (the GameSession, script, route, recorder, autopilot, audio bridge and lockstep; phases and loads timed), `SimClient`/`InlineSim`. Session, SceneHost, particles, world text, real time, capture and the run trace read the `GameView`.
3. **C2-2, the isolate:** `IsolateSim` (`Isolate.spawn`, request ids; fast-forward with progress, panel info, saves, route, dump, F5, capture report, events; a crash shows its error and the panel stays live), pipelined real time (the next frame is asked for once this frame's hosts synced: the sim's tick overlaps the paint), `RemoteAudioSink` (the sim's bridge sends to the render isolate itself, timed as `AudioOutput`, one frame later because the frame is shown a frame after its tick; command frames kept monotonic), `--sim=inline|isolate` (real time `isolate`, capture `inline`).

**Equivalence:**
- `route_bench --fingerprint`, HEAD vs final: identical on the TownFair dump route (4,743 lines, JIT), the treehouse seed 0–60 s (4,107) and run 013210 60–1028.6 s (28,479).
- Captures, HEAD vs final, byte-identical (frames, `events.jsonl`, `audio.wav`): TownFair route 90/100/107.9/115/122 s, treehouse 3/10.53/20/30/40/50/60 s, run 013210 60/160/300/880/885/890/1027 s — inline (the default) and also with `--sim=isolate` (lockstep across isolates).
- `sim_mirror_data_test` (treehouse 0–25 s; episode prologue 0–15 s with a replica log): `mirrorDiff` empty; `route_bench --mirror=30` on TownFair 0–130 s: 79 checks, no difference.
- A real-time treehouse route recorded with the isolate replays headless to the same events as HEAD's recording does (dialog instance ids aside, as in HEAD: the player's text resolves aren't in routes).

**Measured** (release, `--audio=off`, unattended, `--profile`; HEAD 3e06ffe vs final, same session; ms p50 / p95; "UI CPU" = tick − sim wait + paint sections):

| Stretch | HEAD gap (fps mean) | Isolate gap (fps mean) | HEAD UI CPU | Isolate UI CPU | UI tick HEAD → isolate |
|---|---|---|---|---|---|
| TownFair dump route 90–125 s | 25.5 / 31.5 (39.2) | 21.3 / 28.4 (45.9) | 22.7 | 19.4 | 9.0 → 4.5 |
| TownFair, panel open | 26.0 / 34.8 (37.9) | 21.7 / 30.0 (44.6) | 22.8 | 19.3 | 9.1 → 4.5 |
| TownFair late (013210, 875–905 s) | 29.8 / 37.6 (32.9) | 23.9 / 29.7 (40.7) | 27.4 | 22.0 | 12.9 → 8.1 |
| WildernessMine (013210, 155–190 s) | 9.8 / 16.8 (92) | 8.3 / 10.2 (118) | 9.1 | 7.4 | 6.2 → 4.4 |
| Treehouse D1 5–60 s | 10.2 / 17.8 (87) | 8.3 / 10.7 (115) | 9.6 | 7.7 | 6.1 → 4.1 |

- The sim's own frame in TownFair: tick 4.8 + extraction 0.3 ms; the UI waits for it ~0.01 ms (the sim finishes well inside the paint).
- Inline (`--sim=inline`, the fallback) costs +0.5 ms of tick on the same isolate (extraction 0.35 + replica apply), frame gap unchanged (29.6 vs 29.5 ms in an earlier, busier session).
- Pipelining adds one presented frame between an input and its display (spec C-e); `--sim=inline` keeps HEAD's latency.

**What remains for 60 fps in TownFair** (isolate, ms p50): paint 13.8 (shadows 5.9, scene render 7.2, scene update 0.45, overlay 0.3) + UI tick 4.5 (look 1.6, binding 1.25, particles 1.2, view apply and host sync ~0.4) = 19.4; the gap is that + ~2. 60 fps needs ≲ 14.5 ms here:
- **C2-3, the look's CPU side on the sim** (~1.6 ms): the LookBinding split (constants computed on the sim, written on the UI).
- **Particles on the sim** (~0.6 ms of simulation; the fill needs the frame's camera).
- **D2, the paint** (~3 ms): a patched Flutter GPU (per-pipeline caching, no per-draw metadata copies; estimated 3–5 ms) or a TtMesh colour-pass vertex stage without the 40-member block.
- GC: the sim's allocation still pauses the UI isolate (one heap); paint sections read ~0.2–0.3 ms higher with the sim running.

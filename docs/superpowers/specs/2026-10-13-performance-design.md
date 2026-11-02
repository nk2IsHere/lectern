# Performance: responsive UI, 60 fps, job system and streaming

Status: decided 2026-10-13; phases A, B, C1, C2 and D built 2026-10-13/15; the look's CPU side on the sim (C2-3) not built.
Later rounds have their own records: audio preload, the native mixer, the patched engine (perf E), mcsm8, perf3 and perf4.

## Decision

Decided 2026-10-13: performance comes before further gameplay systems.
Targets: the Flutter UI (window, panel, input) never waits on game work; the game runs at ≥ 60 fps (later made a hard per-scene target on the reference Mac, see docs/memory/goals.md); a job system with background streaming and preloading removes load hitches.
Fidelity does not change: the game's logic, frame order and outputs stay as they are.

Starting point (measured on an M2 Pro, release, treehouse): about 25 fps, everything on the UI isolate at 35 ms a frame, GPU raster under 1 ms.
About 30 % of UI-isolate time went into turning property-key names into keys (a `RegExp`, UTF-8 and a CRC64 hex round trip per lookup); most hitches were lazy loads.

Rulings:

- **Phases in order, each shipped green:** A hot paths, B job system and preloading, C the simulation isolate, D the render's per-draw cost.
- **Measurement lives in the repo:** the player's `--profile=<dir>` and the headless `packages/mcsm_game/tool/bench.dart`.
- **Preloading is driven by the game's own signals**, and an asset the logic asks for is ready at the same game moment as before, so the logic never observes load timing and recordings stay exact; a synchronous miss still loads in place and is logged as a `hitch`.
- **Pipelining in real time only:** the sim computes frame N+1 while the UI presents frame N (input latency ≤ 1 frame); captures and headless runs stay in lockstep and bit-exact.
- **Draw-cost cuts are exact:** the same passes and pixels; flutter_scene is vendored so engine-side cuts are reviewable patches.

Alternatives considered: shared memory between isolates (unsupported by the Dart VM); a separate heap for the sim (`Isolate.spawnUri` is unsupported in AOT Flutter, and separate heaps were later rejected in favour of one address space with single writers).

## Current design

- **A, hot paths:** memoised symbol keys and precomputed int keys in hot callers; per-`PropSet` versions so the look and binding refresh only changed agents; lighting reuse when an object's inputs are unchanged.
- **B, jobs and preloading:** `packages/mcsm_jobs`, a pool of worker isolates with priorities, cancellation tokens and stats; `SliceIndex.prefetchChore` / `prefetchClip`; the `Preloader` (mcsm_game) follows `DlgPreload` and `ScenePreload` chains, played chores and their nested chores; a dialog lookahead preloads every branch ahead and frees a choice's outcomes not taken.
  Worker isolates share the heap with the UI isolate, so their garbage costs frames.
- **C2, the sim isolate:** `SimHost` owns the `GameSession`, input, recorder, autopilot and audio bridge; `IsolateSim` runs it one frame ahead in real time, `InlineSim` in captures (`--sim=inline|isolate`).
  The UI isolate keeps a replica (`Runtime.replica`, `GameView`) fed by property, agent and placement deltas; the binding, look, particles and world text run on it.
  Reads with game side effects (property views, camera caches, text resolves) are replayed to the game in the same order, so captures stay byte-identical.
- **D, per-draw cost:** flutter_scene vendored in `third_party/flutter_scene` with numbered patches (`PATCHES.md`); run-stable draw order (P1) so captures compare byte for byte across builds; fewer bindings per draw, no work for undrawn skins, no per-draw allocation.
  The remaining native floor led to the patched engine (perf E record).
- **Pipeline prewarm** at scene load (`--prewarm`), and shaders compiled at build time on the patched engine.
- **Tools:** `--profile` (per-frame phases, Flutter timings, audio blocks, `summary.txt`), `--gpu-bench`, `route_bench --fingerprint` for exact equivalence, `apps/mcsm_player/tool/scene_bench.sh`.
- **Open:** the look's constants and particles on the sim; remaining paint cost in crowd scenes.

## Links

- docs/areas/perf.md, docs/areas/engine.md, docs/areas/runtime.md (sim isolate)
- docs/superpowers/specs/2026-10-15-audio-preload-design.md, docs/superpowers/specs/2026-10-16-perf-e-engine-design.md, docs/superpowers/specs/2026-10-21-zero-copy-poses-design.md, docs/superpowers/specs/2026-10-27-perf3-gbuffer-instancing-design.md, docs/superpowers/specs/2026-10-27-perf4-dart-side-design.md
- Code: `packages/mcsm_jobs`, `packages/mcsm_game/lib/src/preloader.dart`, `packages/mcsm_game/lib/src/sim/`, `apps/mcsm_player/lib/src/sim/`, `third_party/flutter_scene/PATCHES.md`

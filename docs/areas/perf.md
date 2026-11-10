# Performance

## What it is

The target is at least 60 fps in every scene on the reference M2 Pro: frame time ≤ 16.7 ms at p99 and max, with memory bounded through an episode ([goals](../memory/goals.md)).
Every optimisation keeps frames, events and audio byte-identical.
Work now goes only to the heavy scenes (crowds and mesh-heavy shots) and to structural causes.

## Code

- The sim isolate and replica: `apps/mcsm_player/lib/src/sim/`, `packages/mcsm_game/lib/src/sim/`.
- Loads and preloads: `packages/mcsm_jobs` (worker pool), `packages/mcsm_game/lib/src/scenes/preloader.dart` (the dialog lookahead), `apps/mcsm_player/lib/src/app/session/scene_hosts.dart` (paced GPU builds), `apps/mcsm_player/lib/src/sim/audio_preload.dart`.
- GC pacing: `apps/mcsm_player/lib/src/app/gc_pacing.dart`; the macOS frame limiter: `app/platform/metal_frames.dart`.
- Profiling: `apps/mcsm_player/lib/src/app/debug/profiler.dart` and the panel's frame graph; `tools/profiler/`.
- Headless benches in `packages/mcsm_game/tool/`: `bench.dart`, `route_bench.dart`, `sim_gc_bench.dart`, `preload_check.dart`, `snap_bench.dart`; the per-scene player benchmark is `apps/mcsm_player/tool/scene_bench.sh`.
- Engine-side cuts live in `third_party/flutter_engine`, `flutter_gpu` and `flutter_scene` ([engine](engine.md)).

## How it works

### The process model

- The game runs on its own isolate; the UI isolate keeps a replica and runs the binding, look, particles, world text and paint.
- S2's frame plan is built on a third isolate (the S2 build isolate) with a replica of its own, fed by the UI with each snapshot and draw answer just before the UI's replica applies it; the plan comes back through an identity-keeping codec and the UI isolate only records it ([spec](../superpowers/specs/2026-11-09-s2-plan-off-ui-design.md)).
- All isolates share one heap and one isolate group: young collections stop them all, so allocation on any side costs the others' tails.
- Per-frame structures have one writer; the sim hands the UI a snapshot each frame (packed float32 poses, deltas); a zero-copy ring of native slots is the designed next step if the copy matters.
- The player's sim runs at about half the IPC of headless: other threads' cache and memory traffic and the group's scavenges, not waiting or clock.

### What is in place

- Hot paths without per-frame allocation or lookups (chore evaluation, binding, look constants written in place, packed poses, indexed walks).
- Loads off the frame: worker parses, paced GPU builds, pipeline prewarm at scene switches, precompiled Metal shaders, every UI scene loaded at startup, a dialog lookahead that preloads every branch ahead and frees a choice's untaken outcomes, preloaded decoded audio.
- Exact skinned culling, one G-buffer pass on every backend, instanced shadow maps across atlas tiles (the G-buffer and colour pass instancing exists but is off: slower at today's per-draw cost).
- The patched engine's per-draw cost (~0.6 µs) and mixed attachment formats (RGBA8 occlusion), a 64 MB new generation in release builds.
- GC pacing (`--gc=paced`, default; `--gc=vm` is the VM's policy): no idle-time full marks; GPU memory relief when Flutter GPU memory grows by 256 MB; shadow atlases of recent layouts reused.
- The sim answers before its audio bridge; triggers, the attachment scan and the struct clock no longer recompute every frame; the manifest decodes lazily; each GLB is read once.
- The native audio mixer renders in the device callback, so isolate stalls no longer cause underruns.
- QTE starts: QuickTimeEvent.lua slows a scene for good when `GetFrameTime()` exceeds 34 ms at a prompt, so timer and UI chores the preloader would miss are prefetched; the binding is faithful to the exe's frame dt.
- S2's frame builder keeps what an agent's keys give (materials, lights, blend modes, its meshes' batches) while the agent's property set and version hold, an agent's BufferObject while its world and last world hold bit for bit, and one skinning BufferMesh per mesh, places agents lazily, continues each skinning joint's chain from its nearest ancestor's product, and allocates nothing per draw for culling or texture lookup; its plans stay byte-identical (`s2_plan_check --out`).
- S2's mesh passes keep a still batch's draw from frame to frame: a draw binds the frame's own blocks (BufferCamera, BufferScene, a light group's blocks, a rig's BufferLightCin, a shadow view's camera) by role (`S2FrameRole`, an empty block of its own whose bytes each plan gives in `frameBlocks`), so the G-buffer, main, cascade, local-shadow and rig-shadow passes return the same draw object, per batch and pass slot, while its program, agent keys, BufferObject, overrides and engine textures hold (`mesh_draw_kept.dart`); a kept draw also skips its program lookup.
  The runner, the plan JSON and the plan diff bind a role's bytes for the frame (`S2FramePlan.block`); the runner keeps a recorded draw's shaders, pipeline and vertex sources for the draw object.
- Per frame the builder also keeps each mesh's world box and light-space rectangle while its agent's world holds (the cascades' shadow scene), culls the opaque draws once for the G-buffer and the main pass, sorts them by one packed integer per draw through the same MSVC sort over indices, ranks the skinned meshes once, hashes an agent name's Symbol once, places a rig's lights only when their rotation is read, and looks up its per-agent memo slots once a walk.
- S2's first frame of a scene reads only the slice files it needs (GLB heads, the materials directory, the rigs before the slice-wide material index); for agents new to the frame the builder lists the draws they could make and the runner makes their shards, pipelines, meshes and textures ready before recording, so a cut does not compile pipelines.
- S2's slices carry every Metal shader compiled (the slicer's Metal libraries in the bundles' `compiled` field, patch 0004), in shards of 25 entries, so no S2 shader compiles at run time; what remains at a shader's first use is the pipeline-state compile (up to ~70 ms a frame on the owner's BeaconTown route). With the Metal caches cold for the slice's shaders, the route's `s2.pipelines` drop from 1.8 s (676 ms on one frame) to 0.17 s (72 ms) and its scene warm-up (`load.s2warm`) from 4.4 s to 2.1 s, and the recap's pipelines from 1.1 s to 11 ms; with warm caches, where macOS had kept the source compiles, the smaller shards still read less (a BeaconTown frame's replay 0.46–0.57 s against 0.57–0.72 s, the recap's warm-up 4.1 s against 4.1–4.3 s). In shards of 200 the libraries had made warm-cache loads slower (the recap's warm-up ~0.5 s), as a player reads a whole shard for any one of its shaders.
- In real time a scene switch's hold also warms S2's renderer for the new scene: the draws of every agent with meshes, hidden ones and hidden meshes too (`S2FrameBuilder.sceneDraws`), made ready before the game ticks again (`load.s2warm`), as the exe reads a whole scene in its blocking open; the recap's first frame (1.3 s with warm shader caches, 4.7 s cold) and its cuts' first draws no longer stall play ([s2/exe](../formats/s2/exe.md) "The recap at the wall clock").
- An S2 slice's scene hosts (3D and UI) keep only the agents' nodes (`SceneHost.drawn`): no prefab GLBs, textures, S1 look, particles, texts or poses, which S2's renderer never drew. On the owner's route the switch to BeaconTown had held the game 10–12 s composing its 1,831 GLBs (3.3 s on a worker), realizing their textures (4.8 s) and building S1's look (3.3 s): the 13 s freeze at 302.08 s. Its host now loads in 0.5 s and the treasure room's in 0.15 s (from 1.3 s), the player's footprint after the switch is 3.4 GB instead of 6.5, and the route's captures through the switch are byte-identical.
- S2's frame plan is built on the S2 build isolate (above); the codec sends the objects the runner keys its GPU objects on once and names them by id after, so the UI's plan shares them as the builder's does (a byte block is compared with its sent copy once a message; strings cross once into a table both sides keep, so they read back as the same objects every frame; a draw sent by value in two messages in a row is kept on both sides and named by id after, so a kept draw's resources cross once and it reads back as the same object), and the UI isolate decodes and records (`s2_plan_check --codec` sends every frame through it, plans unchanged).
- S2's shader index answers `containsKey` by lookup (MapBase walked all its shaders, once per recorded draw: ~200 ms a frame in BeaconTown's heavy shots), and a frame places its camera once (the opaque sort placed it per comparison).
- S2's recording binds by object (shader slot indices, sampler and texture objects, record pipeline keys), sends a pass only the state and bindings that changed since its last draw with the same shaders, shares one compute pass among consecutive dispatches, and reuses per-input buffers for per-frame texel data (skinning palettes).

### Where it stands (late October measurements, loaded machine)

- Most scenes hold 60 fps at p95; frames over 16.7 ms remain in a few percent of frames in the heavy scenes.
- Sim-bound: TownFairHall (+Redux), TheEndMansionLab, the portal rooms, SorenCourtyard 104 (the heaviest sim, ~7 ms p50); the next structural item is the Lua stack boxing every number.
- UI-bound: TownFair, WildernessTile, the Ellie scenes; the remaining per-item work in look, binding and passes is spread thin.
- The recaps are load-bound (paced GPU builds, worker parses and the GC they cause).
- The shadow and glow work of 2026-10-31 added passes and CPU work, so a fresh per-scene measurement is due ([goals](../memory/goals.md)).
- S2's Ep201 BeaconTown on the owner's route (2026-11-10, the reference Mac with ~15 GB of swap in use, load ~4; the display runs the loop at 120 Hz, and the route's frames step its recorded dt): in normal shots (305–350 s) 77–79 S2 pictures a second.
  The heavy shots (379–390 s, the live slice with Metal libraries) are two shots.
  From 383.6 s (~770 draws a plan, 6.4 s of wall time) 66–67 new pictures a second (base 56.5), a picture every 12.8–13 ms at p50 and 22–23 ms at p90 (16.5 and 25–26); per plan ~11 ms building, 1.6 ms encoding, 0.7 ms decoding and ~7.5 ms recording (13, 2.7, 1.4 and 7.3), its wait from build request to arrival ~15 ms at p50 (~21); the GPU's own time a picture ~10.8 ms (13.2), and no plan waits for room on the GPU.
  The title shot before 383.4 s (~2,990 draws a plan; the owner's recording ran at ~10 frames a second there, so its 45 route frames take ~1.2 s) shows 14–16 new pictures a second (base 20–21): a plan builds in ~21 ms (base 30) and encodes in ~4 (11), but records in ~21 ms on the UI isolate, so plans arrive two or three at a time and only the last of a frame's shows.
  Over the whole window 60–62 plans a second against base 51.5 (A/B interleaved, `s2.awaitPlan` p50 15.5 against 21.4 ms).
- The same shots building on the UI isolate (before the kept draws): 59–60 and 41 pictures a second, gap p50 15.5 and 22 ms; without the shader-index and camera fixes, 11 and 3.7.

## How to check it

- Measure on a quiet machine through the measure lock, in short windows (`--start-at=t:<s> --until=<s>`), A against B interleaved on the same machine; note the load with each number.
- Prove equivalence first: captures byte-identical (D1 and the capture sets), `route_bench --fingerprint` identical over several routes, `--mirror=1` clean, isolate-mode event logs identical.
- `--profile=<dir>` writes `frames.jsonl` (every section, `load.*`, `gap`, `loop.lag`, `loop.untimed`, paint passes and draw counts), `stalls.jsonl`, `timings.jsonl` and `summary.txt`; the sim adds `sim.tick`, `sim.tickCpu`, `sim.tickIPC`.
- S2 adds `s2.<group>` (the builder's pass groups, `s2.loads` its slice reads, `s2.potential`), with the build isolate `s2.build` and `s2.encode` (its time per plan), `s2.decode`, `s2.forward` (the UI's), `count.s2.plans` (plans landing in that frame: they arrive between frames, so a frame may sum two or three, of which only the last shows; count the pictures shown as frames with a plan) and `count.s2.planInts`, `s2.record` (split into `.setup`, `.render`, `.compute`; it runs in a microtask, so it also shows in `loop.untimed`), `s2.recordLoad`, `s2.pipelines`, `s2.prepare` and `count.s2.draws`/`dispatches`; the runner's values are the previous frame's.
- With the build isolate a frame's wait splits into `s2.awaitPlan` (build request to the plan's arrival) and `s2.awaitRoom` (arrival to room on the GPU); `s2.gpu` runs from submission to completion, so with two frames on the GPU it counts the wait behind the frame before, and `s2.gpuOwn` is the frame's own GPU time (from its submission or the previous frame's completion, whichever is later).
- A frame's `gap` is the wall time since the previous frame began: a long tick's sections (`load.host`, `syncHosts`, `tick.total`) are in the record before the one with the gap.
- A fast-forward start (`--start-at`) skips the frames that asked for a scene's background load (S2's `Game_PreloadAndAddScene` at the treasure room's start), so a switch to a scene added before the start loads its host in the switch's hold; a run from before the add measures what play does.
- The S2 builder headless: `dart run tool/s2_plan_check.dart <slice> - --script=… --chore=… --time=… --bench=<n> [--bench-ticks]` in `mcsm_game` (JIT; `--bench-ticks` moves the game between builds as the player does); a VM-service CPU profile of it finds the hot spots.
- `--gpu-bench` gives Flutter GPU's CPU cost per draw, bind and pipeline switch.
- Allocation rates come from `--verbose_gc` (headless `sim_gc_bench.dart`) or allocation traces on a profile build of the stock engine; Dart 3.13's allocation profile reports heap contents, not rates.
- `tools/profiler/bin/heap_report.dart` sums a heap snapshot's classes by retaining path; `sample <pid>` gives native stacks (symbols from the engine's dSYMs or `--split-debug-info`).
- `MCSM_GPU_PASS_LOG` plus `tools/profiler/gpu_trace.sh` time GPU passes; per-pass times inflate when the GPU has slack.
- Real-GPU Linux A/B runs on the workstation (headless compositor at 60 Hz, cores pinned for headless benches) compare pairs on that machine only.

### Diagnosing a long frame gap

| Signal | Cause |
|---|---|
| `loop.lag` ≈ the gap | the isolate was busy: look at the frame's sections |
| no lag and no Flutter frame | the OS or engine stopped frames (window visibility) |
| `load.*` | a lazy load |
| sim wait high, game phases high, no load | the sim's own frame, or a CPU-loaded machine |
| `loop.untimed` high | the UI isolate held outside our timed work: GC pauses, Flutter build/layout (the panel), timers, the OS |
| gap well above the bars, nothing untimed | idle: display refresh, the GPU or the OS |

## Open items

- S2 scene swaps: the switch into BeaconTown on the owner's route holds the game 3.7 s (from 12.4–14.0 s on the same slice, with Metal libraries): the host's 0.5 s and S2's own scene warm-up, which runs since its light-group fix, 15,600 draws in 3.1–3.2 s (the listing on the build isolate 2.2–2.3 s, loads 0.8 s with textures 0.2 s, pipelines 18 ms). Its first frames no longer load in play (they had 0.17 s of loads). The exe adds BeaconTown in the background from 75 s, so its open finds the scene loaded; a warm-up started at the scene's add and paced over the frames is the next cut, then a smaller listing (each potential draw's whole plan is built and sent back). The swap into the caves is off the owner's route and unmeasured.
- The heavy scenes listed above; the Lua VM's boxed numbers; the UI's spread-out per-item work; recap loads.
- Retained or indirect command encoding for static items, if per-draw encode remains the UI's largest cost.
- The fresh per-scene measurement after the 10-31 visual landings.
- S2's heavy shots: BeaconTown from 383.6 s holds 66–67 pictures a second but 10 % of its pictures still come 22+ ms apart; the title shot before it (~2,990 draws) shows 14–16.
  There both isolates are over budget: a plan builds in ~21 ms and records in ~21 ms (~7 µs a draw), and plans that land in the same UI frame are recorded though only the last shows.
  The build isolate is the busier one (a CPU profile of the shots: ~99 % busy, ~84 % of it building): the cinematic rigs' shadows (~18 %: each rig poses every member's bone palette for its volume before its cull, and the frame source's joint rows are its largest cost), the frame's agent walk (`S2RuntimeFrameSource.agents`, placement), the cascades, the skinning dispatches (their palettes per skinned mesh), the light environment and the codec's draws that are not kept (post, UI views, dispatches).
  On the UI isolate per draw recording (the engine's binds and draws) and SceneBinding.apply's walk over every agent state for the nodes-only S2 hosts (`_touchedAgents`), and forwarding snapshots to the build isolate.
- The build isolate's replica, slice index and builder add ~0.3–0.8 GB to the footprint.
- S2's scene warm-up reads and uploads a scene's meshes and textures and makes its pipelines on the UI isolate, in the switch's hold; the pipeline-state compiles remain (a Metal binary archive, [engine](engine.md) "Open items").

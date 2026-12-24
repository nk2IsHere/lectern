# Performance

## What it is

The target is a stable 120 fps at 3840 × 2160 on the workstation's RTX 4060 Ti (the owner, 2026-12-16; the Mac's frame
rate is later work, [decisions](../memory/decisions.md)). The frame graph is flat: in each 45 s window the worst 1 % of
frames take at most 9 ms and under 0.5 % take over 12.5 ms, with the pacer off. Scene-switch holds count apart. Each
stage has a budget at the worst 1 %: the GPU 7.5 ms, the build 7, the record 6 and the sim 6, with no collection inside
a frame. Every change keeps frames, events and audio byte for byte. The census of the game's windows on the RTX
("Numbers" below) is the scoreboard.

## Code

- The sim isolate and its view: `apps/mcsm_player/lib/src/sim/`, `packages/mcsm_game/lib/src/sim/`.
- The frame store: `packages/mcsm_game/lib/src/ecs/` (the schema `sim.yaml`, the sim's writer and the views' readers),
  over prismarine's `prismarine_ecs` (its `docs/areas/ecs.md`).
- The frame loop: `apps/mcsm_player/lib/src/app/session/` (`render_host*.dart`, `build_isolate.dart`, `session_step.dart`)
  and `apps/mcsm_player/lib/src/app/realtime/`.
- Loads and preloads: `prismarine_jobs` (the worker pool and `MemoryRoom`), `packages/mcsm_game/lib/src/scenes/preloader.dart`
  (the dialog lookahead), `apps/mcsm_player/lib/src/app/session/scene_hosts.dart` (paced GPU builds),
  `apps/mcsm_player/lib/src/sim/audio_preload.dart`.
- GC pacing, frame pacing and the macOS frame limiter: `prismarine_loop` (its `docs/areas/loop.md`) and the player's idle
  points in `apps/mcsm_player/lib/src/app/realtime/realtime_gc.dart`.
- Profiling: `FrameProfiler` and the panel's frame graph (`prismarine_debug`), the player's `debug/profiling.dart`, and
  prismarine's `prismarine_profiler` (heap, allocation sites and the VM service's CPU profile), run with
  `dart tools/profiler/profiler.dart <tool>`.
- Retained per-frame collections: `prismarine_kept` (`KeptMap`, `KeptSet`, `KeptList`).
- Headless benches in `packages/mcsm_game/tool/`: `route_bench.dart`, `route_plan.dart`, `plan_check.dart`,
  `alloc_check.dart`, `alloc_run.dart`, `sim_gc_bench.dart`, `snap_bench.dart`, `preload_check.dart`, `warm_check.dart`.
- Engine-side cuts are in prismarine's `third_party/flutter_engine` and `third_party/flutter_gpu` ([engine](engine.md)).

## How it works

### The process model

- Three isolates share one heap. The sim runs the game. The build isolate builds each frame's plan. The UI isolate
  records the plan and runs the binding, the screens and paint
  ([spec](../superpowers/specs/2026-11-09-s2-plan-off-ui-design.md)). A young collection stops every isolate, which
  makes allocation on any of them lengthen the slow frames of the others.
- Threads have one of two roles (`prismarine_jobs/lib/src/thread_roles.dart`). The frame's work (the sim's tick, the
  build, the stream feeder) runs with the UI's threads. Background work (the job pool, scene parses, mip chains, the
  decode cache, the snapshot shadow) runs below them: utility QoS on macOS, below normal on Windows (out of EcoQoS),
  and on Linux a nice 10 below the frame's work, which asks for a 1 ms EEVDF slice on kernels from 6.12. A niced
  process (a gate, an unattended run) keeps its threads where they are.
- The sim writes the frame store, columns in native memory that the other isolates read in place
  ([design](../superpowers/specs/2026-12-15-ecs-frame-store-design.md)): each live agent name's placement, anchor,
  world pose, visibility, look keys and order, the camera and the skeletons' joint names. The sim begins a frame's slot
  when it publishes the one before and writes an agent's anchor at each write of its transform. At the frame's end it
  writes the noted poses, the worlds that changed and the look keys. A frame without a free slot keeps what it noted
  and the next frame writes only that. Every view keeps the slots that arrive and binds the slot of the snapshot that
  it applies. The snapshot carries only what the store does not: the live agents, the attachments and the property
  delta, which both views still apply to their replicas. `MCSM_ECS=off` turns the store off and the records on.
  `MCSM_ECS_CHECK=1` compares each slot with the build isolate's replica and fails at the first difference.
- The store's systems run in stages of a `Schedule`, over the columns, on a `WorkerPool` of isolates that write their
  own chunks of the slot under construction (prismarine's `docs/specs/2026-12-16-ecs-workers-design.md`). The sim's
  poses run as such a system ([computation on the store](../superpowers/specs/2026-12-16-ecs-compute-design.md),
  [part 2](../superpowers/specs/2026-12-16-ecs-compute-part2-plan.md)).
- The player's sim runs at about half the IPC of headless: the other threads' cache and memory traffic and the group's
  collections, not waiting.

### The frame pipeline

In paced real time each display frame's step applies the sim's frame, asks the sim for its next frame and asks the
build isolate for the plan of the frame. The plan and the sim's next frame arrive about a build later, at about the
same time. While a step awaits the sim's frame, a plan that arrives is held (`RecordHold`): the step asks for the next
plan first and then records the held plan while the next one builds. A step that asks for no plan ends the hold in
`Session.apply`. A scene switch ends it before its hosts load. Captures await each plan in turn and hold nothing.
Without the hold the record of about 3 ms ran before the step. Build and record then ran one after the other for
about 80 % of the plans in Beacon Town (2026-12-16, 86 to 102 pictures a second against 108 to 116 with the hold).

A frame paints the picture that prismarine's `FrameRunner.takePicture` gives. A plan finishes on the GPU about one
display frame after its step. Frame Delivery in Settings, Graphics (`frame_delivery.dart`) sets the runner's
`pictures`: Smooth, the default, shows each finished picture in turn, two display frames after its step. Low Latency
shows the newest one, one or two display frames after its step. It left 6 % of Beacon Town's and 16 % of the
courtyard's pictures unshown.

At most two plans are on the GPU at once (`RenderHost._gpuFrames`). The runner keeps three copies of each frame buffer.

### Allocation rules

Per-frame code allocates nothing it can avoid ([decisions](../memory/decisions.md) "Retained frame state"). The `alloc`
lint lists the places where it does ([testing](testing.md) "Code checks"). These rules come from the AOT compiler's
output.

- No closure that captures a local. Its context is allocated on every call, whether the closure's path runs or not.
  Use `??=`, `agentMemoGet` and `agentMemoPut`, or methods.
- No tear-off of a numeric helper. A small numeric helper that hot code calls is marked `@pragma('vm:prefer-inline')`.
- Doubles and large ints do not pass through named optional parameters in hot calls, which are not unboxed.
- No hot method has the name of a selector that dynamic receivers call, such as `add`.
- Typed data is read through one class. A `Float32List` that may be a view, a typed list read through a `List<double>`
  parameter or getter and doubles passed through a function-typed callback box each value. Profile after each change
  to a per-agent walk.
- Flutter GPU's leaf natives take kept native pointers (flutter_gpu G11).
- A property set's own keys are records of the property store's own ECS store, read with one int64 compare of the
  crc64 in the probe.
- The property store's rows grow in place. Their store reserves address space for 1,048,576 sets and 8 million records
  a pool and commits what its pools and capacity hold. A full pool or a full capacity doubles every pool and the
  capacity that are more than three quarters full, in place within the room (`FrameWriter.grown`). In Fred Town to
  1800 s on the workstation, headless, the grows at 65,536 and 111,713 sets take 0.16 and 0.27 ms, where copies into a
  new layout took 34 and 46 ms. On the Windows tablet a copy took up to 206 ms and a grow in place takes up to 1.2 ms,
  most of it the commit of the doubled pools. A scene's open (`PropertyStore.growAhead`) grows the pools and the
  capacity that are more than half full and makes the Dart tables of the records' and the answers' values at least
  twice as long as the ranges in use of their pools. The store then grows in play only when its records or sets grow
  by half between two opens, and a table when its records double. In Fred Town the tables grow between opens only in
  the load before the first open, at most 9 ms, and the first open doubles the table to 2 million values in 25 ms.
  The prop_grow benchmark at 120,000 sets on the tablet has no grow in play over 1 ms, with 473 MB of private bytes at
  most and a working set of 263 MB, where main had 389 MB and 373 MB. The store has one slot, as no reader reads it.
- No walk over a map's keys on a per-frame path: a walk makes two iterator objects. Use `forEach` through a tear-off
  made once in a `late final` field.
- No VM collection is cleared and refilled per frame. Per-frame scratch is a `KeptMap`, `KeptSet` or `KeptList` field of
  its owner, or a typed list refilled by index. A list gathered each frame and kept while it holds the same objects is
  `keptCopyOf`'s.
- No `BytesBuilder(copy: false)` for bytes written one at a time. A writer that runs each frame writes into a buffer
  that it keeps.
- `double.compareTo` boxes both doubles. A top-level or static `double` boxes each value written to it. `clamp` on a
  double boxes its receiver: compare in place. `int.toDouble()` on an int not known as a small integer allocates:
  `count + 0.0` converts in place.
- `toLowerCase` makes a new string. A name lowercased each frame goes through `lowerName`'s memo.
- A file that a frame's loads read once is read into native memory and freed after that use (`GameFile.readOwned`).
  A native list does not leave its isolate through `Isolate.exit`.
- Matrix products for blocks go through the typed cores (`matrixMultiplyInto`, `matrixInverseInto`).

### Kept frame state

Each isolate keeps the state that it owns from frame to frame and changes it in place
([spec](../superpowers/specs/2026-11-14-retained-frame-state-design.md)). Work follows changes, not the size of the
scene ([S2](../superpowers/specs/2026-12-14-change-driven-build-design.md),
[S1](../superpowers/specs/2026-12-14-s1-change-driven-build-design.md)). Every such change keeps the plans byte for
byte (`route_plan --digests`).

- **The build, both seasons.** The frame source numbers its agents and gives each a place version and a pose version
  beside its keys' version. Agent memos are found by number (`AgentMemo`). A look is kept while every key that it read
  reads the same (`LookKeyReads`). An agent keeps its draws while its versions, keys, rig, mesh list and texture swaps
  hold. An agent whose place alone moved keeps its draw list and places its spheres again. A change of the world's
  attachments no longer makes the frame source walk every agent. The frame source's joints come from a chunk system
  over the sim store's poses (`JointWorlds`, `BuildJoints`) for the agents whose pose changed. S1's JointInfo blocks,
  caster boxes and LightEnv points read those joints in place in the agent's `JointTable`. Skin once's table and S2's
  palettes still copy from them.
- **S2's builder.** Kept draws bind the frame's blocks by role (`FrameRole`) and return the same draw object per batch
  and pass slot (`mesh_draw_kept.dart`, `KeepSlot`). Frame roles go through rings of three blocks (`FrameSlots.roleCopy`,
  `BlockRing`). Every skinned mesh of a frame skins in one dispatch (`mesh_skin_batch.dart`). A local light keeps its
  casters and each face's draws while its casters hold (`ShadowFaceMemo`, `CasterCorners`). The casters are entities
  of the build's own store (`build.yaml`) with their posed spheres and light groups, and a chunk system
  (`ReachLights`) tests the casters that moved and the lights that changed. The key light's scene box
  and the skinned casters are kept per agent by its versions. The main pass keeps last frame's opaque order while its
  draws and sort keys hold.
- **S1's builder.** An agent keeps its sets and draws while its look, textures and sets hold. It keeps its bounds,
  lighting and joints while their inputs hold bit for bit (`_AgentSets.heldBy`, `LookFrame.solveHolds`). A posed agent's joints
  go into one flat table of joint matrices (`JointPoser.globalInto`). Each JointInfo block reads its palette's joints by
  index from that table (`JointInfoMath`). Skin once gives each JointInfo block one range of its joint table and rewrites only
  the ranges whose joints changed (`_HeldJoints`). An agent without a casting light makes no caster box. Glow, text
  and particle draws are kept by role while their inputs hold (`_GlowKept`, `_TextPart`). S1's emitters are records of
  a store of their own (`EmitterStore`), stepped only when marked as updated, with their worlds from the sim store's
  `Placement`. The sets that cast for the sun and the lamps of a look are listed once a frame with their spheres. A
  lamp finds the sets of all its faces in one walk of that list. A face makes its draws only in a frame that draws its
  map (`look_sun_casters.dart`). S2's live particles are records of a store of their own (`ParticleStore`) and a chunk
  system (`BucketStep`) simulates their buckets.
- **Pulled passes.** The G-buffer's opaque batches, the key light's casters, S2's local lights and S1's main and
  occlusion passes go as rows that the GPU culls. A pass keeps its rows at places from frame to frame and writes only
  the rows that changed; the object and material rows are shared by the passes of a frame
  ([scene instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md)). A pulled pass walks
  only from its first changed draw.
- **The plan codec.** An object that the runner keys its GPU objects on crosses once and by id after: strings, draws,
  dispatches, a pass equal to last frame's pass of its name, a role's bytes equal to the last sent. Steady bytes cross
  by id without a hash (`FrameSlots.markSteady`). A pass with a few draws changed crosses as an edit. Frame roles'
  bytes cross in native blocks that the UI reads in place (`NativePlanBlocks`).
- **The runner.** A draw that is the same object as in the last frame's pass is sent again from its record, a run of
  them in one call (kept draws, engine patches 0043 and 0044; prismarine's retained rendering design). A Vulkan pass
  whose every draw is kept is sent from one secondary command buffer (patch 0052). Binds and dispatches are leaf calls.
- **The sim.** Clip key pools are in native memory and shared by the clips of a skeleton (`Clip.settle`). The chore
  engine writes one record per animation binding into the sim's pose store (`ChorePoses`), and a chunk system (`PoseMix`)
  samples, mixes and finishes each agent's pose on 4 worker isolates, with the skeletons, plans, samplers, masks and
  mirrors in asset tables. The look-at solve stays in the chore engine. Each binding's time, contribution, chore time and length are a `Clock`
  component of the pose store, advanced by a chunk system (`ClockStep`) once per nesting depth on the pose workers. The Mover writes kept values in place. A property set keeps its parents' answers while the store's
  structure holds (`_InheritedKeys`). A save keeps a bundle's copy of a runtime set while neither set changed since
  the copy (`PropSet.edits`) and keeps its index of the bundle's entries by Symbol between saves (`BundleEntries`). A
  snapshot's restore and a LoadGame record the saved entries that equal their runtime sets as their copies
  (`adoptSavedCopies`), and a save keeps an entry of no record that holds what a new copy would hold.

### Loads off the frame

- Loads run off the frame: worker parses, paced GPU builds, pipeline prewarm, precompiled shaders, every UI scene loaded
  at start and decoded audio preloaded. A dialog lookahead preloads every branch and frees a choice's untaken outcomes.
  The native mixer renders in the device callback.
- QuickTimeEvent.lua slows a scene for good when `GetFrameTime()` exceeds 34 ms at a prompt. The preloader prefetches
  the timer and UI chores and the binding gives the exe's frame dt.
- S2 makes a scene ready before its first frame, as the exe loads it ([s2/exe](../formats/s2/exe.md)). A scene added
  in the background is listed on the build isolate for about 2 ms between builds (`FramePlanMaker.warmNext`), a mesh
  read or a mesh draw at a time, and made
  ready on the UI for about 2 ms after each frame (`FrameRunner.prepareSome`). A draw is made ready once its mesh and
  texture files are read off the UI thread (`Assets.readAhead`) and its mesh's header is decoded on the render host's
  own worker (`Assets.heads`), or after 500 ms of waiting. A mesh's header comes from the meshes, buffer views and
  accessors of its glb's JSON alone: the glTF materials, most of the JSON, are scanned past. The scene's cooked texture
  arrays are read off the UI thread and uploaded a few levels a frame within the same budget (`Assets.textureSome`). A
  scene opened at once is warmed whole in its switch's hold.
- A scene that the game is about to open is predicted and made ready ahead
  ([scene swap](../superpowers/specs/2026-11-19-scene-swap-design.md),
  [streaming](../superpowers/specs/2026-12-01-streaming-design.md)): the game's own preloads, the scenes that a scene's
  scripts lead to and the cooked preload schedule's need times. Two predictions are held while `MemoryRoom` finds
  memory to spare, one when it is short. A predicted scene's first frame finds its cooked data, programs, pipeline
  states and compute programs made.
- The game's own add of a scene reads its mesh heads on the workers and its materials between frames. The sim waits
  for those reads before the tick that adds the scene (`load.adds`, at most 3 s).
- The preload pool's workers live as long as the session's pool and take their jobs from its queue isolate
  (prismarine's `docs/areas/jobs.md`). Jobs start and finish while the sim's tick runs. Only their results wait for
  the sim's event loop. The pool has half the machine's processors as workers, from 2 to 4. The tick marks itself as
  a step of the pool, in which a worker starts a job only while fewer than a quarter of the processors run, from 1 to
  half the workers: the workers' garbage stops the tick at the group's collections. A synchronous ask for a chore or
  a clip whose prefetch still waits for a worker runs that job in the tick (`JobPool.runHere`). A lock or a wait of
  the pool that runs past its time limit writes one line to the session's log. The pool goes on.
- A job that looks up the slice's files, such as the mesh heads, the mesh bounds and the agents' base layer values,
  gets the slice's overlays from the sim with the paths that the episode holds in native memory (`SliceSeed`). Its
  worker keeps them for its later jobs. The worker reads no `metadata.yml` and no `assets.json`, which holds 57,211
  paths in 6 MB for Ep205.
- `MemoryRoom` sets how deep the reads ahead go, at most once a second, from the OS's memory figures (40 % of physical
  memory and 2 GB available, `PRISMARINE_AHEAD_BUDGET_MB`, `PRISMARINE_AHEAD_FREE_MB`, `PRISMARINE_AHEAD`).
- The parsed data that the game keeps has compact forms that read the same as the plain decode.

### Frame pacing

`--pace=auto` is the default ([design](../superpowers/specs/2026-11-17-frame-pacing-design.md), `FramePace`);
`display` and `2` to `4` fix it. The game steps on every n-th display frame, the fastest pace that the scene holds
evenly, decided once a second from late steps, steps without a picture and the stages' times (prismarine's
`docs/areas/loop.md`). The Frame Rate Limit in Settings, Graphics fixes the divisor by rate; `--pace` wins over it. A
step is whole display frames long on a grid of frame starts. Measurements for the target run with `--pace=display`.

### GC pacing

`--gc=paced` is the default ([design](../superpowers/specs/2026-11-16-gc-idle-design.md)). On an engine with the idle
call the player collects at its idle points (`--gc-idle=<min MB>:<max MB>|off`, default 16:48): after a plan is
recorded and submitted, or at a frame's end with no plan on its way, when no step runs and neither the sim nor the
build isolate works (`GcPacing.othersBusy`). The answer of either one is an idle point of its own when the other is
done. A young collection runs there when new space holds the minimum and the VM expects it to fit, or holds the
maximum. A collection costs about 0.8 ms plus 0.045 ms a MB in use and stops every isolate.

The VM's old space does not compact while its incremental compactor is on. The player compacts in rounds at idle
points (`--gc-rounds=<MB>:<percent>|off`, default 16:95, `prismarineEvacuate`). Without rounds a switch's hold compacts
the old space once it grew 256 MB (`--gc-compact`), with the mark started ahead of the scene's end (`GcPacing.premark`).
The run trace's `mem` has the old space's use and capacity.

### Memory over an episode

A closed scene's data goes with it on every isolate, as the exe lets a closed scene's resources go.

- The UI: GPU loads are held by the scenes that asked for them and let go after a close (`RunnerRelease.release`). The
  runner drops a plan buffer that no run used in 8 runs and releases a device buffer's memory with it (flutter_gpu G17).
- A closed session lets go of its renderer, its frame-end callback and its isolates' native memory.
- The C heap on Linux has at most four glibc arenas. Each release gives free pages back (`returnFreeMemory`).
- The build isolate forgets the agents that a close takes out of the game, with their mesh reads and skinning places.
- The sim lets go of parsed clips and chores not asked for since the last close and of stale lookahead prefetches,
  and every 300 s of game time in a long scene. A chore that Lua changed is held for good.
- The decoded-audio cache keeps what the last two scenes wanted, up to 256 MB in real time (`PRISMARINE_PCM_BUDGET`).
- Kept by design: the runtime property sets and their views, the rigs' material props, the save bundles (about 100 MB),
  the audio event definitions (about 94 MB) and the decoded manifest entries.

## Numbers

### The census

`worst/scripts/census.sh` on the workstation runs the 55 windows of `census_plan.py` (45 s each, all episodes, from a
snapshot) on the RTX at 3840 × 2160 and 120 Hz with `--pace=display`. `census_causes.py <round> 15` gives each frame
over 12.5 ms its first cause: a switch, a collection, the GPU, the build, the record, the sim or other (stages in
series). Rounds:

| Round | Main | Slow frames (over 12.5 ms) | Time lost past 8.33 ms | Largest causes |
|---|---|---|---|---|
| 2 (2026-12-14) | 2ba7ab7c6 | 7.48 % | 117 s | collections 46 %, build 16 % |
| 4 (2026-12-14) | 5c567660b | 1.32 % | | stages in series 38 %, collections 27 %, build 13 %, GPU 10 % |
| 6 (2026-12-16, 25 windows) | 97ac91a11 | | | the frame gap's median 8.33 ms in every window |

Round 6 ran with the frame pipeline's hold and before the build, S1, allocation and collection fixes of the same day.
Its worst windows, p50 / p90 / p99 in ms: Ep106's mansion at 3745 s (sim 4.65 / 9.87 / 36.6, build 7.59 / 10.64 / 15.5,
stalls of the sim behind the build's plan writer, fixed by skin once's joint ranges), Ep106 at 1090 s (build 6.31 / 7.52 /
12.0), Sky City (sim 6.12 / 6.91 / 8.95) and Ep105 at 1072 s (build 4.01 / 7.44 / 14.2).

### The stages on the RTX

Main of 2026-12-16 at loads of 1 to 3, p50 / p90 / p99 in ms. The GPU's time is engine patch 0055's completion time of
each record. The build is that of frames with one plan.

| Window | GPU | Build | Record | Sim tick | Pictures a second |
|---|---|---|---|---|---|
| Beacon Town (route ep201-owner, 435–490 s) | 4.18 / 4.41 / 4.54 | 3.2–3.8 at p50 | 2.6–3.2 at p50 | 4.2–4.7 at p50 | 118 |
| Fred Town (1,598–1,622 s) | 2.44 / 3.34 / 3.90 | | | 3.4–4.8 at p50 | 110 |
| The courtyard (Ep102) | 4.23 / 5.30 / 5.46 | 2.2–2.6 at p50 | | | 119.7 |
| The escape (Ep102, 745–806 s) | 5.25 / 6.35 / 10.9 | 4.6 / 6.8 / 9.3 | 3.2 at p50 | | 101–103 |
| Ep106's mansion (3,745–3,790 s) | | 2.33 / 3.07 / 4.39 | | 2.77 / 3.60 / 5.52 | 115 |
| Sky City (Ep105, 2,371–2,416 s) | | 4.2 / 5.9 / 8.4–10.4 | 1.3 / 3.8 / 8.2–8.7 | 7.1–7.2 / 8.9–9.4 / 14.9–17.3 | |

### The originals on the RTX under Wine

Minecraft2.exe runs Beacon Town's free walk at about 6.6 ms a frame on the RTX at 3840 × 2160 under Wine and DXVK,
held by its GPU, with about 2,000 draw calls and 800 dispatches a frame (2026-12-14,
`$MCSM_DATA/evidence/origperf`, `$MCSM_DATA/evidence/drawcount`). Our frame there takes about 4.2 ms of GPU with about
510 calls.

### The worst scenes on the RTX

The census ranks the windows. A frame over budget is held by its slowest stage since the frame pipeline's hold. The
windows over budget are listed under "The census" above and in the open items.

### Collections and the frame graph

A collection stops every isolate, about 0.8 ms plus 0.045 ms a MB in use. Until 2026-12-16 105 of 109 idle collections
in Beacon Town ran at the sim's answer while the step waited for it, each of those frames 10 to 13 ms; the census
counts only pauses of 3 ms or more and missed them. With the idle points only when no step runs and neither the sim
nor the build works, Beacon Town's frames over 12.5 ms went from 266 to 39 at a load of 4.5. The young collections run
at about 125 a minute there, all at idle points. Allocation per frame in Beacon Town: the sim about 90 KB, the build
about 107 KB, the UI about 12 KB; in Fred Town the build about 188 KB; in S1's escape the build about 384 KB.

### Dense ids

Agents have keys and dense slots ([design](../superpowers/specs/2026-12-10-integer-ids-design.md)). The frame
store's entities and the build's agent numbers are found by them. The ids alone moved the sim's frame by a few
percent.

### The local lights' casters and the main pass's rows

A local light keeps its casters and each face's draws while its casters hold. The main pass gives its unskinned
opaque batches as rows. The local lights' passes, caster lists and atlas cells are about 5 % of the build in Beacon
Town (two casting lights) and about a fifth at Fred Town (about ten lights, 1,660 casters a frame). Since part 4 of
the [computation on the store](../superpowers/specs/2026-12-16-ecs-compute-design.md) the reach of the lights runs as
a chunk system over the build's store, on the build isolate. The build took as long as before in Beacon Town and the
escape (2026-12-17, the RTX at loads under 2).

### S1's GPU passes

S1's main pass tests equal over the occlusion depth. The occlusion pass's caster loop reads a list of maps per
32 × 32 cell of the screen. Plan buffers without initial bytes are device-private: a host-visible copy that fell into
system memory made skin once write across PCIe in one frame of three, 10.5 to 11.3 ms. The escape's GPU p99 is 10.8 ms
at 786–806 s. On the M2 Pro the escape takes about 17 ms of GPU at 3024 × 1890 (later work).

### S2 switch holds by stage

A hold runs from the switch's request to the first picture of a plan asked after it. Its critical path is the open's sim
ticks until the game's RenderDelay lets a frame draw, then the first plan's build, its record and the GPU, with the
collections between them. A collection stops every isolate and a compaction is inside the sim's ticks. The build
isolate's listing of draws, the first plan and the UI's making ready of meshes, textures and pipelines inside the hold
are the parts that the switch work cut ([streaming](../superpowers/specs/2026-12-01-streaming-design.md)).

The step that switches is the hold's first frame. It waits for the sim's tick of the switch, syncs the hosts, waits for
the sim's draw answer and then for the warm-up of the new scene (`RenderHost.warm`). The build isolate lists the agents
that the scene's background warm-up left out and sends the draws in chunks of 10 ms, one after the other, while the UI
makes each chunk ready. The hidden agents' skinned vertices are read after the listing, while the UI makes the last
chunks ready. In Ep205's switch to the terminal montage at 2140.575 s the listing is 1,101 draws of 37 agents, 45 to
74 ms on the RTX. The first frame then lasts the sim's wait, the listing and the making ready of its last chunk, 85 ms
in one run against 103 ms with the reads, the listing and the making ready one after the other. A run that starts from a snapshot taken after a scene's `ScenePreload` misses that preload: the
montage's first chore (`env_terminalmontage_cs_toseatemple_2.chore`, 9.6 ms) is parsed in the switch's tick when the
run starts at 2120 s from the snapshot at 2083 s. It is read ahead when the run starts at 1890 s.

### Shader bundles at conversion

The entry cache of `prismarine_shaders` compiles each distinct program text once with its includes and puts each
shard's bundle together from its compiled entries
([one shader set](../superpowers/specs/2026-12-03-one-shader-set-design.md)).

### Windows in session 0

Runs over ssh on the workstation under Windows are in session 0, which has no display. The player renders on Vulkan on
the RTX, its window shows nowhere and the engine paces its frames at 60 Hz. Those numbers do not stand for play.

## How to check it

- **Equivalence first.** Captures byte for byte (D1 and the capture sets, on Vulkan on the workstation),
  `route_bench --fingerprint` identical over several routes, plans by digest (`route_plan --digests --codec`).
- **Timing on the RTX.** In the workstation's agents folder (`agents/worst` under its data root): `scripts/run.sh <tag> <lectern>
  <args>` runs the player full screen in a headless GNOME Shell of its own at 3840 × 2160 and 120 Hz (a display number
  of its own with `DN=`) and writes `runs/<tag>` (the profile, the frame log, the GPU's clock and the load). Every
  timing, profile or capture run takes the RTX timing lock (`flock locks/rtx-timing.lock` under the data root). A/B runs go back to back
  in rounds, with the load of each run noted. `scripts/pipe_table.py` gives pictures a second, plans in series and the
  stages of a run (`T0` and `T1` set the window). Builds go through `scripts/indocker.sh 'scripts/bsym.sh <tag>'`.
- **The census.** `scripts/census.sh <app> <round>` (with the lock per window), then `census_causes.py <round> 15`.
- **The GPU per pass.** postspike's Vulkan timestamp layer (`$MCSM_DATA/evidence/postspike/vkts`, built in
  `worst/agents/postspike/vkts`) writes each command buffer's and pass's GPU times. The runner's GPU times end at
  engine patch 0055's completion time. A completion callback runs after the UI's work of that moment and its own time
  overstates the GPU's.
- **The profile.** `--profile=<dir>` writes `frames.jsonl`: every section, `gap`, `loop.lag`, `loop.untimed`, the sim's
  `sim.tick` and its phases (`g.*`), the build's `render.build`, `render.buildCpu` and its pass groups, `render.encode`,
  `render.record` (`.setup`, `.render`, `.compute`), `render.awaitPlan` (request to arrival), `render.awaitHold`
  (arrival to the end of the hold), `render.awaitRoom` (room on the GPU), `render.gpu` and `render.gpuOwn` and the counts
  (`count.render.records`, `.dropped`, `.shown`, `.draws`, `.kept.*`). A row sums the sections of every plan that it
  recorded: divide by `count.render.records`, or keep to rows with one plan.
- **The frame log.** `MCSM_FRAME_LOG=<file>` writes each display tick, the engine's frame timings, each plan's ask,
  build, arrival, record, submit, GPU end and completion on one clock. `<file>.build` has the build isolate's messages.
  The player's log gets a `switch-step` line per switch with the times of its step: the sim's frame asked and arrived,
  the hosts synced, the draw answer and the end of the warm-up. A `switch listing` line gives the agents that the
  switch listed beyond its background warm-up.
- **Builds headless.** `route_plan <route> --slice=… --at=<t> --build-from=<t0> --codec` builds every frame of a route
  and gives the builds' times and kept draws; `--slow`, `--kept-by-pass`, `--snapshot`, `--switch-warm`,
  `--list-ahead` and `--read-hidden` look at parts. With `--clock=<file>` and `profiler.dart profile` a stretch gets a
  CPU profile.
- **Allocation.** `dart run tool/alloc_check.dart` in `mcsm_game` gives each isolate's bytes a frame headless in a
  product AOT build ([testing](testing.md) "Code checks"); `alloc_run --parts`, `--phases`, `--groups` and `--loads`
  split them. Sites by bytes come from the patched VM's `--heap_sample_traces` with `profiler.dart alloc_sites` and
  `alloc_flame` (prismarine's `docs/areas/profiler.md`).
- **Collections.** `MCSM_DART_FLAGS=--verbose_gc` logs every collection with its pause. `apps/mcsm_player/tool/gc_frames.py
  <profile dir> <player log>` fits the log to the frames. `--scavenge_census=<n>` and `profiler.dart heap_young` show
  what young collections copy. A run that measures collections passes `--snapshots=read` or `off`: the snapshot shadow
  of a checkout adds its own.
- **The sim headless.** `route_bench` with `BENCH_FRAMES` and `BENCH_PAUSE_AT`, `--fingerprint`, `--mirror`; `alloc_run
  --phases` for its parts.
- **On the Mac.** macOS `sample <pid>` on the release player resolves Dart frames from the build's `App.framework.dSYM`;
  an Instruments Metal System Trace attached to the player's pid gives the GPU's work per encoder.

### Diagnosing a long frame gap

| Signal | Cause |
|---|---|
| `loop.lag` ≈ the gap | the isolate was busy: look at the frame's sections |
| no lag and no Flutter frame | the OS or engine stopped frames (window visibility) |
| `load.*` | a lazy load |
| sim wait high, game phases high, no load | the sim's own frame, or a CPU-loaded machine |
| `sim.tick` far above `sim.tickCpu`, the long phase another in each frame | the sim's thread was off the CPU: a collection of another isolate, the address space's lock while another isolate maps and frees large native blocks, or a loaded machine. An off-CPU trace of the scheduler's switches (`worst/scripts/s1t-trace.sh`) gives the thread's states and kernel stacks |
| `loop.untimed` high | the UI isolate held outside our timed work: GC pauses inside a frame, Flutter's frame, timers, messages, the OS |
| gap well above the bars, nothing untimed | idle: display refresh, the GPU or the OS |
| a gap of 40–150 ms at a route's window resize | every full-size render target made again; one long frame per resize, not play |

## Open items

- A remake of the pose store (`ChorePoses._remake`) closes its old `WorkerPool` without anyone who waits for it. Four
  workers did not exit within 10 seconds in 4 of 16 captures of Episode 2's rebuilt Beacon Town, with four players at
  once on the computer. The error is caught by no one and ends a capture. Whether a worker hangs or is only late is not
  known, and what a normal session does then is not checked.
- **The stages over budget on the RTX.** Sky City's sim tick (7.1 / 8.9 / 14.9 to 17.3, its poses pass) and build (p99
  8.4 to 10.4, the agents' draws of its posed skeletons), the
  escape's GPU p90 of about 9.5 ms in its other passes and the build's p99 when agents come into view (Ep106 at 1090 s,
  8.9 ms: the agents' draws and shadow passes and a first draw that reads a rig's glb and decodes its JSON in the
  frame, 1 to 2 ms). Parts 2 and 4 of the [computation on the store](../superpowers/specs/2026-12-16-ecs-compute-design.md)
  move the sim's poses and the build's gather into parallel systems.
- **The census on main** after the day's landings (round 7, `worst/runs/c7-*`) replaces round 6's partial numbers.
- **The frame pipeline and Frame Delivery** are measured on the RTX under Linux only. Not checked: Windows, auto pacing
  with `takePicture`, latency on screen, scene switches.
- **The UI thread waits on an engine mutex** (`std::mutex::lock` in libflutter) about 15 times a second in Beacon Town,
  1 to 4 ms; its caller is not unwound.
- **Cut records** of 6 to 10 ms: 178 to 393 new draws, 91 to 440 kept draws recorded again and 750 to 1,700 draws
  walked at a cut.
- **Kept passes (patch 0052)** gave no measurable record gain on the RTX and 0.1 to 0.15 ms more GPU in Beacon Town.
- **One-frame latency with Smooth** needs a way to show a picture in the display frame after its step.
- **The remaining allocation:** Lua yields thrown as Dart exceptions in `prismarine_lua` (about 25 lists a frame), Lua
  vectors, chore colour mixes, particle objects, skinned draws remade each frame, the UI's view frames and S1's build
  (about 384 KB a frame in the escape). The player's UI isolate has no site profile on Linux.
- **The background warm-up's UI work over its budget:** a cooked pool is copied to the GPU in one step (the key art's
  largest is 5 MB compressed), a draw's own texture is uploaded whole (a 4096 × 4096 atlas about 4 to 5.5 ms) and a
  mesh's buffers are made in the draw's step. In Ep203's warm-up of the key art at t 341.6 (trace c9t-ep203-ahead,
  0.5.1) the decode of whole mesh heads was 75 % of the UI's samples in `prepareSome`, the buffers 9 %. A 23 ms frame
  there was 8 ms of two heads' JSON and 15 ms of an old-space collection on the UI thread, whose finalizers unmapped
  the read-ahead files that the GC let go (`FinalizablePersistentHandle::Finalize`, `munmap`). Not measured in the
  player since the heads moved to the worker: the frames of that warm-up, the collections and the ep203 stall at t
  340.9 (78 ms of loop lag, a 67 MB texture array of the key art decompressed in one frame). Not checked on macOS and
  Windows. Later in the same warm-up the key art's house blocks (obj_houseSurfShopBBlocks and the others, hundreds of
  meshes an agent) held the build isolate's listing 12–37 ms a step against its 6 ms, with the sim's prefetch of their
  materials (`MaterialRuntimeProps.prefetch`) beside it. The UI stopped at the group's scavenges. The listing now stops
  inside an agent. Not measured in the player since.
- **The preload jobs at a switch:** the pool's workers cut the jobs' waits in the queue at a switch (route_bench
  `--realtime --preload`, two runs each; frames are the sums of the four slowest frames of the switch). On the tablet
  the switch's frames stayed within the noise. In 4 cores of the shared workstation they spread wider with the workers.
  Not checked: the switch's frames on frodo and on macOS.

  | Switch, machine | fix-switchload: waits, frames | Workers, 1 in the tick | Workers, 2 in the tick |
  |---|---|---|---|
  | Ep205 at 2140.7, the tablet (4 cores, 8 threads, 4 workers) | 254–337 ms, 366–482 ms | 71–78 ms, 412–420 ms | 22–25 ms, 416–420 ms |
  | Ep102 at 1254.9, the tablet | 149–165 ms, 410–593 ms | 29–40 ms, 480–499 ms | 8–13 ms, 439–443 ms |
  | Fred Town at 1746.4, the tablet | 64–69 ms, 101–102 ms | 18–22 ms, 105–108 ms | 17–23 ms, 107–117 ms |
  | Ep205 at 2140.7, the workstation in 4 cores | 181–213 ms, 243–268 ms | 46–70 ms, 301–512 ms | 23–58 ms, 308–536 ms |

  Two or three workers at Ep205's switch on the tablet left waits of 146–151 and 67–99 ms. The player on the tablet
  gave the same state at the end of Ep102's two switches, of Ep205's switch and of Fred Town's on main, fix-switchload
  and the workers, with no warning of the pool. The time to the first frame after a switch, which the tablet's GPU
  holds up, was 1,281, 1,219 and 1,187 ms at Ep102's 1254.9 and 2,985, 2,068 and 1,643 ms at Ep205's 2140.6, one run
  each. Resident memory stayed the same with the workers. Headless over Ep102's and Ep205's switches the peaks were
  445–469 and 1,018–1,079 MB on the workstation and 393 and 999–1,011 MB on the tablet on both builds. 45 s after the
  last frame, past the workers' idle end, the tablet held 393 and 340 MB after Ep102 and 950 and 951 MB after Ep205,
  with private bytes the same on both. In the player on the tablet the private bytes peaked at 2,242–2,257 MB over
  Ep102's switches and 4,063–4,143 MB over Ep205's on all three builds. A run parses either 1 or 19 to 29 clips in the tick at
  2140.675, on both. Those clips' jobs are queued in that tick and end in it.
- **Loads under the target:** a scene's first frames still make draws' pulled forms; the key art's whole listing takes
  4 s of one core; the workstation's game folders are on its spinning disk (a cold start holds its first switch 16 to
  17 s).
- **Memory:** the shader shards of a closed session stay registered in Impeller's library; pipelines are one per shader
  pair and mesh (about 2,700 to 4,200 after Ep203's first maze); a replay holds its whole route decoded.
- **The Mac** (later work): S1's escape takes about 17 ms of GPU at 3024 × 1890 on the M2 Pro; HBAO's lower presets need
  the exe's 1× and 2 × 2 paths.
- **The switch's first frame** in Ep205's montage still waits for the sim's tick and the whole listing of 37 agents
  (45 to 74 ms). Its later frames in the hold are the sim's: 37 ms of the added scene's mesh heads (`load.adds`) at
  2140.575 s and 73 ms of Lua at 2140.69 s. S1's ep102 switch at 1254.9 s waited 1 and 3.3 s for the sim's ticks, mostly
  off the CPU on reads, with the Windows VM's disk load beside it. Not checked: the switch's chunks in one pair of runs
  only, a switch in the middle of a Fred Town run, S1's switches on a quiet machine, Windows.
- **The property store's growth:** a value table that doubles at a scene's open adds up to 25 ms to the switch's
  frame at Fred Town's size, once per doubling. A set's Dart finalizer and the store's map of sets by name rehash
  their entries when the sets pass a power of two: 2.5 to 6 ms at 65,536 sets, headless. Not checked: a run of Ep205
  from its start, and Fred Town's switches on the tablet.
- **The save at a switch:** Ep205's autosaves near 2140 s take 20 to 22 ms on the workstation, headless: a walk over
  about 29,000 property sets, 7,000 to 8,000 of them runtime sets, and the copies of the 290 to 350 runtime sets that
  changed. The first save after a snapshot's restore takes 25 to 45 ms in real time, 6 to 10 ms of it for the
  index of the bundle's 27,000 entries. The restore compares the saved entries with their runtime sets in about
  25 ms. It leaves out a saved bundle whose first 32 saved sets have no equal entry, which is 73 of Ep205's 74. Not
  checked: a Continue from the user store in the player, Windows.
- **ECS area 2** (property deltas, live agents and attachments in the store, branches `fix-ecs5b` and prismarine
  `ecs5`) is parked: its applies were slower than the snapshot's.

# Performance

## What it is

The target is at least 60 fps in every scene on the reference M2 Pro, frame time ≤ 16.7 ms at p99 and max, with memory
bounded through an episode and the same on the workstation's RTX at 4K ([goals](../memory/goals.md)). Every
optimisation keeps frames, events and audio byte-identical. Work goes to the heavy scenes (crowds and mesh-heavy shots)
and to structural causes. This page holds the latest measurement of each kind with its date and machine;
[state](../memory/state.md) "Where performance stands" gives today's headline.

## Code

- The sim isolate and replica: `apps/mcsm_player/lib/src/sim/`, `packages/mcsm_game/lib/src/sim/`.
- Loads and preloads: `prismarine_jobs` (the worker pool and `MemoryRoom`, in prismarine),
  `packages/mcsm_game/lib/src/scenes/preloader.dart` (the dialog lookahead),
  `apps/mcsm_player/lib/src/app/session/scene_hosts.dart` (paced GPU builds), `apps/mcsm_player/lib/src/sim/audio_preload.dart`.
- GC pacing, frame pacing and the macOS frame limiter: `prismarine_loop` (prismarine, its `docs/areas/loop.md`), the
  player's idle points in `apps/mcsm_player/lib/src/app/realtime/realtime_gc.dart`.
- Profiling: `FrameProfiler` and the panel's frame graph (`prismarine_debug`, its `docs/areas/debug.md`), the player's
  `debug/profiling.dart` and `debug/debug_state.dart` (the summary windows, the frame groups). The heap and allocation
  profiler and the VM-service profiler are prismarine's `prismarine_profiler` (its `docs/areas/profiler.md`), run from
  the pinned checkout with `dart tools/profiler/profiler.dart <tool>`. `tools/profiler/` keeps the scene bench and the
  GPU pass trace of the player.
- Retained per-frame collections: `prismarine_kept` (prismarine) (`KeptMap`, `KeptSet`, `KeptList`).
- Headless benches in `packages/mcsm_game/tool/`: `bench.dart`, `route_bench.dart`, `sim_gc_bench.dart`,
  `preload_check.dart`, `snap_bench.dart`, `plan_check.dart`, `route_plan.dart`, `warm_check.dart`. The per-scene player
  benchmark is `dart run tools/profiler/bin/scene_bench.dart`, which builds the release player with the prismarine
  command unless `--player` gives one; `dart run tools/profiler/bin/profile_player.dart <out> [player args]` profiles a
  run of the profile player over `PROFILE_WINDOWS`.
- Replay analysis in `apps/mcsm_player/tool/`: `gc_frames.py`, `switches.py`, `holdsplit.py`.
- Engine-side cuts are in prismarine's `third_party/flutter_engine` and `third_party/flutter_gpu` ([engine](engine.md)).

## How it works

### The process model

- The game runs on its own isolate, the sim. The UI isolate keeps a replica and runs the binding, look, particles, world
  text and paint.
- S2's frame plan is built on a third isolate, the build isolate, with a replica of its own. The UI feeds it each
  snapshot and draw answer just before the UI's replica applies them. The plan comes back through an identity-keeping
  codec and the UI isolate only records it ([spec](../superpowers/specs/2026-11-09-s2-plan-off-ui-design.md)).
- All isolates share one heap and one isolate group. A young collection stops every isolate, which makes allocation on
  any of them lengthen the slow frames of the others.
- Threads have one of two roles (`prismarine_jobs/lib/src/thread_roles.dart`, the mixer's `decode/os.rs`). The frame's
  work (the sim's tick, the plan's build, the stream feeder) runs with the UI's threads. Background work (the job pool
  and scene-parse workers, texture mip chains, the decode cache, the snapshot shadow) runs below them.
  - macOS: user-interactive and utility QoS.
  - Windows: above normal (the feeder highest) out of EcoQoS and below normal in EcoQoS. Background mode is not used:
    its very low I/O priority stalls the loads that a frame needs. The engine already sets a 1 ms timer resolution
    (`fml/platform/win/message_loop_win.cc`).
  - Linux: the frame's work asks for a 1 ms EEVDF slice (`sched_setattr`, kernel 6.12 on; the default is 0.75 ms ×
    (1 + log2 CPUs), 2.8 ms on the workstation), the best-effort I/O class's highest level and a nice 5 above the
    process's where RLIMIT_NICE allows it. Background work takes a nice 10 below it and the best-effort class's lowest
    level. A Dart pool thread that could not come back from a raised nice (no RLIMIT_NICE, the usual case) takes
    `SCHED_BATCH` instead, which it can leave. All of these work without privileges (checked on the workstation's
    kernel 7.0 with RLIMIT_NICE 0). Before 6.12 no kernel keeps the slice: the role tries it once per isolate and
    falls back to the nice and I/O calls.
  - A niced process (the land gate, unattended runs) keeps its threads where they are: a lowered thread there starved
    behind other niced jobs.
- Per-frame structures have one writer. The sim gives the UI a snapshot each frame (deltas) and writes the sim's frame
  store, columns in native memory that the other isolates read in place (`prismarine_ecs`; the [ECS frame
  store](../superpowers/specs/2026-12-15-ecs-frame-store-design.md)): each live agent name's placement, anchor, world
  pose, visibility, look keys and order, the session's camera and the skeletons' joint names. With the store the
  snapshot carries no anchor or pose records, no chore states and no camera
  ([step 4](../superpowers/specs/2026-12-15-ecs-frame-store-step4-plan.md)). The sim begins the slot of a frame when it
  publishes the slot before. Every write of an agent's transform writes its anchor there at once, and the world's
  poses note their entities. The extraction writes the noted poses, the worlds of the agents whose anchor, parent or
  parent's pose changed, the moved flags and the look keys, then publishes
  ([step 5](../superpowers/specs/2026-12-16-ecs-frame-store-step5-plan.md)). Every view keeps the slots that arrive
  and binds the slot of each snapshot that it applies, an inline sim's view through a reader on the sim's isolate.
  The build isolate's replica and a view that builds plans read the anchors, the world poses, the worlds of attached
  agents, the frame source's five look keys and the camera from the store, find its entities by agent key and mark the
  agents that its change logs hold by entity. The UI's view with the plans built on the build isolate reads the camera
  and the drawn camera's world there and keeps no poses, chore states or attachments. Both replicas still apply the
  live agents, the attachments and the property delta. `MCSM_ECS=off` turns the store off and the records on. With
  `MCSM_ECS_CHECK=1` the build isolate compares each snapshot's slot with its replica, without the anchors and the poses
  that the replica reads from the slot and fails at the first difference. The snapshot's apply on the build isolate
  is `render.snapApply` in a profile.
- The player's sim runs at about half the IPC of headless. The cause is the other threads' cache and memory traffic and
  the group's scavenges, not waiting or the clock.

### The frame pipeline

In paced real time the step of each display frame applies the sim's frame, asks the sim for its next frame and asks
the build isolate for the plan of the frame. The plan and the sim's next frame arrive at about the same time, about a
build after the ask. The UI isolate records a plan as soon as it arrives. A plan that arrived before the sim's frame
was recorded first, and the step that applies the sim's frame and asks for the next plan waited behind that record of
about 3 ms. The build and the record then ran one after the other, and the sim's wait (`sim.wait`) was mostly that
record.

While a step awaits the sim's frame, a plan that arrives is held (`RecordHold`). The step asks for the next plan and
then records the held plan while the next plan builds. A step that asks for no plan ends the hold in `Session.apply`,
and a scene switch ends it before its hosts load. Captures await each plan in turn and hold nothing.

Beacon Town's free walk on the RTX at 3840 × 2160 (route ep201-owner, 435–490 s, `--pace=display`), main 7033a31a8
against the hold, two rounds back to back at loads of 3 to 11 (`worst/runs/pipe-r*`, `worst/scripts/pipe_table.py`).
A plan in series is one asked for within 1.5 ms after the submit of the plan before it. Times are p50 / p90 / p99 in
ms.

| Measure | main, round 1 | hold, round 1 | main, round 2 | hold, round 2 |
|---|---|---|---|---|
| Pictures a second | 101.5 | 116.1 | 86.3 | 107.9 |
| Plans in series | 79 % | 36 % | 79 % | 19 % |
| Plan period (ask to ask) | 8.76 / 11.51 / 14.91 | 8.33 / 8.57 / 12.34 | 10.57 / 15.13 / 21.77 | 8.61 / 10.48 / 15.09 |
| Frame gap (`gap`) | 8.34 / 14.19 / 17.42 | 8.33 / 8.57 / 12.62 | 9.29 / 16.67 / 25.01 | 8.38 / 11.44 / 16.84 |
| Record (`render.record`) | 3.01 / 3.97 / 8.01 | 2.35 / 2.90 / 8.00 | 3.52 / 5.25 / 9.05 | 3.53 / 5.78 / 9.20 |
| The sim's wait (`sim.wait`) | 5.71 / 10.46 / 13.02 | 0.07 / 0.08 / 2.91 | 8.29 / 13.13 / 18.67 | 3.41 / 5.15 / 7.73 |

In the second round `render.awaitRoom`, then the time from a plan's arrival to its record, was 1.90 / 3.46 / 4.99 ms. It
was the hold, not the GPU. With the hold apart (`render.awaitHold`) and engine patch 0055's completion times, the free
walk waited for room on the GPU before 2 of 3,993 records and Fred Town before 3 of 1,157, at loads of about 2.5 ("The
RTX at 120 Hz" below). The GPU's own time from the completion callbacks, 4.08 / 8.32 / 14.96 ms, held the UI's records
that ran before the callbacks and summed the two records of a row. A frame's own GPU time is 4.2 / 4.4 / 4.5 ms there.

A real-time frame paints the picture that prismarine's `FrameRunner.takePicture` gives. A plan finishes on the GPU about
a display frame after the step that asked for it: 8 to 12 ms in Beacon Town and 7.7 to 9.8 ms in Ep102's courtyard at
120 Hz. A frame that painted the newest picture skipped one whenever a plan finished just after a display frame started
and the next plan finished before the next display frame started: 6 % of Beacon Town's plans and 16 % of the courtyard's
were never painted, nearly all of them plans that finished 8 to 9 ms after their display frame. `takePicture` gives the
older of two pictures that finished since the last display frame and keeps the newer one for the next. Each picture then
shows once, two display frames after its step where it was one or two. The player's Frame Delivery in Settings, Graphics
(`frame_delivery.dart`) sets the runner's `pictures`: Smooth, the default, shows each picture in turn and Low Latency
the newest one, as before.

### Allocation rules

Per-frame code allocates nothing it can avoid ([decisions](../memory/decisions.md) "Retained frame state"). The `alloc`
lint lists the places where it does ([testing](testing.md) "Code checks"). These rules come from the AOT compiler's
output.

- No closure that captures a local. Its context is allocated on every call, whether the closure's path runs or not
  (`putIfAbsent` with such a closure, memo helpers that take one). Use `??=`, `agentMemoGet` and `agentMemoPut`, or
  methods.
- No tear-off of a numeric helper. One tear-off of `f32` made every call box, 32 → 512 bytes a `rotate` in a product
  test.
- A small numeric helper that hot code calls is marked `@pragma('vm:prefer-inline')`. Outside an inline the release
  player called `f32` with its argument boxed, one double per call.
- Doubles and large ints do not pass through named optional parameters in hot calls, which are not unboxed.
  `_Layer.addPartsAt` and `JointFrame.addMixedAt` are the positional forms.
- No hot method has the name of a selector that dynamic receivers call, such as `add` (`JointFrame.addEntry` is the hot
  form).
- Typed data is read through one class. A `Float32List` that may be a view, or a `Float64List` read through a
  `List<double>` parameter whose callers also pass growable lists, reads each element through a call that boxes (frustum
  planes read so in culling cost 0.7 MB a frame). `float_bits.dart` copies into scratch lists of one class. A typed
  list read through a `List<double>` getter and doubles passed through a function-typed callback box each value too; the
  site profile found this in the anchors' walk (0.14 MB a frame). Profile after each change to a per-agent walk.
- Flutter GPU's leaf natives take kept native pointers (flutter_gpu G11): an object passed to a native made a `Pointer`
  per call.
- crc64 property keys are looked up unboxed (`_KeyMap`, an insertion-ordered map on an `Int64List` index); most of them
  do not fit a small integer. A list of packed keys over 31 bits is an `Int64List`.
- No reuse that walks a collection to recycle its parts. No walk over a map's keys on a per-frame path: a walk makes two
  iterator objects. Use `forEach` through a tear-off made once in a `late final` field, with the walk's state in fields.
- No VM collection is cleared and refilled per frame: `clear()` drops a growable list's store and resets a map's or
  set's tables and the collection grows again from empty. Per-frame scratch is a field of its owner from
  `prismarine_kept` (`KeptMap`, `KeptSet`, `KeptList`: insertion-ordered, `clear()` keeps the storage) or a typed list
  refilled by index. A list gathered each frame and kept while it holds the same objects is `keptCopyOf`'s.
- No `BytesBuilder(copy: false)` for bytes written one at a time: its `addByte` makes a list of one byte per byte. A
  writer that runs each frame writes into a buffer that it keeps.
- `double.compareTo` boxes both doubles in a sort's comparison. A top-level or static `double` boxes each value written
  to it; doubles kept between calls go in a typed list.
- `clamp` on a double is a call that boxes its receiver and returns a boxed `num`. Six of them a particle in S2's
  vertex fill made 56 KB a frame in Fred Town. Compare in place, with -0.0 giving 0.0 and NaN the upper limit as
  `clamp` gives them.
- `toLowerCase` makes a new string on each call. A name lowercased each frame goes through `lowerName`'s memo.
- A file that a frame's loads read once and hand on, a texture or a mesh for the GPU or a chore's JSON for its parse,
  is read from its archive into native memory and freed after that use (`GameFile.readOwned`). `GameFile.bytes`
  copies the whole file into the Dart heap. A native list does not leave its isolate through `Isolate.exit`: a list
  returned so read zeros in a JIT test once the worker had ended. A gzip file, such as a cooked scene's pool, is
  inflated by the archive library into native memory on one of its threads (`gunzipOwnedAsync`) and freed after its
  upload.
- A UI delta carries the items and keys that changed (prismarine's `docs/areas/ui.md`). The replica changes in place.
  A screen's widget holds while the versions of the screen and of the items that its build read hold. A mirror screen
  whose meshes alone changed, such as a card that a chore fades, and S1's reticle that follows the cursor while its
  noun and verbs hold keep their widget and repaint their painters with the values that the screen holds now
  (`UiTick`).
- `int.toDouble()` on an int that the compile does not know as a small integer is a call that allocates a double in
  release code (the S2 particles' sprite frame). `count + 0.0` converts in place.
- Matrix products for blocks go through the typed cores (`matrixMultiplyInto`, `matrixInverseInto`). A value made of
  immutable parts, such as an agent's world, is returned again while its inputs are the same objects.

### Kept frame state

Each isolate keeps the state it owns from frame to frame and changes it in place
([spec](../superpowers/specs/2026-11-14-retained-frame-state-design.md)). Every such change keeps the plans
byte-identical (`plan_check --out`, `route_plan --out` and `route_plan --digests` against the main tree's).

- S2's builder keeps what an agent's keys give (materials, lights, blend modes, its meshes' batches and draws) while
  its property set holds and every key it read reads the same and its BufferObject while its world and last world hold
  bit for bit. A kept draw whose agent's frame inputs hold (`_DrawInputs.matches`: world, last world, light bits, rig,
  cinematic shadow, engine textures, HBAO, view size) and whose pass asks as before is that frame's draw. The builder
  culls the opaque draws once for the G-buffer and the main pass and sorts them by one packed integer per draw through
  the same MSVC sort over indices.
- The mesh passes bind the frame's own blocks by role (`FrameRole`: BufferCamera, BufferScene, a light group's blocks,
  a rig's BufferLightCin, a shadow view's camera, a moved agent's BufferObject), whose bytes each plan gives in
  `frameBlocks`. The G-buffer, main, cascade, local-shadow and rig-shadow passes then return the same draw object per
  batch and pass slot (`mesh_draw_kept.dart`). A posed mesh binds its palette and BufferObject by role, which keeps its
  skinning dispatch the same object. A rig keeps its shadow slot (`cinShadow<k>`) while no other rig takes it, at most
  16 slots (`cin_shadow_passes.dart`).
- The builder publishes from frame slots: a frame role's bytes go through a ring of three blocks (`FrameSlots.roleCopy`,
  `BlockRing`), shadows, texts and the cascade view are kept per slot, a dispatch is made only when its slot's kept one
  differs (`FrameContext.dispatchFrom`), a pass with rows is reshaped in place (`tagRenderRows`) and full-screen draws
  are kept per frame memory, pass and position (`ScreenDrawKeep`).
- S2 skins every skinned mesh of a frame in one dispatch when the slice carries `mcsm/skin_batch.comp`
  (`mesh_skin_batch.dart`): CS_ApplySkinning's arithmetic per vertex, each mesh at its own place in one output buffer,
  byte-identical to a dispatch per mesh. The exe's plan diff (`plan_check`) shows the batch where the exe has a dispatch
  per mesh.
- The pulled G-buffer's opaque batches and the unskinned key-light casters go as rows (`RenderPassPlan.rows`):
  unculled, kept per agent and sent only when a row's draw changes (the free walk: ~1,440 rows, ~3 sent a frame). The
  runner culls them on the GPU, the cascades' rows by the exe's caster test and reach. A cascade row draws only in its
  pulled form (the runner drops one without it, with a warning) and binds no `sBufferStartInstance`: the exe's
  per-caster start instances are the one input of the slice's program that the rows replace.
- The plan codec sends an object that the runner keys its GPU objects on once and refers to it by id after: strings,
  draws and dispatches sent in two frames in a row, a render pass equal to the last frame's pass of its name and place
  among the passes of that name, a role's bytes equal to the last sent. A kept pass with a few draws changed crosses
  as an edit (`tagRenderEdit`). A byte block unused for 4 messages is dropped on both sides. A view of part of a
  buffer crosses as a copy of its own bytes: a port's send copies a view's whole backing store.
- The build isolate writes the chunks of a scene listed ahead of its first frame and a switch's warm-up as messages of
  draws alone between two frames (`PlanWriter.writeDraws`). A chunk written as a frame made every pass of the next
  plan cross whole as a new object. Passes found by their place in the plan crossed whole after a local light's shadow
  pass that came into view. On the M2 Pro the codec sent 71 passes whole a frame for about 1.5 s after Ep204's switch
  to Fred Town (1,603 to 1,605 s) and 97 in Xara Town while the cliffs were listed (803 to 808 s). With the messages
  between frames and the passes found by name 0.2 and 0.4 passes a frame cross whole over those windows, those of a
  scene's first frames and of a light's shadow pass moved to another atlas layer (`count.render.plan.newPasses` of the
  profile). In those stretches the encode's 90th percentile went from 1.9 and 1.8 ms to 0.4 ms at Fred Town and from
  1.2 to 0.5 and 0.6 ms in Xara Town. The record's went from 4.9 and 4.7 ms to 3.4 and 3.3 ms at Fred Town and stayed
  within the rounds' noise in Xara Town (`data/evidence/resend/`). On the RTX 4060 Ti next to a corpus run at loads of
  13 to 52 the codec sent 25, 11 and 0.3 passes whole a frame at Fred Town (1,602 to 1,620 s) in three runs against
  0.1 to 0.2. In Xara Town it sent 5 to 18 against 0.2 to 0.4. In the listing at Fred Town (1,603 to 1,609 s) of the
  pair at like loads the record went from 9.1/11.7 to 6.8/10.3 ms and the encode's 90th percentile from 3.3 to 1.0 ms. In
  Xara Town (803 to 810 s) the record's 90th percentile went from 18.3, 19.8 and 28.8 to 15.6, 17.6 and 14.8 ms in
  three rounds. S1's fair sends no pass whole either way. S1's chasm sent 0.8 a frame before, with its record within
  the rounds' noise.
- A skinning batch's sources that grew into a new view are marked grown from last frame's view
  (`FrameSlots.markGrown`). The codec then sends the shorter view's id and the added bytes, the reader appends them
  into a buffer with room for half as much again, and the runner writes only the added bytes into the device buffer
  of the shorter view while it has room. At Ep104's chasm (route ep104-A, 262–282 s, headless with the native blocks)
  S1's skin once sources grow about every 20 frames: the encode's p99 went from 5.9 to 1.7 ms and its max from 29 to
  3.2 ms on the M2 Pro, and from 27 to 1.5 ms and 59 to 4.5 ms on the 5800X. The player also left out the port's
  copy of the whole 47 MB and a new device buffer of that size at each growth.
- The frame roles' bytes cross in native blocks (`NativePlanBlocks`, `PlanBlockStore`) that the UI reads in place. A
  block is freed once both tables dropped it and the render host has run every plan that could hold it
  (`RenderHost._ran`). The store finds a block to free by its address in a table of open addressing. Only plans hold
  a role's block: a draw that holds the same bytes object directly gets a block of its own, since kept passes, rows
  and dispatches hold their blocks past any plan. A draw's own blocks cross in the message: native blocks freed by
  finalizers lengthened the idle-point collections.
- The runner keeps the engine's record of each draw of a plan from the codec (kept draws, prismarine's
  `docs/specs/2026-12-10-retained-rendering-design.md`). A draw that is the same object as in the last frame's pass,
  whose record bound nothing that changes from frame to frame, is sent again from its record, a run of them in one call
  into the engine; a pulled bucket while its first draw, place and clusters hold. A draw object is drawn without a
  record in its first frame and recorded in its second, at most 64 records a frame more than the last frame sent again.
  A pass that the codec sends anew under the same name and formats, such as a light's shadow pass moved to another
  atlas layer, keeps the records of the last frame's pass. A record is sent again only while the runner keeps the
  inline buffers that it binds, which it lets go of after 8 runs unbound. The atlas mips of a local light's layer at
  Ep205's tower office (`atlasMip L4 M1` to `L5 M4`) are retained for 70 to 170 runs at a time. The check mode found
  their records with a vertex buffer that the runner had let go, 4 to 12 a run of 18 s on main
  (`data/evidence/atlas/`). The records still held the buffer with the same bytes. A plan buffer gets a place in the
  frame table once a recorded draw binds it and keeps it while the table's 512 places last. With a place for each plan
  buffer at its first use, the 250 places of Ep201's Beacon Town free walk (route `ep201-btW`, 92 to 125 s) were taken
  in the first 7 runs. The skinning output had none. The records of the skinned draws then bound the output of the
  frame that recorded them: the check mode found about half of the compared records different. The captures with kept
  draws showed the parrot's wings at 100 s and a character's folded arms at 120 s in the pose of an earlier frame
  against those with kept draws off (`data/evidence/atlas/sbs/`). With both rules the check mode finds no record that
  differs at Beacon Town, the office, Fred Town, the cliffs, the damaged town, Ep104's chasm, S1's fair, D1 and
  windows of Ep201 and Ep203 on the M2 Pro and the RTX 4060 Ti. The captures with kept draws at Beacon Town are those
  with kept draws off. Record ms median/90th percentile, main against the change, two rounds each on the M2 Pro:
  the office 3.1/6.1 and 3.1/6.7 against 3.1/6.3 and 2.9/6.2, Beacon Town 3.1/12.1 and 3.3/9.9 against 2.9/13.4 and
  2.9/13.3. Beacon Town's 90th percentile comes from its stretch of 107 to 116 s, at 14 to 16 ms in three of the
  rounds and 10 to 11 ms in main's second. On Vulkan a kept
  draw draws from records of its own with a descriptor set each (engine patch 0044); roles bind places in three buffers
  in turn. Record ms off against on, median/90th percentile, two rounds: the M2 Pro at Fred Town 3.7/9.4 and 3.0/10.9
  to 2.9/5.8 and 3.8/5.6, at S1's fair 4.2/10.0 and 3.6/9.2 to 2.9/8.4 and 2.7/8.2, at Ep104's chasm 2.8/5.5 and
  2.9/5.7 to 2.3/5.0 and 2.3/4.7, at the cliffs 4.6/6.1 and 4.4/6.3 against 4.8/6.2 and 4.5/6.4; the RTX 4060 Ti at
  Fred Town 7.6/11.5 and 6.2/11.7 to 5.7/9.2 and 5.6/9.9, at the fair 8.4/15.0 and 8.9/14.5 to 7.7/14.3 and 8.0/13.6,
  at the chasm 5.9/11.5 and 5.6/10.7 to 4.8/8.8 and 5.0/9.1, at the cliffs 8.4/12.0 and 8.9/11.6 to 7.8/11.5 and
  8.0/11.7 (`data/evidence/ret2/`). `count.render.kept.sent`, `.recorded`, `.plain` and `count.render.newDraws` of the
  profile count each frame's kept draws and new draw objects. A session of Ep204 of 28 minutes on the RTX, from 100 s of
  the route, kept its RSS within 150 MB of the same session with kept draws off at each 100 s of game time (3.3 GB at
  the start, 4.9 to 5.3 GB at the end); 98 % of its replays drew from draw records.
- S2's runner binds by object, sends a pass only the state and bindings that changed, keeps what it makes for a draw on
  the draw (`DrawPlan.runnerState`, `StageResources.runnerState`) and makes binds and dispatches as leaf calls
  (flutter_gpu G10). Constant blocks go through a CPU copy of the uniform ring written once before submit. A plan's
  blocks do not change once read (`FrameRunner.keepBlocks`) and a block bound in two runs in a row is written once into
  host-visible arenas (`BlockStore`, appended to and not written over while a frame may read it, started over at a run's
  start past 48 MB). A compute pass's dispatches run together (Metal's concurrent encoder), with a barrier only before a
  dispatch that reads or writes what an earlier one since the last barrier wrote, or writes what one read.
- In real time the UI records the newest plan that arrived and no more in a frame than a 60 Hz frame's recording budget
  (`RenderHost.paceToFrames`; `MCSM_RENDER_PACE=off` records every plan). Every frame is still built and captures await
  each plan.
- The sim's side: the chore engine's layers come from a pool, packed poses read joints into scratch vectors
  (`PoseReader`), poses and anchors go into the sim's frame store, controllers read their scene's time scale from the
  scene object (`SceneClock`) and the run trace's line is written from kept bytes (`JsonLineWriter`). With
  `MCSM_ECS=off` poses cross as records (`PoseRecords`) and anchors as flat records (`AnchorRecords`). The anchor visit
  then lower-cases no name and looks up no map while the agent's key of its anchor (`AnchorKey`) holds.
- S1's builder keeps its frame state the same way: JointInfo blocks in rings of three bound through a frame role
  (`tt_skinned_body.glsl`), kept draws compared at their places, the shadow passes filled from kept state, full-screen
  draws through `ScreenDrawKeep` and the lighting solve reusing last frame's lighting for objects whose lights hold.
- S1's pulled passes keep the plan's order, and the runner draws each run of consecutive draws with the same blocks as
  one instanced draw (a bucket), with their texture arrays from the bucket's table of 8 places. With the tables the Town
  Fair's buckets went from about 880 to 121 a run and the chasm's from 359 to 209 (prismarine's GPU-driven drawing
  design, `$MCSM_DATA/evidence/gpud/`). The occlusion and caster programs read the six members of MaterialParams that
  they need from the material table (`bodies/depth_params.glsl`): the draws bind the set's MaterialParams, which the
  material rows hold already, and no block of their own. That took the Town Fair to about 102 buckets a run and the
  chasm to about 146. The casters of a shadow map share one FrameInfo role per source block (`_casterInfo`).
- S1's builder keeps an agent's draws while its look, textures and sets hold: a still agent's while it stays in place
  (with no translucent draw, whatever its view depth), a skinned agent's whatever its pose, with its bounds, lighting,
  joints and caster box this frame's. It marks the role bytes that hold last frame's (`FrameSlots.markSteady`): the
  depth roles' values, joint blocks not written this frame, a still agent's object block and a kept set's
  MaterialParams that its lighting and the shadow pass's compare-and-set writes left alone (`_SteadyParams`). A kept
  receiving set whose constants and lighting hold puts back only its four shadow members before the shadow pass. The
  frame's end then compares only their eight words (`_putShadowBase`). The plan writer sends the steady bytes by id
  without hashing them. It finds the ids of a role's block and bytes through one slot of the role (prismarine's
  `_RoleSlot`). The sets of an agent without a placement of their own bind one
  S1Object role of the agent in the view, written once a frame (`_AgentObject`), and its outline hulls bind it too.
  An agent palette's JointInfo blocks hold the palette's joints only, and skin once packs those into its joint table
  from the frame's joint map (`_jointRoles`). A draw that binds the block itself gets a kept copy at the skinned
  body's 192 joints, made again only when the joints change (`_paddedJoints`). The joint products are unrolled in
  Matrix4's order and rounding (`_TtJointMath`). The meshes of one skin each bring a palette list of their own: the
  frame source keeps an agent's rows by the palette's joints (`_samePalette`). The palettes of an agent with the same
  joints and inverse binds share one JointInfo state and role, written once a frame, and palettes with the same
  joints alone compute their products once a frame and copy them (`_JointGroup`). Each draw object keeps one record
  of its skin once blocks, its unskinned form and its row ids in its builder slot (`_DrawOnce`,
  `DrawPlan.builderState`). Skin once's sources are marked rewritten in the frame that they grow into a new view and
  steady after, which the plan writer honours for any block of a plan. Skin once keeps last frame's joint, mesh and
  group tables, marked steady, while its places come in the same order with the same joint bytes objects, and its
  mesh and group tables alone while the places and their joint texels hold. The places of one JointInfo block share
  one range of the joint table, as long as the longest span of its places, the ranges in the order of their first
  places. Only the joint table is then written again into the next buffer of its ring, with only the ranges whose
  joint state wrote new bytes since that buffer was written (`_HeldJoints`). The escape has about 500 places and 50
  ranges, 160 KB of joints a frame against 1.8 MB with a range per place. The runner binds a role
  block by its identity only in a plan from the codec (`FramePlan.fixedBlocks`) and takes the bytes of a builder's
  role blocks again each run, since skin once's ring writes new tables into the same views. The frame source's kept
  joint rows carry a fill number (`rowsFill`): a JointInfo block and a caster box made from the same fill need no
  comparison of the rows. A block keeps no copy of rows that have one. Such a box is last frame's, kept in the caster
  skin's own vectors. An agent's rows keep their frame while the world's poser reads a packed pose with last frame's
  floats bit for bit (`_AgentSkin.samePose`): a still agent's joints are not posed again. A posed agent's joints are
  made in a table of the agent's joints by index, each from its parent's matrix in Matrix4's order and rounding
  (`JointPoser.globalInto`), and a palette's rows are written from it into the kept rows' spare list in place. An
  agent's caster skin finds its bones' binds, skinning matrices and palette entries by index, and an agent that no
  light casts makes no caster box. A caster draw's memo keeps its skin once record. The particles' vertices are
  marked rewritten.
- S1's glow mask and glow over keep each draw with the main pass's draw that it draws again (`_GlowKept`), while that
  draw is the same object and the values of the draw's block, its switches, the view's size and the emissive map
  hold. A glow over draw binds the camera's axis by a frame role. A pass holds a draw object once: the second glow
  set of one main draw in a pass, such as the lava of Ep101's fair stage, keeps a draw of its own. A text agent keeps
  its draws while its layout, the quads shown, the frame's camera block, exposure, text alpha and view size hold
  (`_TextMemo.draws`). Each draw's vertices go by a role of its own (`_TextPart`): made again when the text's model
  moved, as a sign post of the escape does in 32 of 417 frames of a headless replay, and last frame's bytes, marked
  steady, while it holds. The particles keep their sprite blocks for the exposure and each atlas's sampler.
- The particles of both seasons keep their draw from frame to frame
  ([spec](../superpowers/specs/2026-12-14-kept-inline-draws-design.md)). The draw's inline geometry has its vertices
  by frame role (prismarine's `InlineGeometry` by role), in S2 its indices too. The draw takes the count of the
  frame's bytes. S1 keeps a draw per view and emitter while its sprite block, its texture and the view's size hold. S2
  keeps a draw per bucket while its program keys, its blocks, its textures and the view's size hold, with its
  BufferObject by role and the camera, the scene and the light groups by the view's roles. The roles come from a pool
  (`RolePool`) and go back when an emitter or bucket stops drawing. The vertices go into three buffers in turn
  (`RoleBytes`, `FillBuffer`). A plan keeps a frame's vertices while the next two fills write the others. The plan
  writer copies them into the native plan blocks without a hash. The runner keeps the draw's setup and packs the
  frame's vertices into the uniform ring in each run, without a record.
- An object's packed lighting is a list in the lighting keys' order, written into MaterialParams by index. An
  agent's draws take the render scale that its look read once.
- S1's particle emitters keep their live particles in a typed list per field (`_ParticleStore`): the update, the
  simulation and the fill walk them in memory order with the same float32 steps as the vectors had. The fill keeps
  its kept particles in typed scratch and writes each emitter's quads in the meshes' 72-byte vertex layout, of which
  the frame's buckets take views and the plan copies them whole. It works out the four corners of a quad and copies
  two of them into its fifth and sixth vertices. The frame source checks an emitter's scene before its
  `Runtime: Visible` key.
- The plan writer renews the check of a steady block at each reference to a kept draw or dispatch that binds it. A
  new dispatch over S1's skin once sources, 47 MB at Ep104's chasm, then sends them by id without hashing them.
- The runner binds a pulled bucket's stages from inputs found once per draw and stage (`_PulledInputs`), as it binds
  a recorded draw's.
- Packed poses are read by slot: each joint poser keeps a table of the skeleton's joints' slots per pose layout
  (`JointPoser._slotsOf`), with no lookup of a joint's name per joint of a chain.
- A property set keeps the answers of its parents for the keys that it lacks, null ones included, while the store's
  structure clock and the count of snapshot reads hold (`_InheritedKeys`). A write or removal of a key forgets that
  key's answer in the set and in every set that inherits the key from it (`PropSet._forget`). A chore that keys an
  agent's transient set each frame then leaves the agent's other answers kept. A released set walks its parents as
  before. The sim and both replicas read most keys of an agent from its class sets. The snapshot graph check leaves
  the answers out as a cache.
- The Enlighten dusters' watch keeps each agent's reads while its property set's deep version, its hidden flag and a
  Moveable light's frame hold (`EnlightenDusters._watched`). A snapshot's read empties it.
- Each Enlighten map keeps its own ring of three copies. A frame whose texels are the last copy's bytes, compared a
  word at a time, gives that copy again, marked steady, and the plan writer sends it by id unread. A changed map goes
  into the next copy, marked rewritten. An Enlighten material makes its albedo and emissive values again only when a
  colour's channels or intensity changed, bit for bit. Over S2's three worst windows on the RTX (perf samples at
  loads of 2 to 12), the plan writer's role hashing fell from 6.9 to 3.0 % of the build isolate's samples and the
  materials from 2.8 to 1.2 % of the sim's. The maps' word compare costs 4 % of the build isolate, read through a
  typed view's calls; a change flag from the solver or a native compare would remove it.
- A local light's shadow face keeps each caster's face test by the caster's place in the light's casters while the
  caster, its placement count and its box are last frame's (`ShadowFaceMemo`). The face test takes the sphere's test
  before the corners' test. A moving caster's world box corners are made once a frame for all faces of a light
  (`CasterCorners`), and the env casters' posed spheres once a frame for every light's reach test.
- An S2 emitter keeps its keys while every key that they read reads the same value bit for bit
  (`EmitterKeys.readsSame`). Its bucket's draw program, registers and state then stay kept while a chore keys another
  value of its agent. The fill writes a particle's first vertex through a float view and copies it to the other three.
  A particle keeps the cosine and sine of the rotation it was last filled with. An emitter that an update left off,
  with nothing alive or spawned, at rest and without turbulence or target, skips its next update while its keys, its
  asked state and its agent's world bits are the same. Each agent of the source's list keeps its kinds, its emitter's
  slot and its VFX groups' entries by its place in the list while the list holds the same agents. Each entry keeps its
  keys under the group and its slot.
- An agent's BufferObject is marked steady while it holds and rewritten when its ring gives a new block. A kept
  draw's roles (BufferObject, BufferLightCin, the standard and library blocks) are found once a frame per agent or
  draw by the frame caches' generation.
- The plan writer hashes a role's bytes once a message: bytes that an earlier role of the message carried go by id. The
  post passes' cameras by target size are marked rewritten in the frame that wrote their ring (`BlockRing.turned`)
  and steady in the frames after, the light environment's blocks the same way by the frame that made them, and a
  moment shadow's blur block rewritten when it is filled again. S1's MaterialParams keep a copy of their bits before
  the frame's first write and are compared a word at a time at the frame's end, after the shadow pass wrote its
  values: an unchanged block is marked steady, a changed one rewritten.
- S2's gather keeps each agent's draws, their fields as it set them, while the agent object, its keys and their
  refreshes, its texture swaps and their version, its rig, its mesh list and its placement are those they were made
  from (`_Gathered`). The frame source keeps a live agent's parent while the world's runtime attachments
  (`AgentWorld.locationVersion`, which a replica's delta without attachment changes leaves as it was), the slice's
  agent epoch and its snapshot reads hold, and makes an unattached agent's world from the local transform that it
  already read. It places a live agent's world matrix apart from its position and rotation, each when first read in a
  frame: particles and mesh views read the world alone, and an attached agent's frame walks its parents again. An
  agent attached to the root of another agent of the frame takes that agent's world placed in the same frame times its
  own local transform, while fewer than 13 attached parents are under it and none faces the camera. The agents list
  is last frame's while the scene's live entries are the same list object.
  An agent keeps the values of a material that one key's change from a double dropped, by that double,
  and takes them back when the key returns to a kept value and every read of the material holds: the flames of
  Ep205's tower office key a flipbook frame of 32 values. God mode keeps each agent's answer of whether it is a combat
  player while the property store's structure clock, the write counts of both player keys, the live agents' version
  and the slice's snapshot reads hold, and reads the clocks again after each player's Lua call. The audio bridge's
  event and snapshot emitters keep their event name, play, looping and volume keys while the agent's property set,
  its version, its entry and the slice's agent epoch and snapshot reads hold. A snapshot read reads them again. An
  emitter keeps its module entry, and its liveness, its agent's creation serial and its scene while the live agents'
  version and the slice's snapshot reads hold. A channel keeps the names of the event parameters that a module's floats
  set.
- S2's frame source numbers its agents (`SceneAgent.id`, a let-go agent's number given again) and gives versions of an
  agent's world and of its skinning rows (`placeVersion`, `poseVersion`) beside its keys' version
  ([spec](../superpowers/specs/2026-12-14-change-driven-build-design.md)). An agent's key memo of the source is on the
  agent object. An unattached agent whose local transform holds bit for bit keeps its world, position and rotation, and
  an agent attached to another agent's root keeps its world while the parent's world is the same object and its own
  local transform holds. The builder's agent memos find an agent's entry by its number (`AgentMemo`). The gather adds
  an agent's draws as last gathered while its place and pose versions, its keys, rig, mesh list and texture swaps
  hold. It finds each rig once a frame by the rig agent's number. An agent whose place alone moved, such as a
  walking character or one whose root joint the pose moves, keeps its draw list and has its draws' spheres placed
  again, with its world's largest axis found once for the agent. A kept draw finds its pass slot's draws and an agent
  its rows by the slot's number (`KeepSlot`), which each pass makes once. A kept draw finds its agent's object, rig,
  standard and library roles once. The key light's scene box folds each agent's union of its casting meshes' world
  boxes, kept by its keys, mesh list and place version. The skinned casters are runs of
  one agent and mesh kept with the shadow draw list, each run's world box kept by its agent's place version and its
  light-space rectangle while the key light's rotation holds. A rig member's posed volume is kept by its pose version.
  The camera's view test answers an agent's box once for the run of its draws. The main pass keeps last frame's order
  of its opaque draws while the draws and their sort keys hold.
- S1's builder redoes only the work of agents whose inputs changed
  ([spec](../superpowers/specs/2026-12-14-s1-change-driven-build-design.md)). An agent's look and the scene's look are
  kept while every key that they read reads the same (`LookKeyReads`). A key that no write marked since the last check
  reads as it did. A marked one is read again and compared. Chores key properties of 15 to 22 agents a frame in
  Ep106's mansion and Ep105's new world, whose looks were read again and whose draws were made again in each frame.
  The agent memos of a view are found by the agent's number (`AgentMemo`). An agent's sets hold by its versions alone
  (`_AgentSets.heldBy`), a posed agent's bounds while its world holds bit for bit, an object's lighting without the
  solve while its light group's stamp, key and slot-0 light hold (`LookFrame.solveHolds`), its packed lighting while
  its lighting object holds and its last view test while the view's camera stamp, its bounds and its pose hold. The
  stage duplicate test finds the earlier agents at the same world x through a map. An agent's sets keep the light
  groups of their textures, which the casting lights' test of an agent out of the view reads. Draws made in view serve
  an agent out of the view by its opaque casting sets. An agent with outline hulls or camera-facing palette sets keeps its
  sets' draws. Its palette sets are placed again and its hulls' draws made again each frame. A kept set's block takes
  its constants'
  shadow members again when they differ. Its lighting is compared bit for bit.
  It reads its bones' rows in place in the frame source's skin table, as the view world's root joint and the batched
  skinning's palettes do (`SceneAgent.skinTable`). The camera's view test answers an agent's box once for the run of
  its draws. The main pass keeps last frame's order of its opaque draws while the draws and their sort keys hold.
- The runner loads a pulled pass's programs once per pass version and rows and keeps each pass's targets in the order
  of first use for its depth stores. A pulled pass keeps the rows of its draws at places from frame to frame
  (prismarine's render.md, the [scene instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md)).
  The object and material rows are shared by the pulled passes of a frame and written once a frame. A pass whose
  draws hold writes only the role rows whose bytes changed. A pass whose draws changed is walked. Only its new draws
  write rows. A cooked scene let go makes every pass give its draws their places anew.
  `FrameSlots.roleCopy` marks a role's block steady or rewritten for the plan writer.
- S2's local lights' shadow maps (`localShadow <light>`) draw pulled and unculled
  ([spec](../superpowers/specs/2026-12-11-s2-pulled-draws-design.md)). A pulled bucket's key holds only the blocks and
  textures that its pulled stages declare: the cascades' rows no longer split by `BufferMeshBatch`, 44 buckets at
  Ep204's cliffs (805 to 817 s) against 6. On the M2 Pro through the measure lock with the record probe of the spec
  (`$MCSM_DATA/evidence/s2pull2/`), the local shadows at Fred Town (1,605 to 1,617 s) take 216 buckets for about 2,000
  draws in 12.5 passes, 11.4 of them with their prepare kept. They record in 0.7 to 1.0 ms a frame against 1.4 to 1.8.
  At the cliffs 920 draws go into 73 buckets, 0.56 to 0.59 ms against 0.88 to 0.94. The first seconds after a scene's
  first frame, when the draws make their pulled forms, cost about as much as before (1.05 to 1.64 ms against 0.91 to
  1.47). The record, the frame gap and the GPU's own time at the median/90th percentile, main and the change back to
  back, two or three rounds at loads of 4 to 13 (the cliffs' second round at 24, left out):

  | Window | Record, main | Record, change | Gap, main | Gap, change | GPU, main | GPU, change |
  |---|---|---|---|---|---|---|
  | Fred Town | 4.5/6.7, 4.5/6.6 | 3.8/5.1, 4.0/5.7 | 10.5/16.1, 10.3/16.1 | 9.3/15.0, 12.3/18.8 | 11.2/17.0, 10.6/16.6 | 10.2/15.6, 11.0/16.0 |
  | Cliffs | 5.1/6.2, 5.0/6.0 | 4.7/5.6, 4.7/5.5 | 13.4/17.8, 13.0/17.7 | 13.1/19.0, 13.0/18.5 | 13.2/17.5, 12.5/15.9 | 12.7/18.4, 12.8/17.7 |
  | Tower office | 3.5/7.5, 3.4/7.0, 3.4/7.3 | 3.4/7.2, 3.4/7.2, 3.3/6.8 | 9.4/19.0, 9.3/21.4, 9.0/17.6 | 9.3/17.9, 8.9/17.6, 9.4/19.2 | 9.7/20.0, 9.3/19.6, 9.6/20.3 | 9.3/20.6, 9.4/20.8, 9.5/19.4 |
  | Damaged town | 3.6/9.0, 3.7/8.9 | 4.1/9.3, 3.7/8.9 | 8.4/12.1, 8.4/13.0 | 8.7/14.3, 8.4/13.3 | 8.2/19.1, 8.4/18.6 | 8.7/18.9, 8.4/18.5 |
  | S1's fair | 2.3/4.9, 2.2/5.1 | 2.3/5.0, 2.3/4.9 | 8.3/12.7, 8.3/12.2 | 8.3/12.6, 8.3/12.4 | 6.2/14.8, 6.2/13.3 | 6.0/14.1, 6.0/13.5 |

  On the trees rebased onto prismarine's pin of prismarine12, two more pairs at loads of 4 to 8: Fred Town's record
  4.2/8.8 and 3.9/5.7 against 3.4/4.7 and 3.5/4.7 ms, the GPU 9.4/17.5 and 9.4/13.2 against 9.1/12.3 and 9.1/12.5, the
  gap 8.9/14.5 and 8.5/13.3 against 8.4/12.5 and 8.4/12.6; the cliffs' record 5.0/6.0 and 4.6/5.4 against 4.5/5.4 and
  4.6/5.5, the GPU 13.0/18.6 and 12.0/17.8 against 12.5/18.0 and 12.2/17.8, the gap 13.4/19.0 and 12.2/17.8 against
  13.0/18.3 and 12.8/19.0.

  On the RTX 4060 Ti with the published prismarine12 and the rebased trees, the local shadows record in 1.43 to 1.76 ms
  a frame at Fred Town against 2.55 to 3.40 and in 1.43 at the cliffs against 2.13 (the probe's steady rounds). The
  workstation's headless shell gave the player no Vulkan swapchain in these runs: its frames went through the copy
  compositor at a view of 6144 × 3456 and a frame gap of 67 to 117 ms, which inflates every stage. In
  that state, record and GPU's own time at the median/90th percentile, main against the change, the first round at
  loads of 2 to 10: Fred Town 7.8/11.6 against 6.7/9.2 and 3.7/6.1 against 4.0/7.2, the cliffs 10.1/13.8 against
  10.9/15.7 (the sim's tick and the build 20 to 30 % slower in that run too) and 4.2/6.6 against 5.0/7.8, the office
  7.1/11.4 against 5.9/9.2 and 5.2/9.0 against 3.6/6.7, the damaged town 7.5/11.9 against 7.1/11.1 and 5.2/8.9 against
  6.0/11.4. The second round ran beside another agent's player on the same GPU: the record 10.7/17.3 against 8.7/13.6
  at Fred Town, 14.1/22.1 against 13.7/20.2 at the cliffs, 11.0/17.2 against 8.9/14.4 at the office and 6.8/10.8
  against 6.9/11.0 at the damaged town.

  The office's window draws 2.4 to 4 local shadow passes with 270 to 450 draws and the damaged town's 2 to 4 with 240
  to 530: 0.2 to 0.5 ms of their record goes to 0.2 to 0.3. The record's 95th percentile of the rounds pooled went from
  10.0 to 6.9 ms at Fred Town and from 6.7 to 6.1 at the cliffs. At the cliffs the GPU's own 90th percentile of the two
  quiet rounds pooled is 18.3 ms against 17.1 and higher in each of the three pairs, by 0.9 to 1.8 ms, while main's
  own rounds differ by 1.6 to 3.6 ms. The median is 12.8 ms either way. The two pairs on the rebased trees below have
  it level or lower. The frame gap's 90th percentile of the rounds
  pooled went from 16.2 to 16.8 ms at Fred Town, from 17.8 to 18.7 at the cliffs, from 12.7 to 13.7 at the damaged
  town and from 19.0 to 18.2 at the office. The replay bench of the cliffs' plan at 810 s and Fred Town's at 1,610 s
  at 3600 × 2074, which draws every local shadow pass in every frame, gives the GPU's own median/90th percentile of
  8.61/10.39, 8.32/8.71 and 8.39/8.71 ms against 8.35/8.67, 8.38/8.79 and 8.24/8.61 at the cliffs and 9.23/9.45,
  9.21/9.63 and 9.94/10.83 against 10.04/10.70, 8.78/9.53 and 9.52/10.63 at Fred Town, at loads of 14 to 31 beside
  another agent's player. Every target of the replays is byte for byte main's. S1's passes keep no whole prepare at
  the fair with or without the change. D1 and the captures of Fred Town, the cliffs, the office, the damaged town,
  Ep104's chasm and S1's fair are main's byte for byte on the M2 Pro and the RTX 4060 Ti. The Khronos validation layer
  finds no error at Fred Town (964 frames) and the cliffs (678) on the RTX. The check mode of kept draws finds no record
  that differs in the local shadows on either machine.

- The chore engine keeps its lookups where it uses them. A chore agent instance keeps its scene agent's live test,
  skeleton and transient keys while the slice's agent epoch holds (`ChoreAgentInst.lookups`), a clip resource keeps
  its clip's bound joints and a key search hint for each of its tracks (`ResourceBinding.bound`, `sampleHints`), and
  the poses pass reads its agents' skeletons from a table by its kept value keys (`_keySkeletons`). The agents of a
  crowd play one clip at different times, and one hint per track sent most of Fred Town's samples into a binary
  search.
- A clip layer's samplers share one float pool, each joint's rotation and then its translation in the order that the
  bound joints sample them, and a track with one key keeps its sampled value. A pooled layer clears only the lists
  that hold entries. The slerp from the identity at a weight of 1 takes its shares without `acos` and `sin`, the exact
  0 and 1 that both of its branches give.

### Loads off the frame

- Loads run off the frame: worker parses, paced GPU builds, pipeline prewarm at scene switches, precompiled Metal
  shaders, every UI scene loaded at startup and preloaded decoded audio. A dialog lookahead preloads every branch ahead
  and frees a choice's untaken outcomes. The native audio mixer renders in the device callback, which keeps isolate stalls from causing
  underruns.
- QuickTimeEvent.lua slows a scene for good when `GetFrameTime()` exceeds 34 ms at a prompt. The preloader prefetches
  the timer and UI chores it would miss and the binding gives the exe's frame dt.
- S2's first frame of a scene reads a mesh's GLB head once and its binary only when a draw needs a buffer. The rigs'
  material props (Ep201's 180 rig heads, ~0.5 s) are read on an isolate of their own at the start
  (`SliceAssets.warmRigs`).
- S2's slices carry every Metal shader compiled (patch 0004) in shards of 25 entries; a player reads a whole shard for
  any one of its shaders, which made shards of 200 slower in warm-cache loads. A shader's first use still compiles its
  pipeline state.
- An S2 slice's scene hosts keep only the agents' nodes (`SceneHost.drawn`).
- The parsed data that the game keeps has compact forms. Each value reads the same as the plain decode's. The clips
  of one skeleton share their skeleton tables within an isolate and keep their key pools in native memory; a clip that a
  worker parsed moves its pools there when it arrives (`Clip.settle`). A curve keeps its keys in flat typed lists and a
  float control's values and floats are one curve. A chore file is decoded one resource at a time. The agent entries of
  an isolate share their keys and short strings. A material prop keeps its compiled material as JSON text. A mesh's
  material prop is read when a mesh first asks for it. A sound bank keeps each event's record as the text of its file. A
  mesh's whole glb, read for its vertices, is native memory. An isolate's first look into an episode's dependencies
  reads the episode's asset list (Ep201's `assets.json`, 6.9 MB) for its outputs alone, walking the JSON in place. Each
  job of a worker pool runs on an isolate of its own and reads the list again.

S2's renderer makes a scene ready before its first frame, as the exe loads it ([s2/exe](../formats/s2/exe.md)
"Background loads", "The recap at the wall clock"). A scene added in the background is listed on the build isolate for
~2 ms between frame builds (`FramePlanMaker.warmNext`) and made ready on the UI for ~2 ms after each frame
(`FrameRunner.prepareSome`). A scene opened at once, such as the recap, is warmed whole in its switch's hold
(`load.warm`), as the exe reads a whole scene in its blocking open. The listed draws carry their programs, geometry and
textures and no constant blocks (`meshDrawPlan`'s `needs`). A listing reads the next 96 mesh heads ahead
(`SliceAssets.readAhead`) and the UI reads the files of the draws it makes ready next (`Assets.readAhead`, at most
192 MB waiting).

A scene the game is about to open is made ready before its open ([spec](../superpowers/specs/2026-11-19-scene-swap-design.md),
[streaming spec](../superpowers/specs/2026-12-01-streaming-design.md) steps 1 and 2). The scenes the game asks for
ahead (`ScenePreload`, `scenesLoadedFrom`) and the scenes that a scene's own scripts lead to (`readScriptNames`: Ep201's
pause menu leads to Menu_Main.lua, which opens `adv_keyArt201`) reach the player as `FrameSnapshot.upcoming`, which is
not game state. The cooked preload schedule ([pipeline](pipeline.md)) gives their need times
(`PreloadScheduler.sceneNeeds`, `FrameSnapshot.scheduled`). The player preloads their hosts and the renderer lists
their draws from the slice (`SliceFrameSource`) and makes them ready over the frames (`RenderHost.predict`,
`tool/warm_check.dart`).

- Nothing is read or predicted ahead before two seconds of game clock after a boot or restore
  (`GameSession.aheadOpensAt`).
- Two predicted scenes are held while `MemoryRoom` finds memory to spare, one when it is short (`Prediction`,
  `render_host_predict.dart`). They rank by source (a shown scene's scripts, the game's own preload, a scene some dialog
  loads) and then by need time. A new prediction takes a free slot or replaces the weakest held one.
- A held prediction lapses once its source scene closes or hides, after 1.5 s of game time; a passed need time does not
  end it. With memory to spare a lapsed prediction stays in its slot (`kept past its reason` in the log); short of
  memory it gives its loads back (`Assets.forget`, `FramePlanMaker.forgetAhead`).
- A scene that `ScenePreload` asks for before the game added it is predicted once its need time is within 60 s with
  memory to spare, 15 s when short and not when the OS reports memory critically short.
- A predicted scene listed in part at its open goes on listing at its switch (`RenderHost._predictedOnce`).
- Background warm-ups and the sim's background jobs (`JobPool.holdBackground`) wait 1.5 s after a switch. The UI's wait
  counts from the game's frame that asks for the switch (`RenderHost.switchAsked`). The scene that a scene's open
  predicts, such as Beacon Town at Ep205's tower office, is then listed after the switch's first picture and not in
  its hold.

A predicted scene's first frame finds its first-use work done (the scene-swap spec's "Stage 5"): its cooked data
(`FrameRunner.cookedAhead`), its pulled programs, its engine pipeline states (`FrameRunner.warmSome`: the draw's state
on a pass over a 4 × 4 target of each pass shape) and its compute programs, both cascade fits among them
(`FrameRunner.computesAhead`). A colour blend that is off sets fixed factors: the engine keys a pipeline state on the
factors even with blending off. On Vulkan the draw that makes a state binds a small stand-in to every input its stages
declare, as Vulkan checks the descriptors of every draw; a draw with an input that has no stand-in, such as a cube
texture, makes its state at its first frame.

In a switch's hold the build isolate reads the skinned vertices of the shown scene's hidden agents
(`FramePlanMaker.readHidden`) while `MemoryRoom` finds 512 MB available, no memory pressure and no paging. Plans are
unchanged by it (`route_plan --read-hidden --digests`).

The game's own add of an S2 scene (Game.lua's `Game_PreloadAndAddScene`) reads its mesh heads on the workers and its
materials between frames (`MaterialRuntimeProps.preloadScene`) and the sim waits for the worker reads before the tick
that adds the scene (`GameSession.loadsBeforeTick`, at most 3 s, `load.adds`). The waits change when a tick runs, not
what it does. The add's ask comes one frame before the add, which is too late for ~2,000 heads. Once a scene is opened,
added or preloaded, the scenes that its dialogs load are read ahead (`GameSessionReadAhead.readAheadFrom`), as the exe's
loading thread reads an added scene's resources while the shown scene plays.

`MemoryRoom` (prismarine_jobs) decides how deep the reads ahead go, at most once a second: on macOS from the memory
pressure level, the swap file's growth and the footprint; on Linux from `MemAvailable`, `pswpout` growth, the room under
the cgroup limit and the footprint; on Windows from `GlobalMemoryStatusEx`, the low-memory resource notification, the
commit room and the private bytes. Room means the process within 40 % of physical memory (`PRISMARINE_AHEAD_BUDGET_MB`)
and 2 GB available (`PRISMARINE_AHEAD_FREE_MB`); `PRISMARINE_AHEAD=deep|short` fixes the choice (each also reads its
`MCSM_` form) and the log gives the choice and its reason. With room a scene's package chores, clips, base layers and
dialog start are read at background priority; short of room its clips wait for its ScenePreload. Deep reads did not
shorten the opens measured and held more than they saved in a 1.5 GB scope.

### Frame pacing

`--pace=auto` is the default ([decisions](../memory/decisions.md),
[design](../superpowers/specs/2026-11-17-frame-pacing-design.md), `FramePace`); `display` and `2`–`4` fix it. The game
steps on every n-th display frame, the fastest pace the scene holds evenly, decided once a second from late steps, steps
without a picture and the stages' times. A rate holds while at most one step in 30 comes late and nine in ten get a
picture over the second and its last four seconds, or while it comes late no more often than the next slower rate did
(one step in 60 more at most); the pace tries the faster rate early only when every stage, the GPU too, leaves 15 % of
its interval free, and the slowest rate tries past single late steps (prismarine's `docs/areas/loop.md`). Ep102's
courtyard at 4K on the owner's RTX at 120 Hz (dump 10 of 2026-12-13) had one step in ten late at 120, which shook every
pan and Jesse's moves; the old rule held 120 up to one in four late and took the GPU's 8 ms as fitting 8.33 ms. In
0.4.10 the same courtyard fell from 40 to 30 after one burst and held 30 for 14 minutes (run 2026-12-13 21:10): any late
step in a second at 30 reset the wait for a try, while 30 came late more often than 40, one step in 13 at 30 against one
in 110 at 40. On the RTX the late steps follow long GPU frames at every rate (at 30: 4 % after 10–12 ms of GPU, 9 %
after 14–16, 17 % after 18–20) and are whole display frames that the UI's tick misses with its own work under 1 ms. The
trace's steps without a new picture are a cut's held steps, which owe none: the RTX profiles show as many pictures as
recorded plans. prismarine's `frame_pace_rates_test.dart` replays the courtyard's late steps per second by rate: from
the quarter rate 0.4.10's pace spends 11 % of 600 s at 40, 0.4.11's 90 %; one step in five late at 120 still goes down
within two seconds (`$MCSM_DATA/evidence/pace0411`). `$MCSM_DATA/evidence/pace2/scripts/pace_sim.py` replays the rule
before 0.4.10's: the courtyard settles at an even 60, Ep101 on the M2 Pro stays at 120 for 95 % of the time. The Frame
Rate Limit in Settings, Graphics (Auto, Display Rate, 60, 30; `frame_rate_limit.dart`) fixes the divisor as `--pace`
does, by rate: the whole share of the display's rate nearest to the limit, from the next step, also in play; `--pace`
wins over it. A step is whole display frames long, counted on a grid of frame starts that follows the earliest ticks,
which makes game steps even where the pictures are. Steps that owe no picture measure nothing: a held frame, a frame
whose plan draws no picture, as all do while the pause menu hides the scene, and a frame while the window is off screen.
Without that headroom the pace tries the faster rate after eight seconds that held at the earliest, with longer waits
after failed tries (prismarine's `docs/areas/loop.md`). A pause, a slow stretch or a window drag then does not keep a
scene at a slower rate once its frames are fast again. The interval of the display frames comes from the frames' time
stamps (prismarine's `VsyncInterval`): a frame that starts off the display's grid after a long frame does not change it.
`$MCSM_DATA/evidence/pacepause/` has runs of Ep201 with a 30 s pause on the Mac. A route's replay is not paced unless
`--pace=<n>` forces it. The profile's `pace` is the divisor. Two variants were tried and not kept. One held a plan that
would be recorded across the next step's frame start until that frame's tick had run. The other ran Flutter's frames
only on the display frames the game steps on, which showed fewer pictures in the lighter scenes. Neither moved the late
steps.

### GC pacing

`--gc=paced` is the default; `--gc=vm` is the VM's own policy ([design](../superpowers/specs/2026-11-16-gc-idle-design.md)).
The engine's idle notification does not reach the VM, which starts an old-space mark once old space grew 1 MB. GPU
memory is relieved when Flutter GPU's memory grows by 256 MB. Shadow atlases of recent layouts are reused.

On an engine with the idle call the player collects at its idle point (`--gc-idle=<min MB>:<max MB>|off`, default
16:48). After a plan is recorded and submitted (`RenderHost.onRecorded`), or at a frame's end with no plan on its way
and no step in progress, `GcPacing.idlePoint` gives the VM the time left until the next frame is due
(`prismarineGcIdle` → `Dart_PrismarineIdle`). A young collection runs when new space holds the minimum and the VM
expects it to fit, or holds the maximum, which stays below the new space's 64 MB: at 64 MB the VM collected inside a
frame before an idle point saw it full. A finished old-space mark is finalized there. While the sim isolate works on a
request or the build isolate on a plan, the idle point does not collect. The answer of either one is an idle point of
its own when the other one is done and no step runs (`realtime_gc.dart`: `GcPacing.othersBusy` over `IsolateSim.busy`
and `RenderHost.building`, `IsolateSim.onIdle` and `RenderHost.onBuilt`). A collection stops every isolate. About half
of each idle collection's pause showed in the sim's tick (RTX, unpaced: the courtyard's sim p99 9.6 → 6.4 ms, Beacon
Town's 8.2 → 5.9). Flutter GPU's command buffers and passes are detached from their native objects at submit
(flutter_gpu G15), which leaves collections no pass to destroy.

The VM's old space keeps the pages that its fragmentation holds: it does not compact on its own while the incremental
compactor is on. That compactor moves at most a quarter of new space per mark, from pages at most half full. Over
Ep205's route its capacity grew to 3.4 GB for 1.9 GB live. On an engine with the evacuation call (prismarine4,
[engine](engine.md)) the player compacts in rounds at idle points (`--gc-rounds=<MB>:<percent>|off`, default 16:95,
`GcPacing` with `prismarineEvacuate`). Once the old space's capacity grew `--gc-compact` past its size after the last
rounds, each idle point starts a round when none runs. A round's mark moves up to the given MB out of the pages at most
the given percent full at its finalize. Rounds follow one another while each gives back at least 16 MB and the old
space's pages hold at least 64 MB free, its capacity less its use (`GcPacing.roundEndBytes`). A switch's hold then
compacts nothing and the player starts no early mark.

With `--gc-rounds=off`, or on an engine without the evacuation call, a switch's hold compacts the old space once its
capacity grew 256 MB past what the last compaction left (`--gc-compact=<MB>|off`, `GcPacing.switchHold` →
`prismarineOldSpace(2)`: a young collection, a mark-compact, the VM's page cache emptied). It compacts once, before the
hold's first shown frame is asked for, after the scenes that the game adds while it holds are set up. The mark that the
compaction needs starts ahead (`GcPacing.premark`, `prismarineOldSpace(1)`) when a 3D scene is preloaded, added or about
to open and when the cut chore that ends the shown scene is within 1 s of game time of its end
(`Session.sceneEndLeadSeconds`, logged as `early mark`). The sim finds that cut (`SceneEndCut`, sent as
`FrameSnapshot.sceneEndsIn`, not game state): an Exchange whose chain goes on only through Script nodes, one of which
calls `Game_SwapScene`, `Game_EndScene` or `Game_EndEpisode`, or the last Exchange of a dialog run whose Start node has
`Game - Load Script On End` (Game.lua's OnStartNode starts a thread that waits for that run and then swaps or ends the
scene). The engine's `dart/0005` keeps such a held mark on every finalize path of the VM. The run trace's `mem` has the
old space's use and capacity (`old`, `oldCap`).

### Memory over an episode

What a scene had goes with it, on every isolate, as the exe lets a closed scene's resources go.

- The UI: the GPU loads (textures, meshes, cooked scenes, render targets, pipelines: one per shader pair and mesh) are
  held by the scenes that asked for them. The release after a close (5 s after it, or 20 s while warm-ups run) lets go
  of what no open, held or predicted scene asked for (`RunnerRelease.release`, `LooseMap`: a live draw keeps what it
  holds). A prediction given back lets go of what was made for it alone and of its cooked scene (`Assets.forget`,
  `RunnerRelease.forgetCooked`).
- The runner's per-name resources: a plan buffer or inline texel slot that no run used in the last 8 runs goes
  (`_dropUnnamed`, every 64 runs) and so does an inline buffer whose bytes no run bound.
- The runner lets go of a device buffer's GPU memory when it drops the buffer (flutter_gpu G17,
  `DeviceBuffer.prismarineRelease`). A buffer carries no external size: without the release its memory would stay
  until a collection finalized it.
- A closed session lets go of its renderer with its GPU memory. The renderers' frame ends run from one persistent frame
  callback (`FrameEnds`), which a renderer leaves at its close. Flutter keeps every persistent frame callback for the
  life of the app. With a callback of its own each renderer stayed with all its loads after its close: every episode
  that the main menu started and every open of the menu's live backdrop added a whole renderer, about 1.1 GB of
  Flutter GPU memory for Ep201's Beacon Town.
- A closed session frees the native memory of its isolates, which the end of an isolate does not free. The renderer
  closes first and waits until the build isolate has freed its plan blocks and ended. Then the sim ends its session
  (`GameSession.dispose`), which ends the Enlighten solvers of the open scenes with their three worker threads each,
  and frees the pose store's blocks. The renderer and the build isolate read those blocks in place and must end
  before them. The main menu's read of a season and the setup's check of an episode tick their sessions, which
  opens Enlighten solvers too, and dispose them on their worker isolates. Last, a worker isolate gives the free pages of
  the C heap back to the OS (prismarine's `returnFreeMemory`). glibc keeps the pages that the arenas of the session's
  threads freed until that call.
- The C heap: on Linux the runner limits glibc to four arenas at its start (`MALLOC_ARENA_MAX` or `GLIBC_TUNABLES` set
  the limit instead). glibc made an arena for each thread that met a busy one, up to eight a core, and each arena kept
  the pages that its allocations freed. Each release after a scene's close gives the free pages back on a worker
  isolate (`returnFreeMemory`), as the close of a session does.
- An S1 pulled pool goes to the GPU without the vertices that no batch reads (prismarine's `compactPoolParts`). Each
  primitive of an S1 GLB has every vertex of its mesh, and Town Fair's pool held 6.27 million vertices of which
  265,000 are read. The cook writes only the read range of an unskinned primitive ([pipeline](pipeline.md)).
- An Enlighten solver reads its scene's probe mesh at the first probe lookup ([s2](s2.md)). The archives keep their
  own table of entries and not the zip crate's central directory, and a read of a part of a zstd entry decodes with a
  context that goes after the read (prismarine's `docs/areas/archive.md`).
- A pulled draw takes a mesh cooked into several scenes from its own scene's cooked data (the scene being made ready,
  else the one shown; `Pulled.batch`).
- A moving shadowed light reuses one set of buffers: Enlighten's duster passes are keyed by system, scene and light,
  with the update in the read-back buffer's last two words.
- The build isolate: when a scene's close takes agents out of the game, the builder and its frame source forget them
  (`EffectPasses.forgetAgents`, `RuntimeFrameSource.forgetAgents`), with the mesh reads that no live agent, warm-up or
  listing still draws (`SliceAssets.forgetMeshes`), the batched skinning's places and the closed scene's warm-up. The
  skinning pool starts over and a kept skinned draw holds only while its mesh's place is the one it was made with
  (`_Kept.skinHolds`). The forgotten agents count as unseen again. A scene whose loads a release let go is made
  ready whole in its switch's hold when it opens again.
- The builder reads a mesh's vertices only for skinning and for a batch without a stored sphere or box (none in the S2
  slices) and it lets a decoded head go.
- The sim: a shown 3D scene's close lets go of the parsed clips and chores not asked for since the close before
  (`SliceIndex.loosenClips`, held weakly: one that a running chore or controller holds comes back as itself) and of
  the dialog lookahead's prefetches that the game did not ask for (`Preloader.dropStale`). A long shown scene does the
  same every 300 s of game time (`GameSession.loosenEvery`). Nothing else may hold a let-go clip or chore: the chore
  engine's clip memo is forgotten at each let-go, its group masks hang on the chore resource (an Expando) and a snapshot
  write forgets its reverse indexes when done. The census counts let-go ones still alive.
- A chore that Lua changed (`ChoreSetLength`, `ChoreRemoveAgent`, `ChoreAddAttachmentKey`, a snapshot's restored
  length) is game state on its parsed object and is held for good (`ChoreData.markEdited`).
- An autosave's copies of the runtime sets are local to its bundle and are sent only once a sent set references them. A
  replaced copy leaves its parents' child lists (`PropSet.release`). Kept, the replaced copies reached ~50,000 on the
  sim and ~70,000 on each replica by 3,700 s of Ep205's route.
- The build isolate's material chains (`SliceAssets.chain`) leave out a mesh's embedded `__T3MaterialData__` (~11 KB of
  JSON, ~50 KB parsed), which no key read uses. Kept, Ep205's 5,198 chains held ~0.28 GB by 3,700 s.
- A real-time run's event log keeps its newest 20,000 lines on the sim and the UI's replica (`EventLog.window`). Its
  readers go by position, the run's `events.jsonl` has every line and the F1 panel's choice list keeps the choices
  offered and made (`EventLog.older`).
- A run's route goes into `route.jsonl` as it is recorded (prismarine's `RouteRecorder.recordTo`): the sim holds the
  lines of about a second, and F5, F12 and a restart read the file. A duster result with the words of the last one of
  its light and system is recorded without them. The snapshot shadow drops the frames that it has played
  (`RouteReader.forgetPlayed`). The end report's frame gaps are counts per tenth of a millisecond (`GapStats`).
- Pose-store blocks idle in their pools for 600 frames are freed.
- The decoded-audio cache (native) keeps what the last two scenes wanted, up to 256 MB in real time
  (`PRISMARINE_PCM_BUDGET=<MB>`; the cache's own default is 512 MB). Within a shown scene the mixer lets go of the
  sources that no live sound can play every 30 s, as at a scene change: a bound source holds its entry. Over Ep203 to
  1,200 s, 256 MB with the let-go against 512 MB without gave 40 voice-line waits against 33 (77 against 87 ms in all).
- Kept by design: the runtime property sets (the save's) and their views, the rigs' embedded material props without
  their compiled materials, which the draws read from the slice's records (5.6 MB on Ep201's sim for 923 materials),
  the save bundles (~100 MB), the audio event definitions (~94 MB: each keeps its raw JSON beside the parsed buses),
  the manifest entries decoded so far on each isolate (the sim refers to a value by the entry object that holds it) and
  the renderer's role views. Letting a closed scene's decoded manifest entries go back to bytes saved ~0.1 GB of live
  heap but cost ~160 ms at each reopened scene's switch. It is not in the player.

## Where it stands

### S2 frames at the play window

S2 draws at the window's resolution (the exe's rule, [s2](s2.md)). At the owner's play window (3600 × 2074, the 3D view
3600 × 2025) the heavy shots are held by the GPU on the reference Mac. Flutter composites the picture at the display's
120 Hz besides, ~1.5 ms a picture.

- The owner's Ep202 run (2026-11-19, `runs/20261119-010750`, 3600 × 2070, release replays; [design](../superpowers/specs/2026-11-19-gpu-frame-cuts-design.md)):
  the sim (3.6–7.4 ms), the build (3.6–9.4) and the record (3.1–7.7) fit a 60 Hz step everywhere. `render.gpuOwn` at
  the median is 9.9–10.0 ms in the recap's temple, 9.4–9.8 in its caves and 12.6–13.0 in the damaged Beacon Town
  (loads 23–41, high values). Paced at 60 (`--pace=2`, loads 6–7) the damaged town shows 54–56 pictures a second and
  the temple 58.5; 7–11 % of the town's steps are a display frame late, as many as its frames whose own GPU time is
  over a step. The town's frame by encoder (ms): the main pass 2.5, depth of field 2.5, HBAO 1.65, the cascades 1.7, the
  atlas mips 0.77 (24 passes), the local and rig lights' blurs and maps 1.1, post colour 0.6, SMAA 0.77, the stencil
  copy 0.2–0.5.
- Ep201's sea temple (the fifth playtest, run 20261118-135501, 330–370 s, release replays at loads 5–11): unpaced
  `render.gpuOwn` 9.6 ms at the median and 10.9 at p90, with 82–86 of a frame's passes retained, 90.8 pictures a
  second; paced at 60, 6 % of the frames over a step on the GPU. The exe keeps each light's static casters in a cached
  map and draws only the moving ones each frame ([s2/lighting](../formats/s2/lighting.md)); the port draws both into
  one map and leaves a light's map, blurs and mips alone while nothing it sees changed (`FramePlan.retained`).
- Rival Town's crowd shots (run 20261117-092555, 416–432 s and 438–458 s, main 05ac43f0, loads 9–12): paced at 60,
  59.7 and 59.1 pictures a second with 5 % and 1 % of the steps late; unpaced `render.gpuOwn` 13.9 and 12.6 ms at the
  median. The shots draw 1,700–2,160 draws and ~435 dispatches a frame (421 of them `CS_CullShadowCasters`, 0.13 ms
  of GPU in all). Each stage is near or over the display's 8.3 ms: the sim's tick 7.0–7.5 ms at p50 (headless 5.6:
  the Movers with every skeleton's pose 2.0, the render step 1.75, the chores 0.9), the build 6–7, the record 6–7.3.
  Rival Town's light shots (605 draws) run the sim at 6.4 ms a tick: most of the sim's cost there does not follow what
  is drawn. The crowd shot's encoders at 3600 × 2074 (19.2 ms in all): the main pass 5.7, HBAO 3.9 (its 16 layers
  2.5), the cascades 4.8 (their blur 1.9, their maps 1.4, the depth reduction 1.3, the fit 0.2), SMAA 0.9, depth of
  field 0.95, post colour 0.6, the atlas mips 0.5, glow 0.5, the G-buffer 0.4. The display's rate there needs about a
  third less GPU work and every CPU stage shorter.
- The free walk of Ep201 (425 s) with the pulled G-buffer: ~18.6 ms of passes, `render.gpuOwn` 15–16.5 ms at p50 in
  play, 44–52 pictures a second at loads 5–18. With the player's default window the free walk holds 61–64 pictures a
  second (build 11.4–11.9 ms, record 10.8–11.0 ms, GPU ~14 ms at p50) and the title shot 77–85.
- Depth of field: the exe's blurs take every tap of the largest blur's width at every pixel, 61 texels a pixel and pass
  at 3600 × 2074 at quality 2 (97 at quality 3), whatever is out of focus; the work grows with the cube of the view's
  width. Our blurs take only the taps that can add anything ([s2](s2.md)): depth of field 0.95 ms with its reach passes
  at quality 2 and 1.4 at quality 3, the back buffer byte-identical. A view wholly behind the far plane keeps every far
  tap (2.5 ms). A pass that puts heavy work on a small target is slow beyond its work: the near map in one step of
  16 × 16 texels a pixel into 113 × 64 took 0.7 ms. Two steps of 4 × 4 take 0.08. No other effect has a loop that
  grows with the view (the AO's directions and steps, the glow's and motion blur's taps and the shadow blur's radius are
  fixed counts).
- Quality settings at 3600 × 2074 (the free walk at 425 s, the replay bench's GPU p50): HBAO off (preset 3) 8.7 ms
  against 12.1–12.2; it keeps the meshes' HBAO programs over an HBAO target cleared to zero, whose term
  `min(1 − texel, 1)` is then exactly 1. "Render - DOF Quality" left unset stays the exe's 2 at every size: the low
  quality's quarter-size blur drew out-of-focus leaves as coarse stepped blocks (`$MCSM_DATA/evidence/leafao/sbs/d3_dof1_vs_dof2.png`).
- The AO works at half the view's size from 1,800 lines up (`RenderPrefs.hbaoWork`, [s2](s2.md)): 0.03 % of the back
  buffer's pixels move more than 8 levels, a few pixels' softer AO along silhouettes
  (`$MCSM_DATA/evidence/perf202/hbao125crop.png`). An early exit for an AO layer's pixel beyond the AO's distance took
  0.14 ms off the layers and was not kept: the compiler's other rounding of the changed program moved bytes of the back
  buffer by up to two levels.
- A plan's GPU time does not depend on the pace: the damaged town's frame replayed back to back, on a 60 Hz beat and on
  a 40 Hz beat takes 12.1–12.2 ms each way. `render.gpuOwn` reads 16–17 ms for the same work in paced play, since a
  frame's end is noted when the UI isolate next runs; compare unpaced replays.

The render scale ("Render - Scale", [s2](s2.md), [design](../superpowers/specs/2026-11-19-render-scale-design.md)), the
replay bench's GPU p50 of whole plans at 3600 × 2070 (loads 15–30 in swap; the ratios count, not the values):

| Scene | 100 % | 85 % | 75 % | 67 % | 50 % |
|---|---|---|---|---|---|
| Ep202 recap's temple, 45 s | 11.5 | 10.0 | 8.5 | 7.9 | 6.9 |
| Ep202 damaged town, 125 s | 12.7 | – | 9.1 | – | 8.2 |

The shadow maps, their blurs and the UI do not scale. The two scaling passes take 0.17 and 0.22 ms. At 100 % the plan
is byte-identical with one built without the option. In play (paced at 60, 140–165 s of Ep202) the damaged town's
`render.gpuOwn` is 15.6–16.1 ms at the median at 100 % and 9.4–9.6 at 75 %, with 24–36 % and 5 % of the frames over a
step.

The NVIDIA baseline (2026-11-12, the workstation's RTX 4060 Ti on Vulkan, mcsm10): the free walk's plan at 425 s and
3600 × 2074 replays at a GPU p50 of 4.9–5.7 ms against the M2 Pro's 12.1, its back buffer within rounding of the Mac's
(0.17 % of pixels more than 8 levels apart). HBAO off saves 0.9 ms there (3.4 on the Mac) and Ultra adds 0.7. The
replay needs only the plan's textures and meshes, the shaders without the Metal bundles, the manifest, materials, rigs
and skeletons (~0.9 GB of the slice).

### Allocation

- Each isolate's KB a frame headless (`alloc_run --parts`, product AOT, 2026-12-16, on the workstation), main 97ac91a11
  against branch `fix-alloc`. The sim and the build isolate:

  | Window | sim | build isolate |
  |---|---|---|
  | Beacon Town (route `ep201-owner`, 440–450 s) | 105.6 → 90.4 | 129.9 → 106.7 |
  | Fred Town (1,604–1,614 s from its snapshot) | 180.5 → 158.9 | 313.5 → 187.5 |
  | Ep203's prison (`adv_prisonMushRoom`, route 20261129-110812, 1,575–1,585 s) | 85.1 → 76.3 | 122.4 → 96.0 |
  | Ep205's twisted tower office (route 20261122-122038, 1,415–1,425 s) | 85.0 → 74.3 | 127.4 → 67.0 |
  | Ep102's courtyard (4–14 s) | 109.5 → 98.5 | 361.2, S1's |
  | Ep102's Witherstorm escape (757–767 s) | 108.5 → 106.2 | 396.6, S1's |

  The UI's forward, apply and read stay at 11.6, 25.4, 12.8, 4.8, 71.5 and 49.2, the S1 windows' mostly the plan's
  read.
- Fred Town's build on main by pass group (`alloc_run --groups` with marks inside the groups in a scratch build): the
  main pass 101 (the particles' draws 83, their vertex fill 77 of it), the local shadows 84 (the rigs' shadows 28, the
  casters' draws 28, the lights' views 15), the collect 37 (the particles' spawns 27), post 27 (the UI views 10, the
  glow 7) and the light grid 23 (its light blocks 22). Beacon Town's: the main pass 29, post 28, the local shadows 15,
  the collect 14, the G-buffer 13 and the cascades 10. The sim's largest phases on main are Beacon Town's scripts 23,
  movers 18, EnginePostUpdate 13 and chores 11. Fred Town's are its movers 40, render 27 and chores 25.
- The cuts: the S2 fill clamps a particle's colours and fade in place (77 to 21 in Fred Town's fill), a spawn's
  vectors, colour and animation tables go through kept storage (27 to 20), a changed light block goes into a ring of
  three kept blocks where it was copied anew, a light made again from changed keys with the same place, axes, angle,
  radius and near clip keeps its shadow views and matrices, the glow chain keeps its names, attachments, inputs and
  maps, the UI views' clustering refills kept lists and the pass groups run without closures. In the sim a mover's,
  a chore binding's and a trigger's name are lowercased through `lowerName`'s memo (about 40 strings a frame in Beacon
  Town). A mirrored clip's additive joint is an arena value. Plans stay byte-identical (`route_plan --digests
  --codec --native --rows --replica` at 30 times each of Beacon Town, Ep102's courtyard and Fred Town, the last from a
  snapshot at 1,588 s) and the fingerprints of the routes of Beacon Town, Fred Town, the courtyard and the Witherstorm
  escape are main's (`route_bench --fingerprint`).
- Left in the sim: a script thread that waits a frame yields by a Dart exception in `prismarine_lua`, which allocates
  lists at each throw (about 25 a frame in Beacon Town), Lua vectors as typed lists (`VectorType.push`), the chore
  engine's colour mixes as new lists (`_ColorValues`), `PropSetKeys._dirtyDeep`'s list iterators and the anchors'
  values (`GameAgent.anchorValue`), the last two in the store's and the replicas' code. Left in S2's build: the
  particles' objects (a `Particle` with its vectors per spawn), the fill's sines and cosines of spinning particles (16
  bytes a call, 21 KB a frame in Fred Town), skinned draws made anew each frame in the rigs' shadows, the local
  lights' maps, the G-buffer and the main pass, the UI views' frames (`viewFrame`) and the frame source's UI views
  (`RuntimeFrameSource.uiViews`: a list, a closure and a name a view a frame). S1's `layerSceneViews` lowercases its
  scene names each frame. The player's own UI isolate work (the runner's record, the widget rebuild of each frame) is
  not counted headless and has no allocation profile on Linux.
- The sim's KB a frame headless (`alloc_check`, product AOT, 2026-12-14, `data/evidence/simalloc/`), main f41b7b30c
  against branch `fix-simalloc`, both counted by the branch's `alloc_run`: Ep102's courtyard from 121.7 to 83.1, its
  Witherstorm escape from 187.7 to 136.8, Beacon Town from 151.4 to 109.1 and Fred Town from 198.2 to 182.9 (burst
  frames left out). The branch's `alloc_run` asks for the overlay model only as the player does, which alone took
  main's 126.6, 200.4, 164.0 and 208.9 to those numbers. By game phase (`alloc_run --phases`, the mean) the
  courtyard's EnginePostUpdate went from 40 to 22 and its send from 17 to 14, the Witherstorm's movers and poses from
  43 to 28, its EnginePostUpdate from 41 to 22 and its send from 22 to 18, Beacon Town's scripts from 32 to 23, its
  movers from 31 to 17 and its send from 25 to 21, Fred Town's send from 38 to 34, its chores from 32 to 26 and its
  render from 34 to 28. Fred Town's largest frame went from over 8 MB (the burst) to 7.7 MB. The build isolate and the
  UI are as they were.
- The cuts: a property flush takes its dirty records and callbacks into kept scratch that a nested flush stacks above,
  and a key callback's thread gets its arguments in a kept list. A script thread resumes through `resumeRaw` without a
  result record and list. AgentAttach computes the new local transform in kept doubles and writes no Location Info
  equal to the one held (`locationEquals`), the agent keeping its vectors while its numbers hold. An agent's runtime
  and scene sets are kept by entry. The tick walks its triggers, path movers, NavCams, periodics, walk animators, texts
  and style transitions over kept copies, the idle groups and the active scenes without iterators. The chore engine's
  scratch lists, a pose mixer's order, a blend layer's sums (a typed list by joint where each joint had eight boxed
  numbers in a map), a mirrored bone's reflection and a Rotate Host Node value are kept or come from the arena, and a
  clip layer returns its parts without a record. A clip's file is read into native memory for its parse. The draw
  answer gathers its scenes, texts and lines in kept storage, the camera's clip planes are read by keys hashed once,
  `AgentDistanceToScreenPos` projects its corners into kept storage, an Enlighten light's duster key and the scene
  sync are made again only on a change, and closures whose contexts were made at every call (the chore camera layer,
  the drawn agents' view test, a walk animator's forward, a material's change test) are cold methods or static
  helpers. Fred Town's burst was the entry index that a snapshot's read leaves stale, made again one entry at a time
  (16 MB at the first lookup). It is now made at its full length. Fingerprints (`route_bench --fingerprint`) of the
  four windows' routes and D1's are identical to main's and D1's reference, and plans are byte-identical
  (`route_plan --digests --codec --native` at 40 times of the courtyard, the Witherstorm and Beacon Town and D1's 24).
- Left in the sim: the game's own Lua (tables, string concatenation, vector userdata from the math and transform
  bindings, `string.find` captures, a key callback's new thread and its stack) is most of EnginePostUpdate, the
  flushes and the scripts. The send is new message objects each frame (the property deltas, pose records, the draw
  answer's maps and Enlighten's probe SH copies); writing them into kept native blocks, as the plan codec does, is the
  next structural step. The chore engine mixes property values as new lists through `MixOps` (colours, `colorAt`,
  `MixEntry` and `MixParts` per value). The largest frames are chore and clip parses at a chore's or a dialog line's
  start: 21 clips at Fred Town's 1,611.7 s (7.7 MB), eight at the Witherstorm's 760.9 s (4.4 MB). `alloc_run` replays
  without the preload pool, which parses them on worker isolates in the player; a clip let go at a close or the
  five-minute loosen is parsed again when a collection has freed it, which makes such frames depend on timing.
- Each isolate's KB a frame headless (`alloc_run --parts`, product AOT, 2026-12-14, `data/evidence/zeroalloc/`), main
  0df807f7e against branch `fix-zeroalloc`: the build isolate on Ep102's courtyard (4–14 s) from 571 to 326, on its
  Witherstorm escape (757–767 s) from 1,342 to 842, on Beacon Town (440–450 s) from 142 to 133 and on Fred Town
  (1,604–1,614 s from a snapshot) from 364 to 324. The sim stays at 127, 201, 164 and 229, the UI's replica and plan
  read at 53, 188, 14 and 28. The builder's make is most of the build isolate (309, 800, 121 and 300 after the cuts),
  the codec's write 7 to 46. The sim's tick is 105 to 180 and its snapshot and send 22 to 49. The UI's plan read
  holds a one-off large block of 14 MB at the courtyard and 37 MB at the Witherstorm.
- The cuts: S1's builder writes an agent's bounds again in place while its sets hold and keeps the draws of a rigid
  agent that moved (the Witherstorm's flying blocks) and of an agent whose view depth moved, with the translucent
  draws' sort keys made again. A pass's skinned forms and row ids, the skin batch's places and the duplicate test's
  lists are kept lists. A type-3 light's caster fit and light transform, a light's packed position, falloff and wrap
  and S2's UV transform are written into kept storage. The trig functions of the exe's CRT return their region beside
  the value, without a record: 16 bytes a call where it was 59. Plans stay byte-identical (`route_plan --digests
  --codec --native` at 40 times of the courtyard, the Witherstorm and Beacon Town and at D1's 24 times of the
  treehouse).
- Left on S1's builder: the solve of an object whose lighting inputs moved (`lightObject`: its candidates, slots,
  sorts and the result), an agent's outline hulls (their draws made anew each frame), the per-view lists and light
  placements of `_scenePasses`, `AgentLook.read` of a look whose read keys a chore animates, `FrameSlots.slotPass`'s
  draw list in prismarine, cleared and grown each frame. On S2's builder the local
  shadows' camera views and kept frames (`LocalShadowView.camera`, `_KeptLightFrame`), the light-env rows and the
  post plan's resources.
  The plan codec's read and write and the player's build-isolate messages (the timings maps, the ops lists) are the
  plan stream's work.

- The particles' kept draws against main 2ba7ab7c6, the release player on the M2 Pro with `--verbose_gc` and
  `--profile`, back to back in two rounds at loads 4.5 to 11 (2026-12-14, `data/evidence/keptinline/`): MB a frame,
  young collections, new draw objects a frame (`count.render.newDraws`) and the record ms at the median and the 90th
  percentile. The courtyard intro (route `ep102-court`, 2–21 s) 2.04 and 2.39 MB against 2.12 and 2.35 (60 and 63
  collections against 52 and 58), 50 new draws a frame against 4.2, the record 1.69/2.75 and 1.81/2.64 against
  1.62/2.27 and 1.65/2.38 ms. The Town Fair (route `ep101-A`, 686–712 s) 1.32 and 0.74 MB against 1.20 and 1.19 (56 and
  36 against 57 and 55), 54 and 60 new draws against 14.7, the record 2.72/3.62 and 2.98/6.66 against 2.46/3.50 and
  2.51/3.33 ms. Beacon Town (route `ep201-owner`, 435–490 s) 0.46 and 0.45 MB against 0.44 and 0.44 (81 and 105
  against 84 and 97), 4.6 new draws against 1.8. Fred Town (1602–1620 s) 0.62 and 0.60 MB against 0.65 and 0.51 (27
  and 26 against 22 and 17), 10.0 new draws against 4.4. The plan's ints a frame went from 5,480 to 3,080 at the
  courtyard and from 8,040 and 8,920 to 5,600 at the fair. A third pair with the vertices in three buffers in turn,
  at loads 9 to 12, gave 54 against 4.4 new draws a frame at the courtyard, 16 with the change at the fair and 4.5
  against 1.7 at Beacon Town. The MB a frame of these windows vary by more than the change from run to run. The builder and the codec headless (`route_plan --codec --native` under JIT with
  `--verbose_gc`, every frame of the window) allocate 3.02 against 2.88 MB a frame at the courtyard (6–21 s) and 2.35
  against 2.17 at the fair (690–712 s). The runner's share is not in that count.
- S1's courtyard and Witherstorm windows of Ep102 against S2's Beacon Town walk and Fred Town, the release player on
  the M2 Pro with `--verbose_gc`, main 2b45111f2 against branch `fix-s1alloc` (the cuts below), back to back in two
  rounds at loads 5 to 12 (2026-12-14, `data/evidence/s1alloc/`), MB a frame and young collections. The courtyard
  intro (route `ep102-court`, 2–21 s) went from 2.52 and 2.62 to 1.52 and 1.88 (83 and 75 to 58 and 55), the
  Witherstorm escape (route `origperf-wither` from 745 s, 757–800 s) from 2.49 and 2.58 to 1.78 and 2.04 (146 and 135
  to 83 and 79, idle scavenges 113 to 64). Beacon Town (route `ep201-owner`, 435–490 s) stays at 0.46 and 0.47 (97 and
  100) and Fred Town (route of 2026-11-21, 1602–1620 s) at 0.87 and 0.76 (37 and 36). The same window of one build
  varies by about a third from run to run with the scene's loads and the machine's load.
- The courtyard's allocation by isolate in a profile build with the site sampler (`alloc_sites`, 4–20 s, samples of
  1.38 of the run's 1.45 MB a frame, before the cuts): the build isolate 0.92, the UI 0.29 and the sim 0.17. The build
  isolate's share is S1's look builder: each agent's draws 0.37 (temporaries, map walks, closure contexts and the
  solve's keys), the particles 0.14 (new vertices, draws and resource maps of every emitter each frame), the shadows
  0.09, the render textures, the text draws and the look values 0.05 each, the plan's send 0.05. The UI's share is the
  plan reader and the runner for the draws that are new each frame (the particles' and the texts'), about half of it,
  then the texture loads. Beacon Town's 0.39 MB a frame in the same build is spread evenly, 0.17 on the UI, 0.17 on
  the sim and 0.15 on the build isolate, no site over 0.006.
- The cuts: S1's skin once reads a rig's file into native memory once for all of its primitives that a frame first
  draws (each primitive read and parsed the whole file into the Dart heap, about 0.7 MB a frame where characters first
  show headless). The builder looks up an agent's look, a prop and a texture's keys without `putIfAbsent` closures,
  makes the text draws' closures only for agents with text and walks the render textures' lists without a tear-off.
  The mirrored world, the set and bound centres, the agents by name and a posed agent's caster corners are written
  into kept storage, the solve compares an object's lighting inputs to its key without making a new one. Float32
  rounding goes through kept scratch. A texture of an overlay is read into native memory for its upload. Plans stay
  byte-identical (`route_plan --digests --codec --native` at 40 times of each S1 window).
- Release players with `--verbose_gc` over five windows (2026-12-12, `data/evidence/alloc46/`), main against the
  cuts of 0.4.6, MB a frame on the M2 Pro and on the RTX 4060 Ti: Ep201's playtest route at 400–428 s 0.86 → 0.46 and
  1.00 → 0.75, the treehouse with D1's input at 20–60 s 1.12 → 0.98 and 1.19 → 1.03, Fred Town (Ep204, 1602–1620 s)
  1.38 → 1.12 and 1.78 → 1.04, the cliffs (Ep204, 802–820 s) 2.69 → 2.36 and 2.28 → 2.38, the Town Fair (Ep101,
  686–712 s) 2.48 → 2.30 and 2.61 → 2.33. The budget on Ep201's window is 0.65 MB a frame. The cliffs and the fair
  replay faster than the game's clock and hold a scene switch and its preloads, which vary by about a third from run to
  run.
- The same runs over three windows (2026-12-12, `data/evidence/alloc46b/`), main f0cace6cf against S1's kept glow and
  text draws, the UI deltas of the changed items and the cooked pools inflated in native memory, back to back, MB a
  frame and young collections on the M2 Pro: the treehouse 0.96 → 0.85 (306 → 261), the fair 2.31 → 2.05 (122 → 105),
  Ep201's window 0.66 → 0.60 (87 → 67); on the RTX 4060 Ti the treehouse 1.04 → 0.93 (318 → 277) and the fair 2.33 →
  2.06 (125 → 111). New draws a frame went from 10.8 to 6.3 at the treehouse and from 57 to 46 at the fair, where 34
  of them are the particles'. The UI's deltas carry 66, 242 and 169 bytes a frame in those
  windows (`count.ui.bytes`), mostly the subtitle's reveal and the dialog's timer, which change in each frame of a
  voiced line and of a timed choice. The two cooked pools of Ep101's fair stage (17 MB packed, 150 MB inflated, 22 MB
  of streams kept after the compaction), read ahead headless through a worker that inflated them with `gzip.decode`,
  took 65 to 69 young collections, grew the old space by 137 MB and held up to 134 MB of external memory. Inflated by
  the archive library and compacted from its memory they took at most one collection and 14 MB of old space, the
  kept streams.
- The site profile (`alloc_sites`) lost most samples with the profile engine's default sample buffer, which a read
  after the window finds overwritten ("How to check it"). It ranks sites; the release IL decides which are real. The
  doubles that it reports in the chore engine, the anchors and the joint mixes are not boxed in release.
- The preload pool's one-shot workers are not sampled. They parse clips into the Dart heap, and `Isolate.exit` hands
  the clips over without a copy. Native memory cannot go that way.
- The new generation stays at 64 MB. 256 MB halves the collections but lengthens each (p90 9.5 → 12.5 ms): total pause
  −25 %, the tail unmoved. 16 or 32 MB give shorter, more frequent scavenges and more frames over 20 ms.

### Collections and the frame graph

On Ep201's playtest route at 400–428 s (2026-11-16, release, mcsm11 engine) with the idle-point collections no collection falls
inside a frame but a load burst's: 16:64 gives 75 collections of ~1.5 ms, 8:32 147 of ~1.0 and 32:96 34 of ~2.2. A
collection costs ~0.8 ms plus ~0.045 ms a MB in use (remembered objects and cards, then survivors). Frames over 20 ms
(~100–150 of 2,259, noise between runs) hold no collection. The window's frame takes ~9 ms against 8.3 ms of refresh,
which makes it alternate one and two intervals; the record is ~5.3 ms of the UI isolate, half of it Dart and 12 %
Metal's pass begins. The 50 ms gaps are the dialog's preload jobs (`job.run`). The system allocator is 1.4 % of the
player's busy samples (4.2 % of the main thread's, 40 % of that Metal's own allocations at each render encoder's
creation).

The idle points of `realtime_gc.dart` against main 97ac91a11, release players on the RTX 4060 Ti under Linux at
3840 × 2160 with `--verbose_gc` and `--pace=display`, back to back (2026-12-16, `worst/runs/al-*`,
`worst/scripts/al-gc.py`, `data/evidence/fixalloc/`). Beacon Town is route `ep201-owner` at 435–490 s and Fred Town
route 20261121-214458 at 1,600–1,622 s from a snapshot at 1,588 s, whose loads still run in the window. Young
collections a minute with their pause p50 and max in ms, then the frames over 12.5 ms and the time they lost past
8.33 ms:

| Round, window | main | branch |
|---|---|---|
| 4, Beacon Town, loads 4.4 and 4.7 | 169, 1.8/5.1; 266 frames, 2,154 ms | 125, 1.5/5.1; 39 frames, 255 ms |
| 5, Beacon Town, loads 2.6 and 3.3 | 176, 1.4/4.6; 28 frames, 178 ms | 169, 1.3/3.2; 23 frames, 152 ms |
| 4, Fred Town, loads 5.0 and 5.9 | 262, 2.7/14.4; 107 frames, 745 ms | 125, 5.6/12.2; 80 frames, 637 ms |
| 5, Fred Town, loads 9.2 and 11.2 | 103, 5.1/22.9; 584 frames, 4,395 ms | 129, 4.5/11.9; 191 frames, 1,497 ms |

On main 105 of the 109 idle collections of a Beacon Town run with frame-log notes ran at the sim's answer while the
step awaited it, 2.8 to 14 ms into their frame. The step's wait held the pause. Each frame with one had a gap of 10 to
13 ms. The census's first cause counts a collection of 3 ms or more and put these frames of 1.5 to 2.5 ms pauses under
other causes. With the branch Beacon Town's young collections all run at idle points with 1.7 to 2.2 ms of the frame
left at the median. 18 to 33 of them in a window run past that time, by 11 to 55 ms in all. With little load the sim's
answer comes before the step. Main's idle points then did not delay it either (round 5). Round 4's branch ran the
48 MB maximum by its option on the build before that default. Fred Town's loads fill new space in
frames that leave no idle point: 8 to 10 of its 22 to 25 young collections a window still run inside a frame, 6 to
8 ms at the median.

The census of the RTX on 2ba7ab7c6 (2026-12-14, 50 windows of 45 s of S1 and S2, `--verbose_gc`, its logs and the
scripts of the analysis in `$MCSM_DATA/evidence/survivors/`) had 49.8 s of collection pauses in its windows: idle
scavenges 27.7 s, finalizes 12.0 s, scavenges inside a frame 5.0 s, store-buffer evacuations 3.5 s. A scavenge costs
about 0.2 ms a MB that survives it there. Its parts, by the GC log, the VM's `--scavenge_census=<n>` (bytes copied
and promoted by class) and `heap_young` between two heap snapshots of a profile build one second apart (prismarine's
`docs/areas/profiler.md`):

- 11.1 s of the finalizes and 3.4 s of the evacuations came from the old space's compaction rounds. A finalize's pause
  follows the pointers into the round's pages that the store buffer holds, about 8 ms a 100 blocks. The buffer that a
  round leaves forces an evacuation of the whole new space. Rounds went on while each gave anything back. In steady
  play each gave back a few MB of what the game had just promoted: a mark every half second. A series ends
  at a round that gives back little since prismarine 6e53aff ("GC pacing"). The size of the old space adds about
  1.3 ms a GB to a finalize.
- S1's large survivors, 1.5 MB a frame promoted at Ep104's chasm (483–525 s) on the census's build, were the
  particles' inline vertex blocks (`_Uint8List`, `InlineGeometry`) that the plan's codec kept for the draws made
  anew each frame. The particles' kept draws (26fe008c9) took them out: main promotes 0.01 MB a frame there.
- On main a steady window's survivors are 0.3 to 0.5 MB a scavenge on the M2 Pro: the runner's draws and plan
  objects, about 2 MB a second at Beacon Town. The large ones come for about ten seconds after a start or a switch:
  parsed JSON (`_OneByteString`, `_Map`, `_List`, `_Uint32List`) that the game keeps, 10 to 25 MB a scavenge. At
  Beacon Town these were the rigs' embedded material props of the sim (65 MB in 923 maps with their compiled
  materials, 5.6 MB without them), the dialog lookahead's clips and chores (16 and 6 MB), material props (6 MB) and
  the build isolate's mesh heads (6 MB). Each census window starts 3 s after a `--start-at`, whose fast-forward ends
  in such a load: the first 5 s of the windows had 2.6 times the pause a second of the rest.
- A sample of Beacon Town's scavenges on the Mac (`sample`): about half copying and roots, a third the parallel
  scavenger's workers waiting for each other at its barriers, a sixth the finalizers of the textures that the review
  ring made from each frame's picture, one Metal release each, which ReviewShots releases at once since 99b0f7ade.
- Release players on the M2 Pro with `--verbose_gc`, main f41b7b30c against the branch, back to back in three rounds
  at loads 5 to 12 (2026-12-14, `mac-runs.tar.xz` and `table.txt` in the evidence folder): the rounds' end alone in
  the first round, then with 16 MB rounds, the rigs' index and the review's textures. Ep104's chasm (route
  `ep104-A`, 483–525 s): marks 127, 28 and 34 a minute against 0 to 17 once the series after the load ended, finalizes of a
  round up to 59 ms with a store-buffer evacuation of 9 to 14 ms after each against 10 to 32 ms and 4 to 22 ms with
  16 MB rounds. Ep204's cliffs (route of run 20261121-214458, 836–878 s): marks 73, 35 and 27 a minute against 3 to
  14, finalizes up to 47, 65 and 163 ms against 20 with 16 MB rounds. Beacon Town (route `ep201-owner`, 425–489 s)
  ran 1 to 9 marks a minute on main in these runs against 114 in the run with `--scavenge_census`, as the series of
  rounds went on or ended by chance; in the third round main against the branch: young pauses 2.5, 9.2 and 21.8 ms
  at p50, p90 and max against 1.7, 4.2 and 12.0, finalizes 4 up to 22 ms against 1 of 2 ms, frame gaps over 16.7 ms
  99 against 28, the old space 901–1,004 MB against 791–922. The young collections' survivors are 0.3 to 0.6 MB at
  the median on both sides in all three windows, the promotion 0.5 MB a second at the chasm, 2 at Beacon Town and 16
  to 18 at the cliffs, whose window starts in a load. The frame gaps of the other windows moved with the Mac's load.
- The compact forms of the kept data ("Loads off the frame"; 2026-12-15, `$MCSM_DATA/evidence/compactjson/`). Samples of
  Ep201 parsed alone and summed from heap snapshots: 300 clips held 15.5 MB of the Dart heap in 175,000 objects and
  hold 2.4 MB in 29,000; 300 chores 28.7 and 16.4 MB; 1,000 agent entries 15.3 and 9.9 MB; the sim's sound banks
  with their prefetch, read at a session's start, 171 and 65 MB (3.1 and 1.0 million objects). The heads that the scene
  preload reads on workers for the sim's material runtime (Beacon Town: ~2,400 meshes), which wait decoded until the
  agents' setup takes them, are cut to what that setup reads: Ep201's 8,492 heads as JSON from 224 to 61 MB. A
  headless replay of Beacon Town's sim (425–440 s, preloading in real time) kept 16.8 MB of young objects on main, 12
  MB of them clips and 2.5 MB chores.
- Release players on the M2 Pro with `--verbose_gc` and `--snapshots=read`, main ebc213028 in two rounds against the
  branch at loads 4 to 10, over the 15 s of wall time after the start or the switch. Young pauses p50/p90/max and
  their sum in ms, MB promoted and the young collections' largest survivors in MB:

  | Window | main, first round | main, second round | branch |
  |---|---|---|---|
  | Beacon Town's start (`ep201-owner`, 425 s) | 11.5/24.7/43.8, 1,365; 1,948; 61 | 10.8/22.9/40.2, 1,322; 1,930; 76 | 4.5/9.5/24.0, 590; 760; 32 |
  | Ep101's switch to the forest stage (`ep101-A`, 604 s) | 1.5/9.6/36.2, 368; 404; 33 | 1.4/8.6/25.0, 298; 298; 38 | 1.2/4.7/10.8, 220; 225; 22 |
  | Fred Town's start (`ep204-fred`, 1,602 s) | 8.9/37.1/64.8, 1,133; 1,388; 67 | 9.9/26.4/47.3, 1,036; 1,376; 54 | 5.2/17.4/40.2, 673; 687; 51 |

  Without the walked asset lists (two rounds, the second with the cut heads) Ep101's switch came out as above and the
  starts did not move beyond the noise of the loaded Mac. The starts promote their JSON in the first nine seconds,
  of which old space keeps little: a mark gives back 200 to 800 MB each time. By the census (`--scavenge_census=1`)
  of Beacon Town's window it is parsed JSON that survives two young collections, on main strings 0.86 GB, lists 0.47
  GB, maps 0.19 GB and their index lists 0.20 GB, about the same with the cut heads. A headless replay of the same
  window with the sim alone (one run each, `--verbose_gc`) summed young pauses of 1,742 ms on main, 515 ms without the
  cut heads and 288 ms with them. It promoted 1,100, 759 and 442 MB. Its workers ran 40, 27 and 16 jobs of mesh
  heads there, a count that moves with the replay's timing.
- A macOS `sample` of the player in the first 8 s after Beacon Town's start, its Dart frames symbolized by `atos` from
  the App framework's dSYM (`scripts/sample_run.sh` in the evidence folder), placed a third of the JSON decoding in
  `SliceOverlays`' asset list: every worker job decoded the 6.9 MB list whole for its first file of a dependency, some
  50 MB of maps and strings that the job held until it ended. The rest: the UI's mesh heads for the GPU
  (`Assets._makeMesh`), the material descriptions (`SliceMaterials.withLooks`), the sim's mesh bounds
  (`DrawnAgents._boundsOf`), a checkout's run trace (`RunTrace.tick`, the fast-forward's event log) and the particle
  files. With the asset lists walked, the headless window of Beacon Town's sim summed 21 ms of young pauses in 31
  collections, the longest 2.2 ms. It promoted 16 MB: its preload's worker jobs were done before the window. By the
  census of the player's window, the branch with the walked lists promoted 750 MB against 1,943 MB on main, its strings
  0.29 GB against 0.86 GB. The young collections' largest survivors were 31 MB against 64 MB. One young collection of
  that run took 569 ms and promoted 12 MB, on a Mac that paged under the load of other runs.

### The worst scenes on the RTX

A sweep of 39 windows of 12 s on the workstation (2026-12-10, RTX 4060 Ti, a headless GNOME Shell at 3840 × 2160 and
120 Hz, main 6b8fc3bef, loads of 1.5 to 3.8, `$MCSM_DATA/evidence/perf5/sweep-p5m.txt`) ranked the windows of earlier
sweeps and the scenes of Ep106 to Ep108 and Ep202's wonderland and rebuilt town by the frame gap's p90. Ep104's chasm
(260 s, 60.7 ms) and Sören's valley (90 s, 28.1 ms) were held by the GPU (below). Every other window is bound by the CPU,
the build isolate's p90 the longest stage, then the UI's record: Ep204's cliffs (805 s, 31.2 ms) and Fred Town
(1,605 s, 26.1 ms), Ep103's lab (2,619 s, 25.4 ms), Ep205's tower office (1,605 s, 22.3 ms), Ep101's Town Fair
(688 s, 21.2 ms) and Ep107's town construct (4,618 s, 20.2 ms). The rest of Ep106 to Ep108 and Ep202's wonderland and
rebuilt town stay at 8.3 to 18.3 ms.

perf profiles of those windows (10 s each, `$MCSM_DATA/evidence/perf5/scripts/prof5.py`, which gives a function's
callers and callees and the map lookups by their first own caller) rank S2's build isolate as the local shadows
(30 %, `_lightPasses` 19 %, in it `meshDrawPlan` on kept caster draws 9 %), the particles (about 20 %: the step 11.5 %,
the fill 6.5 %), the plan writer (9.5 %, its role hashing 3.8 %) and the Enlighten maps' word compare (5.6 %). Map
lookups are a quarter of the samples by their leaf, spread over more than 40 callers with none over 2.3 %. S1's build
isolate is the agents' draws (44 %: the caster corners 8 %, the joints 8 %, the joint posing in both 7 %), the writer
(13 %) and the shadow plan (11 %). The sim is the chore gather (17 %), the frame extract (10 %), the audio bridge (8 %),
the Enlighten update (5 %) and the view test (5 %).

The round after it (the Enlighten maps' versions, the particle fill's sine and box, the audio bridge's key strings,
the shadow stamps' role lists, the frame source's kept views) against main, two back-to-back pairs on the RTX at loads
of 2.3 to 5.5 (`$MCSM_DATA/evidence/perf5/pairs-p5a.txt`), the build isolate's p50 and p90 in ms: the cliffs from 11.1
and 16.7, 10.3 and 14.5 to 8.1 and 12.0, 8.8 and 11.2; the Town Fair from 11.5 and 21.3, 8.7 and 18.4 to 8.2 and 18.2,
6.9 and 13.6, its sim tick from 5.7 and 10.2 to 4.8 and 6.8 in the second pair; the lab from 9.8 and 26.1 to 8.2 and
25.7; the tower office and Fred Town within the noise of their GPU waits. The real-time pairs vary with the
host-visible memory placement on this card (below); the headless times are steadier.

The tower office's window (1,605 to 1,620 s), main against the kept state above (two back-to-back pairs at loads of 2
to 6), p50 and p90 in ms:

| | Frame gap | Sim tick | Build | Record |
|---|---|---|---|---|
| Before | 15.0–16.1, 28.7–29.8 | 8.3–8.7, 17.0–17.1 | 12.2–12.4, 28.4–30.2 | 6.9, 12.9–14.0 |
| After | 10.8–11.7, 21.4–21.9 | 6.6–7.1, 11.9–12.9 | 9.9–10.9, 21.7–22.2 | 5.7–5.8, 11.5–11.7 |

Headless, the sim's `game.total` p90 fell from 8.9 to 6.2 ms over Ep201's first 200 s, 8.8 to 6.6 over Ep104's first
450 s, 5.8 to 4.7 over Ep205's first 700 s and 5.2 to 3.5 over Ep103's first 300 s, with the same fingerprints.

The next round (the inherited answers forgotten per key, the shadow casters' corners and spheres, the emitter keys,
the particle fill, the object blocks', skin batch's and roles' marks) against the round
above, one back-to-back pair at loads of 3 (2026-12-10), p50 and p90 in ms of the build isolate: Fred Town (1,605 s)
8.4 and 17.5 before, 8.0 and 16.7 after; the tower office 9.2 and 19.7 before, 8.3 and 16.4 after; the cliffs (805 s)
9.3 and 13.1 before, 8.9 and 11.8 after.

The round after it (the writer's role hashes once a message, the marked post cameras, light environment blocks and
S1 MaterialParams, the kept parents, S2's kept gather and god mode's kept answers), headless on the M2 Pro
(`route_plan --codec --native`, 1920 × 1080, loads of 3 to 7, back-to-back pairs, the build and the encode in ms a
frame): Ep104's chasm (270–280 s) 4.98 and 0.70 before, 4.16 and 0.46 after; Ep205's tower office (1,600–1,612 s)
3.71 to 4.16 and 0.43 to 0.47 before, 3.66 to 4.39 and 0.30 to 0.37 after over three rounds. The encode fell by a
quarter in every pair. The office's build stayed within the pairs' noise of 0.2 ms, the gather's kept draws alone
too (4.32 against 4.14 and 4.33 against 4.49).

A re-sweep of 19 of those windows on prismarine9 (2026-12-10, main 66caba2b1, loads of 2.5 to 13,
`$MCSM_DATA/evidence/perf7/sweep-p7m.txt`) found every window bound by the CPU, the chasm's GPU time at 2.9 ms at p50.
By the frame gap's p90: Ep204's cliffs (48.4 ms) and Fred Town (36.6 ms) at loads of 7 to 13, the chasm (35.3),
Ep202's damaged town at 405 s (26.9), Ep205's tower office (26.9), the Town Fair (25.8) and the lab (25.4). At the
cliffs and in Fred Town the UI isolate holds the frame (record p50 11.5 to 12.2 ms), the engine's own recording a
third of its samples. The shares of the build isolate by perf samples are in `rtx-profile-shares.txt` there.

The round after it (S1 skin once's mesh and group tables kept, S1 MaterialParams compared at the frame's end, the
replicas' attachment version, the particles' kept sines, the flames' kept materials, the meshes' flags, the face
test's order, the skin once records in the draws' builder slot, the anchor keys and the four-float repack, measured
with a face's draws kept too), headless on the M2 Pro (`route_plan --codec --native`, 1920 × 1080, two rounds back to
back at loads of 3 to 6, the build in ms a frame, `pairs-c.txt`): Fred Town (1,600–1,612 s) 6.21 and 5.96 before, 5.07
and 5.08 after; the tower office 4.09 and 4.56 before, 3.77 and 4.00 after; the lab 5.46 and 5.00 before, 4.79 and
4.52 after; the chasm 4.33 and 5.07 before, 4.93 and 4.14 after; the cliffs 7.63 and 7.29 before, 7.68 and 7.71 after.
On the RTX in real time (the build isolate's p50 and p90 in ms, rounds at loads under 8, `rtx-pairs-p7c*.txt`):
Fred Town from 8.8/18.1 and 6.9/13.6 to 7.9/14.9 and 7.9/12.6, the office from 8.7/19.1 and 9.9/23.4 to 7.9/18.1
and 8.8/21.9, the cliffs from 8.7/11.5 and 9.0/14.5 to 8.1/10.8 and 8.4/11.7, the damaged town at 405 s from
10.8/22.9 and 8.3/15.6 to 10.4/21.5 and 7.8/14.6. The chasm and the lab moved within the noise of their sims'
ticks of 8 to 9 ms. The frame gap stays where the UI isolate holds it. Profiles after the round
(`rtx-profile-after.txt`): the flames' standard blocks are gone from the samples and their materials fell from 2.4 to
3.5 % to 1.3 to 1.9 %, the parents' lookups from 1 to 1.9 % to none, `_Kept.again` from 3.8 to 8.1 % to 3.3 to 4.6 %
and the sim's anchor visit from 3.5 to 4 % to 2.4 %. A local light's face that kept its draws while its casters'
agent frames held was tried and dropped: in these windows every face has a moving caster. Its draws held in 0.13 %
of the samples and its record of them cost 0.37 %.

The round after it (the placements apart, the idle emitters, the audio bridge's kept emitter keys and S1 skin once's
kept tables), headless on the workstation (`route_plan --codec --native`, 1920 × 1080, two rounds back to back, the
build in ms a frame, `$MCSM_DATA/evidence/perf8/hab.txt`; the first round beside captures at loads of 3.5 to 11, the
second at loads of 2 to 12): Ep202's damaged town (405–417 s) 6.47 and 3.78 before, 5.88 and 3.25 after; the cliffs
13.09 and 22.45 before, 12.77 and 17.11 after; Fred Town 8.40 and 7.83 before, 9.15 and 7.88 after; the tower office
7.13 and 6.75 before, 7.70 and 5.43 after. Perf samples on the RTX in real time: agent placement fell from 8.8 to
5.1 % of the build isolate at the damaged town and from 4.3 to 2.3 % in Fred Town, the attached agents' frame walk
from 3.9 to 0.3 %, the emitter updates at the damaged town from 3.0 to 1.4 %; the sim's audio bridge from 10.5 to
8.5 % and 6.8 to 5.8 %, its key reads from 2.8 to 0.8 % and 1.8 to 0.4 %.

The round after it (the audio bridge's kept emitter entries and liveness, the root attachments placed from the
parent's world, the particles' kept agent state), perf samples on the RTX in real time against perf-8
(`$MCSM_DATA/evidence/perf9/profiles.txt`): the attached agents' world walk (`AgentWorld.worldInto`) fell from 3.6 to
0.2 % of the build isolate at the damaged town, and agent placement from 5.4 to 3.7 % of it and from 4.3 to 2.6 % of
the sim. The sim's emitter updates fell from 5.2 to 3.7 % there, from 3.7 to 2.3 % in Fred Town and from 5.4 to 1.8 %
at the cliffs, the whole audio bridge from 8.2 to 7.0 %, 5.6 to 4.1 % and 8.5 to 4.7 %. The particles' kinds lookup
fell from 0.9 to 0.2 % of the build isolate at the damaged town.

### The UI thread's record on the RTX (0.4.11)

The owner's play of 0.4.10 on the RTX 4060 Ti under Windows at 3840 × 2071 (`$MCSM_DATA/evidence/owner-dumps-1213b`,
their `--profile` runs in `$MCSM_DATA/evidence/cpu0411/rtx`) left Ep201's Beacon Town free walk (430–510 s) held by the
UI thread: the record took 10.8 ms of a plan of about 2,600 draws, the M2 Pro's about 4 ms, while the sim (6 ms) and
the build (8 ms) were within 1.3 times the Mac's. GC was 0.4 % of the UI thread. The UI thread ran at 1.34
instructions a cycle with 21 L1 misses per 1,000 instructions (`perf stat` on the workstation's RTX under Linux, the
same scene, `worst/runs/c411m-bt`). Perf samples with the engine's unstripped library and the split Dart symbols
ranked it: the engine's frame table, copied and sorted for each of about 85 passes (about 8 %); draws recorded anew in
every frame because Beacon Town's per-caster plan buffers (`casterStart<n>`, `casterArgs<n>`) took all 512 places of
the table (about 250 unsteady binds a frame); the pulled prepare (17 %), with a bucket key record hashed for each draw
and a walk to each draw's blend list; a scan of size names with string compares (about 6 %); and kept maps cleared at
their largest size for each of about 600 dispatches (about 4 %). prismarine 125da97 and engine patch 0051 fix these:
the passes of a run share one frame table of 4,096 places by version, and the Dart walks keep their answers. On the
workstation's RTX under Linux (back-to-back pairs, `worst/runs/abb*`) the free walk's frame gap went from 12.3 to 8.8
ms at the median and 16.2 to 14.7 ms at the 90th percentile, the record from 9.2 to 6.3 ms, the UI's untimed work from
8.8 to 6.0 ms and the build from 12.4 to 7.5 ms. On the M2 Pro the draws recorded anew went from about 150 to 28 a
frame, and D1 stayed identical. The replays' slowest builds were two plans in one UI frame (`render.buildCpu`, the
build isolate's own CPU time, 15.4 ms in 15.5). The key light's skinned caster sets are then culled in one dispatch of
the app's kernel `compute/cull_shadow_casters_batch.comp` with CS_CullShadowCasters' arithmetic per batch, where the exe
dispatches once per set (`cascade_cull_batch.dart`): the free walk's compute dispatches went from about 380 to 43 a
frame, and on the M2 Pro the record's compute part from 1.0 to 0.26 ms and the record from 4.0 to 2.6–2.8 ms at the
median, with the captures of eight moments, events and audio byte for byte the same on Metal and Vulkan. After the
round the UI thread's record is still its largest part: the NVIDIA driver 14 %, the engine's replay of kept draws and
its texel views 7 %, the pulled prepare's copies 8 %. The raster thread made about four memory allocations, five
images and 18 image views a frame on Vulkan, about 0.76 ms (a timing layer's counts, `agents/seccb/runs/vkt1` on the
workstation). Two allocations, two images, four views, a framebuffer and a render pass were the root layer's 4x colour
and depth-stencil at 3840 x 2160, dedicated allocations of 133 MB each, made anew each frame since the Linux and Windows
embedders ask for a backing store every frame (engine patches 0033 and 0034). The rest was the review's shot of each
shown frame (`review_shots.dart`), a picture snapshot at 640 x 360 with a 4x colour and depth-stencil of its own. Engine
patches 0053 and 0054 (prismarine branch `raster`, not released) keep both. In the free walk on the RTX the raster
thread's Vulkan calls fell from about 950 to 210 µs a frame and its FrameTiming raster time from 0.80 to 0.25 ms at the
mean, with D1 and the captures byte for byte the same (`agents/raster` on the workstation). The review's resolve
texture with its mipmaps, nine views, a framebuffer and a render pass a frame remain.

### The UI thread's record in the escape and in Beacon Town

The record of a plan on the UI thread (`render.record`, prismarine's `FrameRunner.run`), profiled on the workstation's
RTX 4060 Ti under Linux at 3840 × 2160 with perf at 4 kHz, the split Dart symbols and the engine's unstripped library
(`worst/runs/rp-*`; `worst/scripts/rec-perf.sh` runs a window and `recprof.py` cuts the UI thread's samples into
records). A row of the profile sums the records of its frame. 8 to 21 % of the escape's rows and 1 to 20 % of Beacon
Town's hold two plans whose builds arrived in one UI frame. In Beacon Town those rows made most of the 90th and 99th
percentiles of a profile at a load of 10.

In S1's Witherstorm escape (`origperf-wither`, 758–806 s) a record of main took 1.95 ms in the fastest half and 9.7 ms
in the slowest tenth. Two thirds of the growth was the pulled prepare. About one frame in three the shared rows of the
pulled passes started over: a material row bound by a role that the frame did not give counted as a row that no longer
fits (83 of 240 runs). Every pass then walked its draws and wrote all their rows again, about 650 rows a frame. S1's
main and occlusion passes also walked all their draws in most frames, as a few of their draws are made anew in every
frame: the glow over the Witherstorm's cones with the camera's axis in its block, the water's texture swaps, the sign
posts' texts, a rig and the smoke. The rest of the tail is the first record of draws new to the runner, about 20 µs a
draw for its pulled form and bucket key, in bursts of 50 to 450 draws at a cut.

prismarine `record` keeps a role's row when the frame does not give the role and keeps the places of a draw that left a
pass for 120 walks. It walks a pass in the plan's order from its first changed draw only and takes the unchanged draws
at its end from the last walk. A pulled pass keeps its stencil writes with the pass. The escape's rows of new draws fell
from about 610 to 25 a frame and its draws walked from about 1,170 to 975. Two back-to-back pairs of release players
(`worst/runs/rab<round>-<app>-<scene>`, `--pace=display`) give the record at the median/90th/99th percentile in ms, for
all rows and for the rows of one record:

| Window, round, loads | Main, all rows | Branch, all rows | Main, one record | Branch, one record |
|---|---|---|---|---|
| Escape, 1, 5.7–6.5 | 3.92/7.86/18.21 | 3.45/6.52/15.98 | 3.60/6.22/11.30 | 3.33/5.65/11.59 |
| Escape, 2, 1.5–2.5 | 3.49/6.22/12.71 | 3.31/5.50/13.29 | 2.96/5.47/12.24 | 2.88/4.81/10.40 |
| Beacon Town, 1, 1.7–6.0 | 3.10/4.42/7.67 | 2.35/3.11/5.62 | 3.08/4.14/5.97 | 2.35/2.99/4.39 |
| Beacon Town, 2, 1.5–5.2 | 2.46/3.24/5.94 | 2.77/3.87/6.43 | 2.45/3.19/4.84 | 2.75/3.64/5.33 |

The escape's pulled prepare went from 2.44 and 1.99 to 2.00 and 1.83 ms a frame at the mean. Beacon Town follows the
machine's load more than the change, whose stencil writes save about 0.1 ms there. In the slowest tenth of the
escape's records the walks (1.1 ms) and the first pulled forms of new draws (1.4 ms) are what is left of the prepare.

A walk that takes every span of the last walk's draws again, not only the unchanged end, found few spans: a draw new
to a pass moves the members and buckets after it, which a span keeps by place. The walked draws fell by 8 % more and
the change was left out. The captures of D1, of Beacon Town at eleven times and of the escape at thirteen times, with
the sim in its isolate, are main's byte for byte on Vulkan, as are their events.

In Beacon Town (`ep201-owner`, 440–490 s) a record walks a pass in about one frame of ten and writes no rows. Two
thirds of it is the engine and the driver: Impeller's replay of kept draws (`RenderPass::ReplayOne`,
`RenderPassVK::Draw`, the descriptor sets) and the NVIDIA driver, 0.6 ms in the fastest half and 1.5 ms in the slowest
tenth. The Dart part is about 1 ms, spread over the passes, kept draws and dispatches.

### The RTX at 120 Hz

Main f93c98a3f (prismarine18) on the RTX 4060 Ti under Linux at 3840 × 2160 and 120 Hz, `--pace=display`, loads of 1.2
to 5.2 (2026-12-16, `worst/runs/ug-*`; the scripts in `$MCSM_DATA/evidence/uigpu/scripts`). The GPU's own time of a
frame from engine patch 0055's completion times agrees within 0.1 ms with a Vulkan layer's GPU timestamps
(`agents/postspike/vkts`, `ugvk.py`). A profile row sums the sections of its records: a row of two records read 8.5 ms
of GPU where each took 4.3. Per record, p50 / p90 / p99 in ms:

| Window | GPU own | Frames over 7.5 ms | Record | Plans not painted |
|---|---|---|---|---|
| Beacon Town (`ep201-owner`, 435–490 s) | 4.18 / 4.41 / 4.54 | none | 2.29 / 2.86 / 4.38 | 6 % |
| Fred Town (`fred204`, 1,600–1,622 s) | 2.44 / 3.34 / 3.90 | none | 2.50 / 3.56 / 5.29 | 10 % |
| The Witherstorm escape (`origperf-wither`, 752–800 s) | 5.25 / 6.35 / 15.98 | 8 % | 1.96 / 3.63 / 7.58 | 12 % |
| Ep102's courtyard (`ep102-court`, 3–21 s) | 4.23 / 5.30 / 5.46 | none | 0.90 / 1.22 / 2.23 | 16 % |

The escape's frames over 7.5 ms are at 787–800 s, one frame in five there. Their first compute pass, S1's `skin once`
with one or two dispatches, takes 10.5 to 11.3 ms on the GPU against 0.1 ms in the other frames. The passes after it
keep their times. Two of its records took 167 and 631 ms at cuts, with the skin once's grown sources.

The UI thread in Beacon Town (perf at 4 kHz over 25 s with the engine's unstripped library, `uiprof.py`) is busy 419 ms
a second at 112 pictures a second: the record about 290 ms (its Dart 126, the engine and the NVIDIA driver about 165),
Flutter's frame 31 (build 9, semantics 9, paint 5, the frame ends' callbacks 5, layout 1), the tick 19, the plan's
decode 8, idle collections 6, timers 5 and messages 2. 3,938 of 3,993 plans arrive after the step that asked for them
and were recorded in the message of their arrival, which `loop.untimed` held until a record outside the step and an idle
collection counted as timed UI work. Flutter's frame, messages, timers and collections inside a frame are left in
`loop.untimed`. In the escape on the branch (`ug-b4-wither-p`) they are 1.4 to 1.6 ms at the median: the decode of S1's
larger plans 0.3 ms a frame, the VM's incremental marking and compaction 0.4, Flutter's frame 0.23, collections inside a
frame 0.16 and the kernel 0.3. The tick's largest own part is the draw request's check of UI scenes, which lower-cases
the names of every scene of the slice for each active scene (`Session._isUi`, 2.4 ms a second).

Beacon Town's window has 40 to 48 frame gaps over 12.5 ms, most of them in its first 3 s, the end of the start's loads.
The UI thread is held there by young collections of the start's promotions, records that wait for new draws' loads and
waits on a mutex in the engine (`std::mutex::lock` in libflutter, 365 waits in 25 s, 1 ms at the median and up to
4 ms). Between them it waits for the next display frame in `epoll_wait`. A record of one plan over 6 ms is a cut: 178
to 393 draws new to the runner, 91 to 440 kept draws recorded again, 750 to 1,700 draws walked by the pulled prepares
and 146 to 390 new rows (`rectail.py`). The other rows over 6 ms hold two records after a stall of the UI thread, the
older plan's picture shown before the newer one's.

Kept passes (engine patch 0052) against a build of the branch that kept draws and sent no pass as one unit, a switch
made for the measurement and not kept, in pairs back to back at loads of 1.1 to 4: Beacon Town's record took 2.49
against 2.33 ms at the median in one pair and 2.16 against 2.39 in the other, the escape's 1.93 against 1.92 and 1.94
against 1.97, Fred Town's 2.64 against 2.74. Beacon Town's GPU took 0.1 to 0.15 ms more with them in both pairs (4.16
against 4.01, 4.13 against 4.02). They do not measurably help these windows. The escape's slow `skin once` came in two
of the three runs with kept passes and in neither of the two without them, too few runs to tie it to them.

Main against the branch `fix-uigpu` with `takePicture` and the timed records, two rounds back to back with the order
turned in the second, at loads of 1.0 to 2.4 (`worst/runs/ug-r<round>-<window>-<build>`, `ug-table.py`). Each cell gives
main, then the branch, p50 / p90 / p99 in ms. Pictures a second are the pictures painted for the first time
(`count.render.shown`), where `pipe_table.py` counts the plans recorded. The room column is the branch's own
`render.awaitRoom`.

| Window, round | Pictures a second | Frame gap | GPU own | Record | `loop.untimed` | Room on the GPU |
|---|---|---|---|---|---|---|
| Beacon Town, 1 | 112.2; 118.0 | 8.33 / 8.34 / 12.44; 8.33 / 8.34 / 12.22 | 4.14 / 4.36 / 4.48; 4.14 / 4.38 / 4.50 | 2.15 / 2.75 / 4.33; 2.15 / 2.76 / 4.29 | 1.96 / 2.92 / 7.55; 0.00 / 0.00 / 6.04 | 0.00 / 0.00 / 0.00 |
| Beacon Town, 2 | 112.0; 118.0 | 8.33 / 8.34 / 12.39; 8.33 / 8.35 / 11.89 | 4.15 / 4.39 / 4.50; 4.14 / 4.38 / 4.50 | 2.17 / 2.73 / 4.11; 2.13 / 2.75 / 4.25 | 1.98 / 2.86 / 7.29; 0.00 / 0.00 / 5.69 | 0.00 / 0.00 / 0.00 |
| Fred Town, 1 | 98.4; 110.3 | 8.33 / 10.84 / 19.95; 8.33 / 10.48 / 19.59 | 2.60 / 3.36 / 3.72; 2.60 / 3.35 / 3.71 | 2.67 / 3.87 / 6.09; 2.54 / 3.75 / 5.45 | 2.30 / 5.06 / 13.54; 0.00 / 3.55 / 11.73 | 0.00 / 0.00 / 0.00 |
| Fred Town, 2 | 98.5; 109.9 | 8.33 / 10.72 / 19.43; 8.34 / 10.95 / 18.95 | 2.59 / 3.39 / 3.88; 2.60 / 3.39 / 3.79 | 2.67 / 3.85 / 5.37; 2.68 / 3.93 / 6.32 | 2.27 / 5.02 / 13.20; 0.00 / 3.39 / 11.69 | 0.00 / 0.00 / 0.00 |
| The escape, 1 | 97.4; 101.1 | 8.33 / 10.12 / 17.34; 8.33 / 10.25 / 19.87 | 4.92 / 5.59 / 6.16; 4.93 / 5.74 / 16.15 | 1.84 / 3.50 / 6.93; 1.92 / 3.77 / 7.72 | 1.74 / 5.01 / 11.96; 1.39 / 4.75 / 12.64 | 0.00 / 0.00 / 2.78 |
| The escape, 2 | 94.6; 103.3 | 8.33 / 9.98 / 18.76; 8.33 / 10.31 / 20.63 | 4.93 / 5.74 / 15.94; 4.92 / 5.56 / 6.09 | 1.88 / 3.58 / 7.82; 1.93 / 3.60 / 7.43 | 1.71 / 5.03 / 13.12; 1.56 / 4.84 / 11.03 | 0.00 / 0.00 / 0.00 |
| The courtyard, 1 | 103.2; 119.6 | 8.33 / 8.34 / 8.38; 8.33 / 8.34 / 8.39 | 4.21 / 5.36 / 5.40; 4.24 / 5.37 / 5.43 | 0.85 / 1.17 / 2.20; 0.85 / 1.19 / 2.22 | 0.67 / 1.34 / 3.13; 0.00 / 1.05 / 2.64 | 0.00 / 0.00 / 0.00 |
| The courtyard, 2 | 101.0; 119.7 | 8.33 / 8.34 / 8.45; 8.33 / 8.34 / 8.39 | 4.22 / 5.36 / 5.41; 4.22 / 5.16 / 5.40 | 0.86 / 1.20 / 2.21; 0.85 / 1.18 / 2.28 | 0.68 / 1.30 / 3.03; 0.00 / 1.14 / 2.67 | 0.00 / 0.00 / 0.00 |

Every window paints more of its pictures: the courtyard 119.6 to 119.7 a second against 101.0 to 103.2. The frame gaps,
the GPU and the records move within the noise of the pairs. The escape's slow `skin once` came in one run of each build
and made its only waits for room on the GPU.

Frame Delivery's two values on the build with the setting, back to back at loads of 1.1 to 1.6 (`worst/runs/ug-r4-*`):
the courtyard painted 119.7 pictures a second with Smooth and 104.3 with Low Latency, which left 110 of 864 plans
unpainted. Beacon Town painted 114.3 with Low Latency against 118.0 with Smooth in the rounds above. The pair's Smooth
run of Beacon Town ran beside another job at a load of 20 and does not count.

### The change-driven build

The build of Ep201's Beacon Town free walk (the owner's route of 0.4.10, 430–488 s) with the agent numbers and
versions of the [change-driven build](../superpowers/specs/2026-12-14-change-driven-build-design.md) ("Kept frame
state"), against main 236cf01d8. The source lists 1,033 agents a frame, 173 of them drawn with 1,902 draws. About 60
of the drawn agents move or change pose in a frame. On the workstation's RTX 4060 Ti under Linux at 3840 × 2160
(`worst/runs/cbx*`, `cby*`), the table gives the build's own CPU time at the median/90th percentile, its mean and the
means of the groups that changed, in ms:

| Round, loads | Build, main | Build, change | Mean, main | Mean, change | Gather | Cascades | Main pass |
|---|---|---|---|---|---|---|---|
| 1, 0.5–1.9 | 5.46/11.30 | 4.16/10.79 | 6.99 | 5.34 | 1.39 to 1.01 | 1.02 to 0.63 | 1.28 to 0.83 |
| 2, 1.7–2.4 | 5.38/11.83 | 5.37/9.30 | 6.72 | 6.20 | 1.28 to 1.17 | 1.05 to 0.69 | 1.18 to 0.97 |

The change's run of the second round had the sim's tick 20 % slower than main's run. A third round ran beside another
agent's job at loads of 9 (left out). On the M2 Pro in real time at 1920 × 1080 through the measure lock
(`$MCSM_DATA/evidence/cbuild/runs/r3-*`, loads of 4 to 13), two pairs back to back gave the build's CPU time at the
median/90th percentile of 6.50/11.02 and 4.91/9.89 ms for main against 3.65/8.94 and 3.71/8.63 for the change, the means
of 6.62 and 6.03 against 4.59 and 4.82, the cascades of 1.04 and 0.93 against 0.51 and 0.55 and the main pass of 1.18
and 1.07 against 0.74 and 0.78. A `sample` of 25 s of each player counts 6,856 samples in the build for main and 4,924
for the change at a382237d1: the gather from 1,556 to 1,339, the cascades from 1,159 to 620, the main pass from 973 to
566, the local shadows from 1,289 to 1,019 and the source's update from 638 to 404. What remains of the gather is each
agent's placement and pose check in the source and the rig volumes of animated rig members. The plans of the free walk
(nine times from 429 to 452 s), Ep205's tower office, Ep202's damaged town and Ep204's cliffs (six times each) are
main's by `route_plan --digests --codec`. The captures of the free walk at eight times with their events and audio and
D1 are main's on the M2 Pro.

### The change-driven S1 build

The [change-driven S1 build](../superpowers/specs/2026-12-14-s1-change-driven-build-design.md) against main f41b7b30c
over the census windows: Ep106's mansion interior (route `ep106-A`, 1,093–1,135 s and 2,440–2,482 s), Ep105's new
world (4,855–4,897 s), Ep107's badlands town (1,052–1,094 s), Ep103's End mansion (2,388–2,430 s) and Ep102's
Witherstorm escape (route `origperf-wither`, 757–800 s). Each window starts from a snapshot 13 s before it
(`$MCSM_DATA/evidence/s1cbuild/snaps`). The plans at each second of five windows are main's by `route_plan
--digests --codec --native`, the mansion's over a replica too. In the escape 8 of 42 plans differ from main's. They
are the plans of main with the kept blocks' two fixes (the shadow members, the lighting compared bit for bit) byte for
byte, over a replica too. In the two of them compared (765 and 776 s) they differ in the sign of a zero alone, the
`sh_min` of the lighting in 104 MaterialParams blocks: main kept a block whose lighting turned a zero's sign.

The headless build on the M2 Pro (`route_plan --codec --native`, 1920 × 1080, every frame built, through the measure
lock at loads of 6 to 9), main against the change, ms a frame:

| Window | Round | Mean | p50 | p90 | p99 |
|---|---|---|---|---|---|
| Mansion 1,093 s | 1 | 3.69 to 2.83 | 3.28 to 2.48 | 4.84 to 3.82 | 9.89 to 7.34 |
| Mansion 1,093 s | 2 | 2.61 to 2.68 | 2.41 to 2.49 | 3.24 to 3.48 | 5.43 to 6.30 |
| Mansion 2,440 s | 1 | 3.25 to 2.96 | 2.98 to 2.77 | 4.27 to 4.03 | 7.87 to 6.51 |
| New world | 1 | 2.02 to 2.27 | 1.92 to 2.09 | 2.67 to 3.27 | 4.61 to 7.52 |
| New world | 2 | 1.89 to 1.82 | 1.74 to 1.67 | 2.38 to 2.51 | 5.84 to 4.61 |
| Badlands town | 1 | 2.23 to 1.86 | 2.00 to 1.67 | 2.96 to 2.55 | 6.18 to 4.63 |
| End mansion | 1 | 1.64 to 1.71 | 1.40 to 1.50 | 2.38 to 2.46 | 4.44 to 4.49 |
| End mansion | 2 | 1.42 to 1.32 | 1.26 to 1.22 | 1.87 to 1.71 | 3.21 to 2.90 |
| Escape | 1 | 5.50 to 4.78 | 5.09 to 4.50 | 7.24 to 6.10 | 14.18 to 9.34 |

The rounds differ by up to a third on the same tree. Stopwatches around the builder's stages
(`$MCSM_DATA/evidence/s1cbuild/survey`) put the agent loop at 2.28 to 1.56 ms a frame in the mansion, 3.95 to 3.24 in
the escape, 1.81 to 1.10 in the badlands town and 1.03 to 0.69 in the End mansion. The looks read again fell from 18
to 4 a frame in the mansion and from 22 to 12 in the new world, whose other 10 agents key their texture flipbooks in
every frame. The frames that made 94 to 135 agents' draws again after the scene's look was read again are gone.

The release player on the M2 Pro in real time at 1920 × 1080 (`render.build`, p50/p90/p99 in ms, loads of 6 to 17):

| Window | Round | Main | Change |
|---|---|---|---|
| Mansion 1,093 s | 1 | 23.86/28.51/51.24, 398 plans | 3.63/4.98/9.82, 1,111 plans |
| Mansion 1,093 s | 2 | 4.61/9.26/12.92 | 4.45/9.38/12.97 |
| Mansion 1,093 s | 3 | 63.44/78.28/143.65, 161 plans | 6.08/10.64/18.76, 955 plans |
| Escape | 1 | 5.94/11.59/31.43 | 5.60/10.53/25.94 |
| Escape | 2 | 5.53/9.74/17.19 | 5.74/10.18/17.74 |
| Escape | 3 | 6.26/12.13/27.64 | 5.59/10.38/18.74 |

Main built the mansion's plans in 24, 63 and 67 ms of the build's own CPU time at the median in three of its five
runs (two of them before the rounds, at 67 and 4.7 ms). Its player then showed a new plan in a third to an eighth of
its frames. The change's three runs built them in 3.6 to 6.1 ms. The cause in main is not traced: a `sample` of the
release player came back without stacks. The other runs differ within the rounds' noise at the median. The escape's
99th percentile fell in two of three rounds.
### The pulled passes' kept rows

Each pulled pass keeps the rows of its draws at places from frame to frame (step 1 of the [scene instance
tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md)). Before it, Beacon Town's G-buffer added its
793 rows again in every frame, as a role's changed length voided its whole prepare. The main pass added its draws again
in 62 % of its prepares. Every frame copied every table whole into the frame's buffers. S1's courtyard added the
rows of its occlusion, shadow map and main passes in every frame, since its material blocks are roles. With kept rows, a
frame of the free walk at the median walks no pass, writes no row of a new draw and 12 role rows and copies 11 KB.
Release-player pairs on the M2 Pro at 1920 × 1080 with the pacer off (`$MCSM_DATA/evidence/instancetables/runs`) give
the record ms at the median/90th/99th percentile:

| Window | Main | Kept rows | Loads |
|---|---|---|---|
| Beacon Town (`ep201-owner`, 435–490 s), round 2 | 3.38/5.24/9.21 | 2.79/4.68/8.87 | 7.5–13.5 |
| Beacon Town, round 3 | 3.17/5.14/8.98 | 2.76/4.75/8.52 | 7.8–10.3 |
| Fred Town (1,602–1,620 s) | 3.47/5.04/9.81 | 3.03/4.21/6.46 | 7.5–11.2 |
| Ep102's courtyard (`ep102-court`, 2–21 s), round 1 | 1.56/2.78/6.88 | 1.09/1.85/3.72 | 6.4–10.7 |
| Ep102's courtyard, round 2 | 1.64/2.35/5.02 | 1.07/1.83/4.88 | 7.5–10.7 |

A pass's prepare went from 0.138/0.493 to 0.029/0.055 ms at the median/90th percentile in Beacon Town
(`PRISMARINE_PULLED_STATS`), from 0.028/0.191 to 0.017/0.045 ms at Fred Town and from 0.225/0.350 to 0.046/0.231 ms in
the courtyard. A frame's prepares take 0.13/0.53/1.4 ms in Beacon Town (`render.pulledPrepare`). The player's new space a
frame went from 0.52 to 0.45 MB in Beacon Town, 0.61 to 0.34 MB at Fred Town and stayed at 2.15 MB in the courtyard. The
build isolate is unchanged. A first round in Beacon Town ran its main player beside a Time Machine backup at a load of 40
and is left out. The captures of Beacon Town at eight times with the sim in its isolate, of Fred Town at five, of the
courtyard at four inline and in the isolate with their events and audio are main's byte for byte on the M2 Pro, as is
D1. The check mode of kept draws compared 1.93 million records over the free walk and found none that differs.

### The local lights' casters and the main pass's rows

Steps 2 and 3 of the [scene instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md) cut the
build isolate's work per frame. A local light keeps its casters and each face's draws while its casters hold. The main
pass gives its unskinned opaque batches as rows in its opaque order. A headless CPU profile of the build (`route_plan`
under the VM service, `$MCSM_DATA/evidence/instancetables2/prof`) puts the local lights' passes, caster lists and atlas
cells at about 5 % of the build in Beacon Town (443–455 s), where two lights cast. They are about a fifth of the build
at Fred Town (1,604–1,614 s), where about ten lights draw 1,660 casters a frame. The cinematic shadows that
`addLocalShadows` starts are another 15 % in Beacon Town, most of it the rigs' volumes. The main pass was 19 % of the
build in Beacon Town, most of it the kept draws' roles given again and the sort of its opaque draws.

Release-player rounds on the M2 Pro at 1920 × 1080 with the pacer off, base (step 1), step 2 and step 3 back to back
(`$MCSM_DATA/evidence/instancetables2/runs`), give the build ms (`render.buildCpu`) and the groups of the steps at the
median/90th/99th percentile:

| Window, round, loads | Build: base, step 2, step 3 | Local shadows | Main pass |
|---|---|---|---|
| Beacon Town (`ep201-owner`, 435–490 s), round 1, 8–35 | 4.31/9.59/13.42, 5.75/9.68/14.84, 3.84/8.18/11.62 | 0.96/2.18, 1.19/2.09, 0.87/1.90 | 0.50/1.80, 0.72/1.97, 0.34/1.05 |
| Beacon Town, round 2, 6–14 | 3.78/8.66/12.21, 3.80/8.76/12.35, 3.77/8.37/11.11 | 0.86/2.02, 0.82/1.88, 0.82/1.86 | 0.41/1.59, 0.44/1.64, 0.37/1.01 |
| Fred Town (1,602–1,620 s), round 1, 4–7 | 4.43/6.28/10.90, 5.04/6.35/8.87, 4.91/6.17/10.22 | 1.80/2.97, 2.12/2.81, 2.02/2.71 | 0.96/1.36, 1.03/1.31, 0.99/1.30 |
| Fred Town, round 2, 6–10 | 5.00/6.57/11.16, 5.07/6.43/11.02, 4.69/6.03/11.15 | 2.09/2.90, 2.03/2.77, 1.86/2.62 | 1.01/1.35, 1.05/1.32, 0.93/1.21 |
| Ep102's courtyard (`ep102-court`, 2–21 s), 5–7 | 2.94/5.52/7.14, 2.96/5.53/6.86, 3.02/5.60/6.93 | | |

The second commit of step 2, faces that test only the moved casters, against step 3 in the same way:

| Window, round, loads | Build: step 3, step 2b | Local shadows | Main pass |
|---|---|---|---|
| Fred Town, round 3, 8–55 | 5.10/6.80/8.93, 5.01/6.33/10.28 | 2.13/3.00, 2.07/2.79 | 1.00/1.33, 1.00/1.27 |
| Fred Town, round 4, 6–14 | 4.78/6.24/9.67, 5.17/6.36/11.61 | 1.91/2.68, 2.12/2.77 | 0.96/1.26, 0.99/1.26 |
| Beacon Town, round 3, 5–9 | 4.18/6.61/11.92, 3.78/7.95/11.35 | 0.92/1.46, 0.83/1.78 | 0.39/1.05, 0.36/1.02 |

The local shadows group holds the cinematic shadows too. The runs of a round drift with the machine: in Beacon Town's
first round and Fred Town's first, the gather that neither step changes took 23 to 28 % longer in the later runs. Step 2
takes 0.09 to 0.16 ms off the local shadows' 90th percentile and leaves their median within the rounds' drift. At Fred
Town every light had a moving caster in every frame. With step 2 alone no face was drawn again there. With step 2b a
face draws its last frame's draws again when no moved caster was or is in it, but most of Fred Town's faces have one and
still test their casters and plan their draws in every frame (`$MCSM_DATA/evidence/instancetables2/prof/fred-s4`). The
rounds of step 2b stay within the drift of their runs. Step 3 takes the main pass's 90th percentile in Beacon Town from
1.6 to 1.0 ms and the build's 99th percentile from 12.4 to 11.1 ms in the second round. At Fred Town the main pass is
mostly the particles' buckets. S1's courtyard is unchanged, as neither step touches its builder. The record stays within
the rounds' noise: in Beacon Town's second round 2.28/4.67/7.59, 2.37/4.68/7.66 and 2.44/4.82/7.98 ms, at Fred Town's
2.65/3.83/7.90, 2.77/3.90/8.25 and 2.67/3.60/6.67. The main pass's rows are unculled on the CPU: the runner's draws a
frame at the median went from 1,630 to 2,205 in Beacon Town and from 2,475 to 2,639 at Fred Town. The runner's rows
bound by role went from 18 to 28 a frame at Fred Town (14.5 to 22 KB copied). The GPU's own time holds, with 8 to 11 %
of Beacon Town's frames over 16 ms in every run.

Headless builds of every frame (`route_plan --slow=0`, JIT, one at a time under the measure lock,
`$MCSM_DATA/evidence/instancetables2/hl-1.txt` and `hl.txt`) give the build ms at the median/90th/99th percentile. In
Beacon Town (440–470 s) step 1, step 2 and step 3 take 2.9/3.6/4.9, 2.9/3.7/5.2 and 2.7/3.3/5.0. At Fred Town
(1,602–1,620 s) they take 4.7/5.7/6.8, 4.5/5.4/6.5 and 4.9/6.2/7.7. In a second series step 2, step 3 and step 2b take
4.5/5.5/6.5, 4.9/6.1/7.4 and 4.5/5.4/7.7. About 217 of Fred Town's opaque draws are on screen. The main pass's rows
cover every unskinned opaque batch of the scene. Their upkeep in each frame, each agent's check and its roles given
again, follows the scene and not the view. The main pass took 1 ms or more in 170 of 961 frames with step 3 and in 98
with step 2. The release rounds at Fred Town do not show it.

The plans of the free walk (30 times from 441 s), Fred Town (30 from 1,603 s), the cliffs and the office (20 each) are
step 1's with step 2 and step 3's with step 2b by `route_plan --digests --codec --native --rows`. Step 3 changes the
main pass's plan: its captures of Beacon Town at eight times, Fred Town at five and the cliffs and the office at four,
with the sim in its isolate and their events and audio, are step 2's byte for byte on the M2 Pro, as is D1. The check
mode of kept draws compared 2.23 million records over the free walk with step 3 and found none that differs. The build
isolate's KB a frame (`alloc_check`) went from 133.0 to 132.6, 132.5 and 132.4 in Beacon Town and from 324.0 to 316.6,
318.8 and 318.9 at Fred Town with steps 2, 3 and 2b.

### The skin tables and the shared rows

Steps 6 and 4 of the [scene instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md). A macOS
`sample` of the release player in Beacon Town with step 3 (`$MCSM_DATA/evidence/instancetables3/runs/samp3-bt-base`)
ranks the build isolate's work: the local lights' passes with the cinematic shadows 20 % of `EffectPasses.build`, of
them the rigs' views 10 %, the gather 17 %, the main pass 16 %, the cascades 13 %, the G-buffer 12 %, the batched
skinning 6 % and the frame source's walk of every agent 4 %. The frame source's skinning rows (`_FrameSkins._skin`) are
11 % of the build. Half of that is their copy into a palette's order, the compare with the last copy and the lookups by
name. The rest is the posed joints. Map lookups by an agent's or a mesh's name are 12 % of the build, over the frame
source's placement, the skinning's places, the property views and the agent caches.

The rig volumes, the view world's root joint and the batched skinning read the rows in place in the frame source's
skin table by joint (`SceneAgent.skinTable`). A skinned draw keeps its skinning slot. A moving agent's kept draws that
bind its BufferObject by role hold while only its world moves. The pulled passes of a frame share one set of
object and material rows (prismarine's `_SharedRows`). Release-player rounds on the M2 Pro at 1920 × 1080 with the
pacer off (`$MCSM_DATA/evidence/instancetables3/runs`) give the build ms (`render.buildCpu`) at the median/90th/99th
percentile and the groups of the steps at the median/90th percentile. `sk` is the skin tables in place and `s4` adds
the shared rows. Their skinning sends a posed agent's palettes again at each new pose, where `fin` compares the rows
bit for bit as step 3 does:

| Window, round, loads | Build: step 3, sk, s4 | Local shadows | Skinning |
|---|---|---|---|
| Beacon Town (`ep201-owner`, 435–490 s), round 1, 5–6 | 3.78/8.30/11.99, 3.73/7.16/12.48, 3.85/8.10/11.65 | 0.80/1.80, 0.77/1.54, 0.85/1.85 | 0.22/0.46, 0.15/0.31, 0.16/0.34 |
| Beacon Town, round 2, 7–20 | 3.77/7.72/12.14, 3.86/7.76/11.60, 3.63/6.86/12.03 | 0.84/1.73, 0.84/1.68, 0.77/1.52 | 0.22/0.45, 0.17/0.33, 0.15/0.31 |
| Fred Town (1,602–1,620 s), round 1, 5–10 | 4.77/6.48/11.43, 5.10/6.22/9.52, 5.14/6.46/11.63 | 1.89/2.81, 2.06/2.75, 2.08/2.78 | 0.17/0.23, 0.11/0.16, 0.12/0.18 |
| Ep102's courtyard (`ep102-court`, 2–21 s), round 1, 6 | 2.93/5.52/7.14, s4 3.17/5.88/7.68 | | |

`fin` adds the skinning slots kept per draw and a moving agent's kept draws to s4, against s4 back to back:

| Window, round, loads | Build: s4, fin | Local shadows | Main pass | G-buffer |
|---|---|---|---|---|
| Beacon Town, round 3, 6–18 | 3.47/7.73/10.99, 3.36/7.05/10.11 | 0.70/1.59, 0.70/1.51 | 0.34/1.04, 0.32/0.92 | 0.34/0.93, 0.30/0.79 |
| Beacon Town, round 4, 3–6 | 3.40/6.53/11.05, 3.39/6.22/10.86 | 0.71/1.42, 0.71/1.38 | 0.31/1.04, 0.31/0.98 | 0.29/0.85, 0.29/0.79 |
| Fred Town, round 2, 5–9 | 5.08/6.83/10.83, 4.54/5.72/8.53 | 2.01/2.94, 1.79/2.41 | 1.05/1.37, 0.99/1.22 | 0.26/0.39, 0.23/0.33 |

Two later rounds of step 3 against fin in Beacon Town ran with the sim's clock down to 2.6 GHz in a tenth of their
frames or more and are left out (`runs/r5-*`, `runs/r6-*`).

The skinning's group falls by a third at the 90th percentile with the skin tables. The local lights' group with the
rigs' views falls by up to 0.3 ms. A moving agent's kept draws take 0.05 to 0.15 ms off the 90th percentile of the main
pass and of the G-buffer in Beacon Town. At Fred Town, where people walk past the lights, they take 0.5 ms off the
local lights' group. The build's percentiles move within the drift of the rounds in Beacon Town. At Fred Town fin's round
gives 4.54/5.72/8.53 ms against s4's 5.08/6.83/10.83. The rounds drift: the base's and s4's Beacon Town percentiles
are lower in rounds 3 and 4 than in rounds 1 and 2. Headless builds of every frame (`route_plan --slow=0`, JIT, under
the measure lock, `$MCSM_DATA/evidence/instancetables3/hl.txt`) give Beacon Town 2.90/3.60/4.90 ms with step 3 and
2.60/3.30/4.40 with sk back to back. A later series at loads of 11 to 13 gives 3.60/4.90/7.10, 3.50/4.70/7.00 and
3.40/4.80/8.10 for step 3, sk and fin.

The shared rows halve the role rows and the bytes copied in the courtyard, whose material blocks are roles in each of
its passes: 4 (37) role rows and 50 (110) KB a frame at the median (mean) with step 3, 2 (13) and 23 (61) KB with s4,
and its pulled prepares from 0.27/0.51/1.99 to 0.24/0.44/1.77 ms. In Beacon Town and Fred Town the role rows fall from
13 to 9 and from 28 to 13 a frame with the skin tables already. The shared rows leave them as they are. The
player's new space a frame stays within the rounds' spread, 0.42 to 0.58 MB in Beacon Town, 0.33 to 0.43 MB at Fred
Town in all but one run and 1.85 to 2.07 MB in the courtyard. `alloc_check` gives the build isolate 132.4 KB a frame in
Beacon Town and 318.9 KB at Fred Town with step 3 and sk, 130.5 and 314.9 KB with fin.

The plans of the free walk, Fred Town, the cliffs and the office are step 3's with sk and with fin by `route_plan
--digests --codec --native --rows`. The captures of Beacon Town at eight times, of Fred Town at five and of the
courtyard at four with the sim in its isolate and their events and audio are step 3's with s4 byte for byte. D1 is the
reference's with s4 and with fin. The check mode of kept draws compared 2.09 million records with s4 and 2.20 million
with fin and found none that differs.

### The originals on the RTX under Wine

GameApp.exe and Minecraft2.exe ran free in the Wine oracle on the workstation's RTX 4060 Ti under Linux at
3840 × 2160 (2026-12-14, loads of 0.8 to 2.1, no player beside them, `$MCSM_DATA/evidence/origperf`). Wine 11 and DXVK
3.1.1 translate their D3D9 and D3D11 calls to Vulkan. The numbers are an upper bound on the originals' cost under
Windows, not their cost there. The harness's ring of timing marks (`trace`, drained every 50 ms) gave the time between
Presents and between frame begins. The games presented through a rootful Xwayland at 3840 × 2160 in a headless GNOME
Shell at 120 Hz. The oracle's own Xvfb copies each picture through the CPU and held S1's main menu at 220 ms a frame at
this size. `Window Size` and `Windowed` were set in the running game and not saved. S1 ran at Render Quality 7, the
shipped default (level 0), S2 on the oracle's prefs (Render Quality 9, HBAO preset 5). Ours is app-c411e (main with
engine prismarine16) replaying the owner's routes through `worst/scripts/run.sh` on the same machine, in a headless GNOME
Shell at 3840 × 2160 and 120 Hz in FIFO mode. Its frame gap does not go under 8.3 ms.

| Scene | Original, frame p50/p90/p99 ms | fps | GPU load | Ours, frame gap p50/p90/p99 ms | Ours, GPU's own p50/p90/p99 ms | fps | GPU load |
|---|---|---|---|---|---|---|---|
| Ep102 courtyard intro, `cs_Enter_94` 2–21 s | 2.83/3.18/3.43 | 349 | 99–100 % | 8.34/14.80/18.67 | 8.61/16.48/21.36 | 105 | 99 % |
| Ep102 Witherstorm courtyard, from `cs_Enter_1` | 3.13/3.68/4.09 (46 s) | 318 | 99–100 % | 14.80/21.12/27.71 (757–800 s) | 16.84/22.77/37.86 | 71 | 100 % |
| Ep102 Witherstorm courtyard to the exit | not reached | | | 11.20/18.54/26.10 (757–839 s) | 14.26/21.58/34.78 | 79 | 100 % |
| Ep201 Beacon Town free walk, vsync as shipped | 8.33/8.52/8.90 | 119 | 80 % | 8.33/10.75/12.88 (435–490 s) | 3.96/9.61/15.32 | 119 | 96 % |
| Ep201 Beacon Town free walk, vsync off | 6.59/6.90/7.30 | 152 | 99 % | | | | |

S1 has no frame limiter of its own. Its main loop ran tens of thousands of frames a second at the main menu. In a scene its
render thread presented once per main frame. In a window it presents without vsync (DXVK's IMMEDIATE mode).
Full screen it asks for vsync (FIFO) and held an even 60.0 fps here, the 59.99 Hz of the mode that Xwayland offers,
where the same scene ran at 360 fps in a window just before. S2 presents with a sync interval of 1 in a window and full
screen alike and held 120 fps at 120 Hz. DXVK's `dxgi.syncInterval = 0` took the vsync off for the last row.

S1's courtyard costs the original about 3 ms a frame with its GPU fully busy. Our GPU's own time there is 8.6 ms in the
intro and 14 to 17 ms with the Witherstorm, three to five times as much. Beacon Town costs the original 6.6 ms a frame
with its GPU fully busy, more than our GPU's own 4.0 ms at the median. At the 90th percentile ours is held by the build
(12.0 ms).

Not checked: the originals under Windows, their GPU time per pass and the original's bridge (`cs_theBridgeTooFar`) and
run out of Redstonia. Without input the exe took the fail branches (`cs_failDescentIntoMadness_1`,
`cs_failTentacleDodge_1`) and showed "You died" after about 47 s. Its window ends at the tentacle attacks. The
Witherstorm start is the debug menu's "Ellie Witherstorm" with `2 - Ellie Interior - Escape Started` set first. The
original's Beacon Town is Jesse standing for 20 s and walking for 18 s after the "Beacon Town - Freewalk" debug start,
not the owner's route. In a window S1's swap chain is 3840 × 2140 (Wine's caption) for a back buffer of 3840 × 2160. Our
replays step one recorded frame of the route's dt per display frame, while the originals run at the wall clock.

### S1 in real time

Ep101's route to 240 s (2026-11-13, M2 Pro at 120 Hz): frame gap p50 8.35 ms, p95 11.0 ms, 52 gaps over 20 ms in 7,200
frames. The build isolate's p95 (11.3 ms) and the UI's untimed time (p95 7.3 ms) hold the rest of the tail. S1's
allocation fell after this run (above); its tail is not measured again.

Ep101's two heaviest early moments on the workstation (RTX 4060 Ti, a headless GNOME Shell at 3840 × 2160, 60 Hz and
scale 1.25, the window full screen, corpus route `ep101-A` replayed in real time, load 0.7 to 3.6; 2026-12-09,
`$MCSM_DATA/evidence/roses`). The montage's flower picking (567.9–573.5 s of the route) draws ~2,170 flower blocks in
the occlusion and main passes, ~4,400 draws a frame. The Town Fair's sign-up (682–722 s) draws a crowd's ~1,250
casters into the shadow maps.

| Moment | Build | Frames/s | Over 33 ms | UI record p50, ms | Occlusion buckets |
|---|---|---|---|---|---|
| Montage | before | 28.6, 30.1 | 76, 58 of 168 | 25.2–28.2 | 2,169 |
| Montage | shared depth roles | 50.4, 51.1 | 0 of 168 | 14.4–14.9 | 495 |
| Town Fair | before | 51.3, 50.8 | 62, 92 of 1,200 | 9.0–18.4 | |
| Town Fair | shared depth roles | 54.0, 54.3 | 21, 26 of 1,200 | 6.6–13.0 | |

The GPU's own time stays at about 2–3 ms. On the Mac (M2 Pro at 120 Hz, 1920 × 1080) the montage's record went from
19 to 11 ms and its frame gap p50 from 21.5 to 13.1 ms.

The Town Fair's builder headless (`route_plan --codec`, 688–700 s, M2 Pro, two rounds back to back at loads 10 to 11,
2026-12-10): the build went from 7.8 and 9.4 ms a frame to 6.4 and 7.2 and the encode from 2.9 and 3.1 to 1.0 with
the shared palette rows and products, the skin once records, the marked skin sources and the caster memos kept on
the shadow sets.

Ep104's forest cave (413–425 s) and chasm (270–280 s) headless the same way (two rounds back to back at loads 4 to
12, 2026-12-10): the cave's build went from 4.4 and 4.2 ms a frame to 3.6 and 3.9 with the particle fill in the
vertex layout, and the chasm's encode from 3.1 and 2.9 ms to 1.5 with the steady checks renewed through kept
dispatches.

### S1's GPU passes

S1's frame is held by the GPU on the M2 Pro. Each pass's GPU time comes from a Metal System Trace attached to a
real-time run, with its encoders labelled from the runner's pass log (2026-12-15,
`$MCSM_DATA/evidence/macgpu/scripts`). `trace.sh` runs the player with `PRISMARINE_RENDER_PASS_LOG` and attaches
`xctrace` for 5 s. `modal.py` labels the encoders of the most common frame, with a pulled pass's culling dispatch in
the compute encoder before it. `table.py` puts runs side by side. The Witherstorm escape (route `origperf-wither`,
765–775 s) at 3024 × 1890, the 3D view of the 14-inch display's full screen below its notch, `--pace=display`, frame
GPU time as the union of its encoders, p50 and p90 in ms:

| Pass | main | equal main | and the occlusion's early exit |
|---|---|---|---|
| Frame | 21.8 / 25.9 | 20.2 / 24.4 | 17.2 / 19.5 |
| occlusion | 10.4 / 12.9 | 9.1 / 13.0 | 5.3 / 7.3 |
| main | 6.4 / 7.9 | 5.0 / 6.3 | 5.1 / 5.9 |
| shadow_maps | 1.45 / 1.74 | 1.50 / 1.87 | 1.56 / 1.99 |
| occlusion_filter_h and _v | 1.70 / 2.28 | 1.75 / 2.38 | 1.78 / 2.42 |
| post (resolve, glow, depth of field, post colour, SMAA), p50 | 4.1 | 4.0 | 4.0 |

The occlusion pass without its caster loop (the map count at 0) took 1.5 ms and its depth draws alone 0.83 ms: the
loop over the maps was 8.7 ms of the 10.2. The post passes cost 0.2 to 0.4 ms each at this size, 13 of them over the
full view. Clearing their targets in place of loading them changed none of them. Ep102's courtyard (route
`ep102-court`, 15–20 s) on main: 15.4 ms (p90 17.2), the occlusion pass 6.9, the main pass 4.1, the shadow maps 0.9,
the filters 1.5, the post passes 3.2.

On the RTX 4060 Ti (Vulkan, a headless GNOME Shell at 3840 × 2160, the window full screen, `--pace=display`, loads 1.3
to 2.3, two rounds, `MCSM_GPU_PARTS` with S1's passes, `$MCSM_DATA/evidence/macgpu/rtx/`) the frame's GPU time in ms,
p50 / p90 / p99:

| Window | main | equal main and early exit | and the gathers |
|---|---|---|---|
| Witherstorm escape, 750–805 s | 9.73 / 12.85 / 19.95, 9.28 / 12.65 / 18.01 | 6.83 / 10.65 / 21.02 | 6.58 / 9.68 / 13.29, 6.54 / 9.57 / 13.63 |
| Courtyard, 2–21 s | 6.35 / 8.29 / 10.07, 6.13 / 7.92 / 8.93 | 5.01 / 5.89 / 6.38 | 4.97 / 6.04 / 6.12, 4.96 / 6.03 / 6.14 |

In the escape the occlusion pass with its filters went from 3.2–3.8 ms p50 (7.8 p90) to 2.3 (4.9–6.3) and the main
pass with the glow mask and the resolve from 2.5–2.6 (4.8–5.8) to 1.2 (2.9–3.7). The escape's shots from 760 s draw
1,500 to 3,000 draws and up to 56 caster maps (an atlas of 8 × 7 tiles); their frames take 6.5 to 7.7 ms at the
median, the occlusion pass 2 to 3 of it. Its slowest frames are one part of 6 to 27 ms, the start, the shadow maps,
SMAA's edges or the depth of field's prepare, beside parts of their usual size: no pass's work explains them.

`MCSM_GPU_PARTS` times a part from the completion of one command buffer to the next as the UI isolate sees them. On
Metal the completions reach the isolate late and in bunches: most parts read 0 and one part a frame takes the frame's
time, so the parts do not rank the passes there. On Vulkan a part's time moves into the parts after it at times (the
base's main pass read 0.12 ms and the glow mask after it 2.2 ms): a group of neighbouring parts is the reliable figure
(`$MCSM_DATA/evidence/macgpu/rtx/scripts/mg-groups.py`). Nsight Systems' Vulkan trace hung the player at its start.

The branch's captures on the RTX are byte-identical with main's: D1's 24 times of the treehouse (from game7's
`ep101_male`), five of the courtyard and five of the escape at 1920 × 1080 (`mg-caps.sh`, `mg-capcmp.sh`). On the Mac
D1 and the captures of the courtyard and the escape were byte-identical with the equal main pass and the cleared
targets.

The occlusion pass's cells (look.md "Passes") on the same setup, loads 2.1 to 5.6, two rounds against the gathers'
build in alternating order (`$MCSM_DATA/evidence/occtiles/`), the frame's GPU time and the group of the occlusion pass
with its filters in ms, p50 / p90 / p99:

| Window | the gathers | the cells |
|---|---|---|
| Escape, frame | 6.72 / 10.92 / 15.39, 6.63 / 10.46 / 14.91 | 5.07 / 9.37 / 13.77, 5.10 / 9.19 / 12.73 |
| Escape, occlusion and filters | 2.29 / 4.06 / 10.51, 2.27 / 5.17 / 10.07 | 1.17 / 1.51 / 7.85, 1.19 / 1.53 / 6.37 |
| Courtyard, frame | 4.97 / 5.95 / 7.99, 4.90 / 6.08 / 8.25 | 4.36 / 5.53 / 5.63, 4.33 / 5.53 / 14.92 |
| Courtyard, occlusion and filters | 1.79 / 2.37 / 2.89, 1.51 / 2.15 / 3.68 | 1.17 / 1.87 / 2.28, 1.16 / 1.48 / 3.93 |

Two builds of the gathers split the escape's caster loop in one run each. Without the loop the group took 0.99 / 1.41 /
5.20, and with the loop's reach tests but no map's taps 2.11 / 3.68 / 11.32. The walk over all maps was most of the loop
at the median, the taps of the maps that a pixel lies in the rest at p90. With the cells the group is 0.2 ms over the
pass without its loop. The courtyard's frames stayed under 7.5 ms at p99 with the cells in three runs of four, an
earlier round included. The fourth has 17 frames of 12 to 16 ms in 0.3 s at 5.7 s, every part slower at once. The
escape's frames over 9 ms are single parts of 7 to 13 ms, mostly SMAA's edges, the depth of field's prepare,
FX_PostColor and the glow's composite, passes of 0.2 to 0.4 ms in the other frames. D1's 24 captures and those of the
courtyard and the escape are byte-identical with the gathers' build.

A timestamp layer's GPU times on the RTX (`$MCSM_DATA/evidence/uigpu`) gave skin once 7.5 to 11.3 ms in place of 0.1 ms
in every third frame of the escape from about 788 s, in 4 of 9 runs on main. At 787.9 s skin once's output, the plan
buffer `skin:once`, is made again at a larger size for a new place. Main's runner makes the three copies of a plan
buffer in host-visible memory. In the slow runs one of the three new copies fell outside the card's small window of
host-visible device memory into system memory. The dispatch then wrote the skinned vertices across the bus in the
frames of that copy. With prismarine `s1tails` the runner makes a plan buffer without initial bytes in device-private
memory. Three runs of the escape with the change gave skin once 0.10 / 0.12 ms at p90 and p99 and at most 1.7 ms. The frame's
GPU time at 786 to 806 s was 4.97 / 8.81 / 10.78 and 4.95 / 9.47 / 10.87 ms at p50 / p90 / p99, against 5.66 / 15.53 /
16.57 in a slow run of main and 4.94 to 5.13 / 9.33 to 10.01 / 10.69 to 10.93 in its other runs. The captures of D1,
Beacon Town, the courtyard, the escape and the Town Fair with their events and audio are main's byte for byte on the
RTX under Vulkan (`sb2-caps.sh`, `sb2-capcmp.sh`).

### The sim's chore engine

The headless sim before and after the chore engine's kept lookups, sampler pools and layer clears (`route_bench`
release bundles, M2 Pro, two rounds back to back at loads 3 to 10, 2026-12-10, p50 / p90 in ms). Ep103's lab (route
`ep103-A`, 2619–2700 s) holds some sixty Endermen, each with two look-ats on its head. Ep202's damaged Beacon Town
(play-test route of 2026-11-29, 110–150 s) and Ep204's Fred Town (play-test route of 2026-11-21, 1595–1640 s) are
crowds.

| Scene | `g.chores` before | after | `g.movers` before | after | `game.total` before | after |
|---|---|---|---|---|---|---|
| Ep103 lab | 0.39 / 0.42 | 0.34 / 0.37 | 2.19 / 2.28 | 1.99 / 2.08 | 3.24 / 3.50 | 2.99 / 3.25 |
| Ep202 damaged town | 0.35 / 0.37 | 0.31 / 0.33 | 0.73 / 0.85 | 0.68 / 0.80 | 1.97 / 2.16 | 1.88 / 2.07 |
| Ep204 Fred Town | 0.32 / 0.36 | 0.28 / 0.32 | 0.70 / 0.79 | 0.67 / 0.77 | 2.76 / 3.10 | 2.71 / 3.09 |

The poses pass is the lab's `g.movers`. CPU profiles on the workstation (`perf` over AOT `route_bench`) rank what
remains. In the lab the joint mixes of `JointFrame` take about 40 % of the poses pass, the clip samples 14 % and the
look-at input 10 %, most of it two joint chains to each head, one under the absolute pose and one under the pose.
In Fred Town the clip samples take about a quarter of the poses pass. Their cost does not follow their arithmetic,
since the shortcut for tracks with one key, a quarter of the samples, left their share where it was.

### The sim's movers phase in Sky City

The movers phase is the skeleton poses more than `Mover::UpdateAll`
([design](../superpowers/specs/2026-12-15-sim-movers-design.md), `$MCSM_DATA/evidence/movers`). In Ep105's Sky City
town (route `ep105-A`, 2374–2417 s) an AOT `route_bench` sampled with macOS `sample` gives the poses pass 61 % of the
tick, the values pass 20 %, the Lua 8 % and `AgentWorld.update` under 2 %. The poses pass samples about 7,800 clip
joints a frame for 58 skeletons, 2,900 of them for the look-at axis chores of the characters' eyes chores. Only about
a tenth of the samples keep their inputs from one frame to the next. Sky City's 66 look-ats a frame have 66
targets. The arithmetic of the mixes stays. The bindings' pose plans take out the walk's record casts and mask
lookups. The Mover computes in kept values. Headless `route_bench` on the M2 Pro through the measure lock, base
36bca03f1 against the branch, two rounds back to back at loads of 9 to 10 (the first branch run in Sky City at 32),
p50 / p95 / p99 in ms:

| Window | `g.movers` base | branch | `game.total` base | branch |
|---|---|---|---|---|
| Sky City | 2.16 / 2.96 / 3.66, 2.05 / 2.99 / 3.68 | 1.77 / 2.12 / 2.45, 2.07 / 2.74 / 3.26 | 3.35 / 4.87 / 6.03, 3.17 / 5.30 / 12.05 | 2.85 / 3.71 / 4.78, 3.36 / 4.62 / 5.65 |
| Witherstorm escape (757–800 s) | 1.49 / 1.97 / 2.40, 1.48 / 2.01 / 2.52 | 1.25 / 1.69 / 1.88, 1.30 / 1.76 / 3.15 | 2.54 / 3.77 / 6.62, 2.54 / 3.84 / 5.66 | 2.20 / 3.24 / 5.25, 2.37 / 3.87 / 6.71 |

`Mover::UpdateAll` fell from 17.2 KB a frame to the meter's floor in Sky City (`alloc_run --phases` with the phase
split), the sim's median from 157 to 140 KB. The fingerprints of Sky City, the escape, Ep201's Beacon Town and Ep204's
Fred Town and D1's fingerprint are the base's.

### Dense ids

The first two steps of the [integer ids](../superpowers/specs/2026-12-10-integer-ids-design.md) design, the agent keys
and the agent slots, against main f726c5136: headless `route_bench` on the M2 Pro through the measure lock, two rounds
back to back at loads of 2.5 to 18 (2026-12-11, `$MCSM_DATA/evidence/ids/simab-mac-r4.txt`), `game.total` p50 / p90
in ms.

| Scene | main | agent keys | agent slots |
|---|---|---|---|
| Ep202 damaged town (play-test route of 2026-11-29, 400–440 s) | 1.10 / 1.30, 1.11 / 1.33 | 1.05 / 1.23, 1.07 / 1.27 | 0.94 / 1.12, 0.96 / 1.18 |
| Ep204 cliffs (play-test route of 2026-11-21, 790–830 s) | 3.64 / 3.89, 3.97 / 4.16 | 3.63 / 4.00, 3.94 / 4.11 | 3.63 / 3.91, 3.93 / 4.10 |

The same pairs on the RTX workstation at loads of 2.3 to 5.6 (`simab-ws.txt`) agree on the damaged town and stay within
their noise in the cliffs, the tower office and Ep104's chasm.

The key marks of steps 3 and 4 take the builder's rereads of an agent's keys out of the frames in which a chore keys
values that no draw reads. Headless `route_plan --codec --native` builds on the M2 Pro through the measure lock, two
rounds back to back at loads of 2.9 to 8.2 (2026-12-11, `bpairs-k2-mac.txt`), ms a frame, main 5078b18ae against the
marks:

| Scene | main | key marks |
|---|---|---|
| Ep205 tower office (1600–1612 s) | 3.35, 3.42 | 3.17, 3.00 |
| Ep202 damaged town (405–417 s) | 2.35, 2.33 | 2.28, 2.31 |

The same pairs on the RTX workstation, main da72fe445 against steps 3 to 5 beside three replica checks at loads of 4.8
to 5.9 (`bpairs-ws-k3.txt`), stay within their noise: the tower office 8.03 and 8.32 against 8.61 and 8.19, the
damaged town 3.98 and 4.09 against 3.51 and 4.14.

Step 5 (the scenes' places and the bindings' clips) leaves the sim's `game.total` within its noise in headless
`route_bench` pairs as above at loads of 2.5 to 7.2, main da72fe445 against steps 3 to 5 (`simab-k3-mac.txt`): the
damaged town 0.96 / 1.18 and 0.97 / 1.16 against 0.97 / 1.14 and 0.96 / 1.15, the cliffs 3.62 / 4.25 and 3.62 / 3.94
against 3.63 / 3.96 and 3.62 / 4.12.

Steps 8 and 9 (the runner and the frame roles) were profiled first, with perf profiles of 10 s on the RTX
workstation, main acad70bf7 on prismarine10 with kept draws (2026-12-11, `$MCSM_DATA/evidence/ids-runner`,
`scripts/idfinal.py` and `scripts/idrun.py`). The record columns are shares of the samples of the runner's record on
the UI thread, the build columns shares of the build isolate. Lookups are the samples whose leaf is a map, set or hash
frame of the library.

| Scene | record p50 / p90 ms | shader names and roles in the record | lookups of the pulled adds | `FrameRole.of`, build | lookups under the writer's roles, build | pulled program loads, of the runner |
|---|---|---|---|---|---|---|
| Ep101 Town Fair (692–712 s) | 4.1 / 8.0 | 1.5 % | 5.3 % | 1.4 % | 2.5 % | 6.9 % |
| Ep104 chasm (265–277 s) | 3.7 / 6.6 | 0.4 % | 5.9 % | 1.1 % | 1.9 % | 4.7 % |
| Ep204 cliffs (808–820 s) | 7.5 / 11.0 | 1.0 % | 2.4 % | 0.8 % | 1.1 % | 5.6 % |
| Ep204 Fred Town (1608–1620 s) | 5.9 / 10.4 | 1.2 % | 2.8 % | 0.4 % | 1.6 % | 4.8 % |

The pulled adds look up blocks by bytes object, which a role id would not remove. Most lookups under the writer's roles
are by bytes object too. Step 8 is therefore not built. The pulled program loads walked every draw of a pass whose rows
changed in each frame, outside the record's stopwatch. Step 9 marks a draw with the pulled set whose programs a run
loaded for it. The walk skips marked draws. Profiles of main c1fd365a3 against the step, one or two rounds a scene at
loads of 4.5 to 15, the loads' samples in ms a second of the UI thread (`ws/profiles.txt`):

| Scene | main | step 9 |
|---|---|---|
| Town Fair | 9.5, 8.1 | 0.9 |
| chasm (265–300 s) | 9.1 | 3.5 |
| cliffs | 9.9, 6.3 | 1.1, 1.3 |
| Fred Town | 6.9, 7.5 | 1.0, 0.8 |

The record and build ms stay within their noise. On the M2 Pro through the measure lock (`mac/macab*.txt`), record and
build p50 / p90 in ms, main against the step, round by round at loads of 4.3 to 19:

| Scene | record, main | record, step 9 | build, main | build, step 9 |
|---|---|---|---|---|
| Town Fair | 2.1 / 4.0, 2.4 / 5.1 | 2.1 / 4.4, 2.0 / 2.9 | 3.6 / 6.8, 3.7 / 7.2 | 3.6 / 7.5, 3.1 / 5.0 |
| chasm | 1.9 / 3.6, 1.9 / 3.7 | 2.1 / 4.0, 1.9 / 3.6 | 4.7 / 9.3, 4.5 / 8.8 | 5.0 / 9.8, 4.3 / 7.9 |
| cliffs | 4.4 / 6.2, 4.4 / 6.4, 4.6 / 6.4 | 4.8 / 6.1, 4.4 / 6.2, 4.5 / 6.2 | 5.2 / 8.0, 5.0 / 8.1, 5.9 / 7.9 | 5.9 / 7.9, 5.8 / 8.0, 5.8 / 8.2 |
| Fred Town | 3.6 / 4.9, 3.6 / 5.2, 3.6 / 5.2, 3.7 / 5.8, 3.8 / 5.8 | 3.8 / 5.5, 3.5 / 5.5, 3.6 / 5.5, 3.6 / 5.4, 3.8 / 5.3 | 5.3 / 7.3, 5.1 / 7.6, 5.0 / 6.9, 5.0 / 8.5, 5.0 / 8.4 | 5.2 / 7.9, 4.8 / 8.0, 5.3 / 7.4, 5.4 / 7.5, 5.4 / 7.6 |

On the RTX the pairs ran beside other jobs of the workstation at loads of 1.3 to 23 (`ws/ab.txt`). The one round at
loads under 4 gave record p50 / p90 of 3.5 / 6.2 against 2.5 / 5.7 at the Town Fair, 3.2 / 5.5 against 3.0 / 5.6 at
the chasm and 7.0 / 10.1 against 7.1 / 10.4 at the cliffs. The other rounds moved by up to 40 % in either direction
with the load. D1 is the reference byte for byte on the M2 Pro. The captures of the four scenes on the M2 Pro and of
D1, the chasm and cave, the Town Fair, the cliffs and Fred Town on the RTX are main's byte for byte. The check mode of
the kept draws found no record that differs in the four scenes on the RTX and at the Town Fair and the cliffs on the
M2 Pro.

### The sim's frame store

Step 5 of the [ECS frame store](../superpowers/specs/2026-12-16-ecs-frame-store-step5-plan.md), the store written by
the sim's systems in place, against main 422675c85, which holds step 4: the release player on the RTX workstation with
`--pace=display`, two rounds back to back (2026-12-16, `$MCSM_DATA/evidence/ecs5/`), p50 / p90 / p99 in ms. Other
agents' runs under the timing lock fell between the two runs of some pairs.

Beacon Town's free walk (route ep201-owner, 435–490 s), at loads of 2.8 to 8.9 at the starts:

| Measure | main, round 1 | branch, round 1 | main, round 2 | branch, round 2 |
|---|---|---|---|---|
| The sim's extraction (`sim.extract`) | 1.64 / 2.35 / 3.06 | 0.40 / 0.53 / 0.63 | 1.64 / 2.09 / 2.39 | 0.49 / 0.61 / 0.79 |
| The sim's tick (`sim.tick`) | 5.57 / 7.57 / 9.80 | 4.66 / 5.68 / 7.09 | 5.74 / 6.81 / 8.19 | 5.44 / 6.74 / 8.09 |
| The build's CPU (`render.buildCpu`) | 5.06 / 7.42 / 11.43 | 4.19 / 5.85 / 11.41 | 5.39 / 7.03 / 10.60 | 4.82 / 6.93 / 12.75 |
| The UI's record (`render.record`) | 3.18 / 4.90 / 8.44 | 2.84 / 3.95 / 8.86 | 3.32 / 4.61 / 7.79 | 3.08 / 4.62 / 9.21 |
| The frame gap (`gap`) | 8.34 / 15.62 / 19.98 | 8.33 / 9.83 / 15.27 | 8.36 / 15.16 / 19.43 | 8.34 / 12.74 / 16.78 |

Fred Town (the play-test route of 2026-11-21, 1602–1620 s), at loads of 1.3 to 3.5 at the starts:

| Measure | main, round 1 | branch, round 1 | main, round 2 | branch, round 2 |
|---|---|---|---|---|
| The sim's extraction (`sim.extract`) | 1.29 / 1.62 / 1.95 | 0.35 / 0.45 / 0.54 | 0.89 / 1.20 / 1.75 | 0.28 / 0.36 / 0.45 |
| The sim's tick (`sim.tick`) | 4.96 / 5.87 / 7.23 | 4.43 / 5.25 / 7.46 | 3.45 / 4.33 / 6.57 | 3.48 / 4.33 / 6.14 |
| The build's CPU (`render.buildCpu`) | 5.95 / 8.22 / 13.21 | 5.24 / 6.45 / 10.61 | 4.51 / 5.74 / 10.38 | 4.65 / 5.76 / 10.34 |
| The UI's record (`render.record`) | 3.89 / 5.57 / 9.67 | 3.56 / 4.64 / 8.55 | 3.14 / 4.07 / 8.36 | 3.12 / 4.02 / 7.70 |
| The frame gap (`gap`) | 8.83 / 16.66 / 24.99 | 8.34 / 15.36 / 21.23 | 8.34 / 13.81 / 18.84 | 8.34 / 13.71 / 20.27 |

The extraction falls by 0.6 to 1.2 ms at the median and by 0.8 to 1.8 ms at p90. The tick, the build and the record
stay within the rounds' noise. Fred Town's second round, the one at the lowest load, has them equal.

The extraction is the store's write. In a perf profile of the release player in Beacon Town (`perf record` at 999 Hz
with the Dart symbols) it fell from 23.5 % to 8.4 % of the sim's samples. On main the worlds of the attached agents
(`AgentWorld.worldInto` with its name lookups, 7.5 %) and the copy of both poses into the pool one float at a time
(6.2 %) were most of it. In Ep105's Sky City (route ep105-A from 2380 s) the extraction fell from 14.9 % to 10.6 % of
the sim's samples with the parents still read at each move of the world's attachment version (3.9 %), which the noted
attachments then took out.

A plan that takes long holds every slot that the sim publishes meanwhile, as the build isolate keeps the slot of each
snapshot until it applies it. The store now recovers from such a hold. A frame without a free slot keeps what it noted
and writes no frame whole after it. A reader marks by version across a missing slot. The build knows the changes of 128
snapshots. Before, S1's Witherstorm escape through the courtyard switch (route origperf-wither from 745 s) stayed
at about 10 plans in 6 s of 120 to 220 ms each after the switch in 2 of 5 runs of main. Ep105's Sky City (route
ep105-A to 2417 s) did so in both runs of the branch before the fix, with 1,196 and 1,233 of 1,353 frames without a free
slot. With the fix Sky City wrote all but 72 frames at a build of 4.3 to 6.9 ms at the median by 6 s of game time. The
escape recovered in 3 of 3 runs with 91 to 97 of 1,749 frames without a free slot and 126 to 148 plans in each 6 s
after the switch at 7.2 to 11.0 ms at the median, as main's runs that recover.

`alloc_check`'s KB a frame, main against the branch with the recovery: the Witherstorm escape sim 108.6 and 109.8,
build 406.1 and 407.0, UI 49.1 and 49.1, Beacon Town sim 105.7 and 105.5, build 130.0 and 130.0, UI 11.5 and 11.5.
Main gave the same numbers in two runs. `alloc_run --parts` over the escape's window gave the sim of area 1 alone 0.06
MB less in all than main's and a median of 76.0 KB a frame against 76.3. The courtyard's and Fred Town's windows fail
on both trees in the agents' data copy, as before. Plans by digest over Beacon Town, Fred Town and the courtyard,
captures of D1, Beacon Town, Fred Town and the courtyard with the sim on its isolate (frames, events and audio) and
`route_bench` fingerprints with a mirror of the three routes and of route ep105-A from its start to Sky City at 2417 s
are main's.

### The build's parts by scene

Perf samples of the release player with split symbols at 999 Hz over 20 s of each window on the workstation's RTX 4060
Ti under Linux at 3840 × 2160 rank the build isolate's work on main 422675c85 (`worst/scripts/bc-prof.sh`,
`dartprof.py`, runs `bcp-m*` and `e5prof-m-bt`). The table gives the build's CPU time at the median/90th/99th
percentile in ms and the largest parts as shares of the build isolate's samples.

| Window | Build | Parts |
|---|---|---|
| Ep201's Beacon Town (445–465 s) | 4.7/6.3/10.4 | rig shadows 16 % (the rigs' volumes 9.7, most of it the posed joints), the gather 15 % (the changed agents' visits 13), the cascades 14 % (the scene box and caster groups 5.5, the skinned casters' draws 4.6), the main pass 10 %, the G-buffer 10 %, the plan writer 6 %, the particles 6 % (the frame source's walk 3.4 of it), the batched skinning 5 % |
| Ep204's Fred Town (1,603–1,620 s) | 6.5/9.0/14.3 | the local lights' passes 20 % (their kept draws 6.4, the face tests 5.3), the particles' draws 14 % (their vertices' fill 12), rig shadows 13 %, the particles' step 9 %, the gather 8 %, the plan writer 7 % |
| Ep102's Witherstorm escape (752–772 s) | 8.4/15.3/24.8 | the agents' draws 43 % (the posed boxes of agents out of the view 10, JointInfo 8, the sets' blocks 5), the plan writer 13 % (the role blocks 10, the native copies of rewritten blocks and their frees 8), the shadow passes 11 %, the particles 7 %, the frame source's walk 4 % |
| Ep102's courtyard (3–21 s) | 6.7/10.6/15.4 | the agents' draws 41 % (JointInfo 8, the posed boxes 7, the cast groups 4), the particles 12 %, the plan writer 9 %, the shadow passes 9 %, the frame source's walk 7 % (of every agent 4.5), the snapshot's apply 7 % |

Some parts follow the changes. In Beacon Town 44 rigs are asked for each frame. Their 42 volumes are posed again
and 2 rigs draw. The gather visits about 59 agents of each kind. Other parts follow the view or the scene. About 900 kept
draws are checked each frame (343 skinned cascade casters, 218 main pass draws, 189 G-buffer draws, 129 local shadow
draws and 38 rig shadow draws). The scene box, the lights and the particles walk every one of the 1,033 agents.

The pass rows of Beacon Town took the path that makes the rows of every agent run again in 43 % of their asks
(`route_plan --replica` counts). The frame-wide inputs failed in a third of the frames. A rig member that left
kept the rig shadows' map one entry longer, which made every frame after it compare unequal by its length. With the fix
and the cuts of the change-driven gather, the kept draws' slots and the new-agent check, the asks of every run fall
from 3,066 to 657 over the same 2,171 frames.

The release players of main and the branch back to back on the RTX (`worst/bc-rounds.txt`, `--pace=display`), ms
at the median/90th/99th percentile:

| Window, round, loads | Build, main | Build, branch | Record, main | Record, branch | Gap, main | Gap, branch |
|---|---|---|---|---|---|---|
| Beacon Town (435–490 s), 1, 4–6 | 4.17/5.58/9.40 | 3.76/5.11/9.01 | 2.76/3.63/6.71 | 2.88/3.83/7.17 | 8.33/9.64/16.65 | 8.33/9.38/18.05 |
| Beacon Town, 2, 2–5 | 3.67/4.57/7.82 | 3.16/4.08/5.40 | 2.43/3.10/5.91 | 2.42/3.10/5.60 | 8.33/8.37/13.98 | 8.33/8.35/13.00 |
| Escape (752–800 s), 1, 2 | 7.03/9.60/16.24 | 6.58/11.29/17.46 | 2.80/5.29/12.21 | 2.80/5.28/12.21 | 8.34/11.96/23.52 | 8.33/11.22/24.11 |
| Escape, 2, 2 | 6.45/11.59/15.98 | 6.33/11.43/15.47 | 3.12/5.87/11.60 | 3.08/5.63/11.92 | 8.34/11.32/21.95 | 8.34/11.09/20.90 |

The 99th percentile of every frame holds the frames that summed two builds. Over the frames of one plan the escape's
build went from 6.98/9.12/13.17 to 6.43/8.67/12.97 ms in the first round and from 6.10/8.23/12.43 to 5.92/7.97/13.78
in the second. None of these escape runs fell into the state of the sim store without free slots below (71 to 206
frames without one).

In Beacon Town's first round the gather went from 0.72 to 0.48 ms, the G-buffer from 0.49 to 0.30, the main pass from
0.46 to 0.34 and the new-agent check from 0.04 to 0. The local lights with the rig shadows and the cascades stay at
1.0 and 0.6 ms. `alloc_check` gives the build 406 KB a frame in the escape and 130 KB in Beacon Town on both trees.
The plans by digest at 30 times of each window, over a replica, are main's in Beacon Town, Fred Town, the escape and
the courtyard. With `MCSM_CHANGE_CHECK=1` the rows and gathers of Beacon Town and Fred Town compare 4,657 and 2,492
times with none that differs. The captures of D1, Beacon Town, Fred Town, the courtyard and the escape with their
events and audio are main's byte for byte on the RTX under Vulkan.

S1's escape played on from 745 s falls in two of five runs into a state that holds for the rest of the window.
After the switch to the courtyard at 756.75 s, whose first plan takes 643 ms, the sim's store writes 923 and 1,241
of 1,749 frames without a free slot (80 to 101 in the other runs) and writes every entity whole after each of them.
The build then takes 60 to 150 ms a frame at the median, 71 % of it in the byte stores and fills of skin once's
joint table. The runs of 975d16128 show it as well.

### S1's build

Perf samples of the release player with split symbols at 999 Hz over 20 s of each window on the workstation's RTX 4060
Ti under Linux at 3840 × 2160 rank the build isolate's work on main 24b1fadc2 (`worst/scripts/sb2-prof.sh`,
`s1b-tree.sh` for the call tree, runs `sb2p-m-*`). The table gives the build's CPU time at the median/90th/99th
percentile in ms over every frame and over the frames of one plan. The parts are the largest shares of the build
isolate's samples. The escape's window holds the first plan of the switch to the courtyard at 756.75 s, a build of
about 640 ms.

| Window | Build | One plan | Parts |
|---|---|---|---|
| Ep102's Witherstorm escape (752–772 s) | 4.73/9.55/12.75 | 4.62/6.81/9.28 | the agents' draws 45 % (the kept draws 18.6: their MaterialParams written whole again 7.2, JointInfo 4.3, the caster boxes 2.5; the posed boxes of agents out of the view 7.3; the lighting solve 2.9), the plan writer 12 % (the roles 9.4: the native copies of rewritten blocks 3.4, the lookups of the roles' ids 3.7), the shadow passes 11 %, the particles 8.7 % (their fill 2.6, the emitters' worlds by name 1.8), the frame source's walk 5 %, the steady marks 3.4 % |
| Ep102's courtyard (3–21 s) | 5.61/7.34/12.64 | 5.48/6.78/8.66 | the agents' draws 35 % (the kept draws 13.9, the posed boxes 5.5), the particles 14 % (their fill 4.2, the emitters' worlds 3.2), the shadow passes 10.4 %, the frame source's walk 9.2 %, the plan writer 9 %, the looks' versions 3.7 % (the agents' entries by name 1.4) |
| Ep101's Town Fair (686–706 s) | 3.84/7.33/10.87 | 3.74/5.60/7.35 | the agents' draws 39 % (the kept draws 18.5: their MaterialParams written whole again 6.1, JointInfo 4.6, the caster boxes 3.7; the posed boxes 5.5; the lighting solve 2.5), the shadow passes 17.7 % (the passes' draws 5.0, the caster draws 3.4), the plan writer 12 % (the roles 7.8, the pass rows 2.5), the particles 5.9 % (their fill 3.0), the steady marks 2.9 % |

The cuts, each against the work that it removes:

- A kept set that receives a shadow, whose constants and lighting hold last frame's bits, puts back only its four
  shadow members before the shadow pass. The frame's end compares only their eight words. The set's MaterialParams
  were written whole in every frame, its 88 words kept and compared, about 800 sets a frame in the escape. The shadow
  pass marks a receiving set's block changed once for its four members.
- The plan writer finds the ids of a role's block and bytes through one slot of the role (prismarine `ce3925e`). Each
  role looked up its block's role, its block's id and its bytes' id, about 1,100 roles a frame in the escape. The
  messages are the same.
- The particle emitters take each emitter's answer of alive from the step of the frame that the host applied and keep
  its Runtime: Visible while its property version holds. Each frame asked every emitter of the episode twice whether
  its agent lived and read the key of every emitter that drew.
- The frame source keeps the property set of each agent that a scene's look reads while the slice resolves names the
  same. Each look's version found the agent's entry in the scene and its set by name again in every frame.
- The JointInfo states of the agent asked for last are found again without a lookup by its name. The cast test walks
  a light's groups without a tear-off.

Two profiles of the escape from 760 s, past the switch (`sb2p760-*`), first of the branch without the emitters'
visibility, the shadow marks and the joint states and then of main, give the build isolate 6.1 ms of samples a plan on
the branch against 7.6 on main. The MaterialParams written whole went from 0.53 to 0.33 ms a plan, the steady marks from
0.29 to 0.16, the plan writer from 0.98 to 0.81, the looks' versions from 0.17 to 0.08 and the shadow passes from 0.95
to 0.76. The frame source's walk, which no cut touched, went from 0.49 to 0.36 ms with the state of the machine between
the runs.

Skin once copies a rig's binary chunk before it frees the file's native bytes, since `readGlb` gives the chunk as a
view of them.

A row of a profile sums the builds of every plan that arrived in its UI frame. In the escape on main (760–800 s) 119 of
1,132 UI frames held two plans, whose builds summed to 10.2 ms at the median against 4.7 ms for one plan. These are not
plans built twice: each plan is built once from its own frame of the sim, as one step asks it. None was dropped. The
frame after a frame of two plans shows the second plan's picture. The plan trace (`MCSM_FRAME_LOG`,
`worst/scripts/sb2-pairs.py`) splits the 127 pairs of plans that arrived in one UI frame over 752–800 s. In 86 of them
the second ask reached the build isolate before it sent the first plan. It then built the two back to back. In 39 the UI
frame was long and in 2 the UI read the first plan late. Over 760–800 s the build isolate made 112 plans a second in
5.5/8.0 ms each with its encode (median/90th percentile). It was busy for two thirds of the time. It started 28 % of its
builds within 0.6 ms of the last send. The 90th and 99th percentiles of every frame hold the sums. The frames of one
plan give the build's own time.

The release players of main and the branch back to back on the RTX (`worst/scripts/sb2-rounds.sh`, `sb2-table.py`,
`--pace=display`, runs `sb2-r-*`, `sb2-r3-*`), ms at the median/90th/99th percentile: the build over every frame of
the window, over the frames of one plan (in the escape from 760 s, past the switch), the record and the frame gap.
Other agents' runs took the lock between the runs of a pair at times. The third pair of the escape ran the branch
first.

| Window, round, loads main/branch | Build, main | Build, branch | One plan, main | One plan, branch | Record, main | Record, branch | Gap, main | Gap, branch |
|---|---|---|---|---|---|---|---|---|
| Escape (752–800 s), 1, 4.7–5.4/5.8–5.5 | 6.21/11.16/15.63 | 6.56/11.28/20.79 | 5.86/8.05/11.51 | 6.10/9.95/12.51 | 2.75/5.58/12.02 | 3.37/6.53/14.69 | 8.34/10.97/20.10 | 8.55/16.38/39.52 |
| Escape, 2, 1.9–2.2/1.1–1.4 | 4.77/9.35/13.08 | 4.64/9.62/13.43 | 4.78/7.04/10.29 | 4.64/6.87/9.43 | 1.93/5.13/10.94 | 1.99/5.05/11.40 | 8.33/10.10/17.80 | 8.34/10.21/17.29 |
| Escape, 3, 1.1–1.5/2.2–1.8 | 4.59/9.52/12.51 | 4.48/9.23/12.86 | 4.59/6.68/9.45 | 4.48/6.53/9.50 | 1.98/5.11/11.31 | 1.92/4.84/10.81 | 8.33/10.21/18.58 | 8.33/9.95/20.73 |
| Courtyard (3–21 s), 1, 3.1/2.5–3.3 | 2.57/3.26/4.86 | 2.22/2.63/4.04 | 2.57/3.25/4.71 | 2.22/2.61/3.88 | 0.94/1.34/2.60 | 0.89/1.25/2.71 | 8.33/8.34/8.79 | 8.33/8.34/8.49 |
| Courtyard, 2, 3.7/6.6–6.1 | 2.25/2.84/4.30 | 2.06/2.61/4.28 | 2.24/2.82/4.12 | 2.06/2.60/4.19 | 0.91/1.25/2.37 | 0.89/1.25/2.25 | 8.33/8.34/8.67 | 8.33/8.34/8.38 |

The branch's run of the escape's first round held a burst of slow frames from 760 to 770 s on every stage, the sim's
tick at the 90th percentile 11.0 against 6.7 ms, which no change of the branch touches. In the second round, at like
loads with the sim's tick the same (4.6 ms at the mean), the escape's build of one plan went from 5.25 to 5.08 ms at the
mean. The courtyard's went from 2.69 to 2.31 and from 2.34 to 2.19 ms.In the third pair the escape's went from 5.02 to
4.87 ms. The cuts take 0.15 ms off the escape's build of one plan, 3 %, and 0.15 to 0.4 ms off the courtyard's, 6 to 14
%, within the spread of the rounds at the 90th and 99th percentiles. They are far from the 7 ms at the worst 1 % that
the escape needs for 120 pictures a second, which the parts below hold.

`alloc_check` gives the build 384.4 KB a frame in the escape against 393.8 on main and 130.1 against 129.9 in Beacon
Town, with the sim and the UI as on main. Its courtyard and Fred Town windows fail on both trees as before: the
courtyard's window starts in Ep102's recap scene and Fred Town's snapshot lacks a store bundle.

The plans by digest at 30 times of each window over a replica, through the codec and the native blocks, are main's in
the escape, the courtyard, the Town Fair and Beacon Town (`worst/scripts/sb2-dig2.sh`). The captures of D1, Beacon
Town, the courtyard, the escape and the Town Fair with their events and audio are main's byte for byte on the RTX under
Vulkan (`sb2-caps.sh`, `sb2-capcmp.sh`). The tests of mcsm_look, mcsm_game, mcsm_runtime and prismarine_frame pass.

The census of 2026-12-16 on 97ac91a11 found Ep106's mansion (route `ep106-A`, 3,745–3,790 s) at 25 plans a second
on the RTX. Each plan took 6 to 10 ms to build and 21 to 33 ms in the plan writer. Of 1,350 frames, 85 had a sim
tick over 15 ms. A run of that tree under perf and an off-CPU trace (`bpftrace` on the scheduler's switches,
`worst/scripts/s1t-trace.sh`, run `s1t-tr-m6-106`) repeats it. Skin once's joint table had a range for each place of
the frame and was rewritten in each frame. The writer copied it into a new malloc block in each plan: 67 % of the build
isolate's samples, half of them the kernel's faults on the new pages, with `free` another 11 %. The sim's long ticks
were time off the CPU in whatever phase ran (`sim.tick` 20 to 48 ms against `sim.tickCpu` 4 to 9 ms in `g.postUpdate`,
`g.apply`, `g.chores` and the others), in the same seconds as the build's own waits. The sim's own `mmap` waited twice
for 12 ms on the address space's lock there. Main's table with one range for each JointInfo block (1da3d2572) removes
it. Main ede314abe in the same window gives the tick 2.77 / 3.60 / 5.52 ms, the build of one plan 2.33 / 3.07 / 4.39,
the encode 0.24 / 0.35 / 0.97 and the frame gap 8.33 / 8.34 / 11.07 at p50 / p90 / p99 with 115 plans a second. Its
sim was 0.97 ms off the CPU at p99.

Two rounds of main against the branch with skin once's output in device memory, each pair back to back on the RTX
under one hold of the lock (`worst/scripts/s1t-final-lock.sh`, runs `s1t-r*`, the branch first in the second round),
p50 / p90 / p99 in ms, the build over the frames of one plan:

| Window, round, loads main / branch | Tick, main | Tick, branch | Build, main | Build, branch | Record, main | Record, branch | Gap, main | Gap, branch |
|---|---|---|---|---|---|---|---|---|
| Mansion (3,745–3,790 s), 1, 9.3–10.1 / 9.6–3.6 | 2.96/3.94/6.08 | 2.94/3.80/5.98 | 2.36/3.23/4.48 | 2.46/3.17/4.44 | 0.93/1.88/4.27 | 0.91/1.76/4.13 | 8.33/8.34/11.95 | 8.33/8.34/11.43 |
| Mansion, 2, 2.3–7.6 / 13.8–2.3 | 3.39/4.68/9.01 | 2.79/4.12/6.68 | 2.81/3.78/5.65 | 2.20/2.97/4.65 | 1.10/2.28/7.93 | 0.89/1.82/4.36 | 8.33/8.36/16.80 | 8.33/8.34/11.52 |
| Sky City (2,371–2,416 s), 1, 3.4–2.1 / 2.1–4.1 | 7.23/9.38/14.86 | 6.08/7.82/12.16 | 4.25/5.93/8.44 | 3.63/5.06/7.64 | 1.34/3.75/8.21 | 1.23/3.08/6.96 | 8.34/11.15/20.15 | 8.33/9.52/17.55 |
| Sky City, 2, 6.4–10.8 / 3.3–6.5 | 7.10/8.88/17.33 | 6.55/7.82/11.71 | 4.19/5.89/10.37 | 4.12/5.19/7.63 | 1.35/3.77/8.72 | 1.28/3.52/9.00 | 8.34/11.38/22.20 | 8.33/9.97/20.06 |

The branch changes no CPU work. The stages move with each run's load. Sky City's tick is its poses pass ("The
sim's movers phase in Sky City" above). Its builds over 7 ms come at other seconds in each run, with the sim's tick
slow in the same frames (10.2 against 6.7 ms in the first round's main). The agents' draws make most of those
builds.

On main the build of one plan stays under 7 ms at p99 in the census's other S1 windows that a run checked, except
where agents come into view. Ep105's 1,072–1,117 s gives 1.79 / 3.80 / 4.72 ms, with two builds over 7 ms, the first
plan after the start. Ep101's 2,856–2,901 s under perf gives 2.63 / 3.50 / 4.67 ms, with two builds over 7 ms. Ep106's 1,090–1,135 s under perf gives 3.62 / 4.98 / 8.93 ms. Its 29 builds over 7 ms come at the
window's start and at 1,105 to 1,108 s, as agents come into view: five new draws a frame, the agents' draws 4.0 against
1.8 ms a build, the shadow passes 2.3 against 0.8 and the kept draws 1.1 against 0.5. Some of them hold 1 to 2 ms of a
rig read and its JSON decoded in the frame by skin once's first draw of a primitive. The sim's tick doubles in the same
frames with clips loaded in the frame.

Left of S1's build, by the escape's and the courtyard's profiles:

- The posed boxes of animated agents out of the view (7.3 % of the escape's build, about 0.4 ms). The port tests the
  posed box where the exe tests the unposed one. A cheaper test that gives the same answer needs a bound of the posed
  box without the pose, which the joints do not give.
- The frame source's walk of every agent (5 % of the escape, 9 % of the courtyard, 0.3 to 0.5 ms): the world's location
  version moves in every frame there. The Town Fair walks its changed agents alone (1.4 %). The names that step 5 of the
  ECS frame store gives for a changed attachment would narrow the walk to those agents.
- The MaterialParams of the sets whose lighting moved are written whole and their 88 words compared (5.3 % of the
  escape's build on the branch, about 0.3 ms): the disco lamps' Light Intensity moves the lighting of the courtyard's
  agents in most frames. A write of the lighting members alone with a compare of their words would take off a third to a
  half of it.
- The emitters' worlds by name (1.8 % of the escape, 3.2 % of the courtyard, about 0.1 to 0.2 ms): the store's
  entities hold their placement, which a reader of the emitters' entities could take.
- The plan writer's walk of about 1,100 roles and the native copies of about 200 rewritten blocks a frame (about 0.3 ms
  in the escape): a role table kept on both sides of the codec, with only the roles whose bytes changed sent, would
  remove the walk. The builder then would keep its role map from frame to frame.
- The water's and the lava's texture swaps (`fx_waterStill01 - Texture` in every other frame of the escape): the look
  of the agent is read again and its sets, constants and draws are made anew, about 2 to 3 % of the build. The UI's
  record then walks the passes of the new draws. A texture bound by role in prismarine and a look kept by its texture
  epoch would keep them.
- The JointInfo bytes of posed agents (4.3 %) and the lighting solve of moved objects (2.9 %) follow the poses and the
  moves.
- The build allocates 384 KB a frame in the escape. A trace of the allocations of `alloc_run` under JIT
  (`worst/scripts/sb2-trace.sh`, counts of objects and not bytes) ranks the lighting solve of moved objects
  (`lightObject`: its candidate lists, vectors and closures), the lights' placement in each frame (a quaternion and
  three vectors a light), the post passes' maps and lists, the particles' fill and the LightEnv constants. Bytes by
  site need the profile engine.

### Memory

- The steady memory's cuts of 2026-12-12 (`$MCSM_DATA/evidence/mem46`, `scripts/` and `scripts/ws/`), main against the
  branch with every cut, release builds with `--diagnostics=off`, at the snapshots of the measurement's windows. On the
  M2 Pro (a 1280 × 720 point window, loads 3 to 20): the treehouse's footprint from 1,295 to 1,068 MB and Town Fair's
  from 3,190 to 2,412 MB, the pulled pools from 141 to 23 MB and from 713 to 64 MB. A pair under the measure lock (loads
  4 to 10) gave Town Fair's footprint from 3,578 to 2,294 MB at the snapshot and a median from 2,663 to 2,260 MB, Ep201's
  Beacon Town from 3,887 to 3,821 MB and a median from 3,817 to 3,745 MB. The live C heap went from 740 to 599 MB at
  Beacon Town, from 1,100 to 787 MB at Ep204's cliffs and from 1,000 to 703 MB in Fred Town. The S2 footprints move with
  the Dart old space at the snapshot, 1.4 to 1.8 GB, which differs by up to 155 MB between runs of one build. The frame
  gaps of the pair did not move beyond its noise: Town Fair 8.33, 8.80 and 16.4 ms at p50, p90 and p99 against 8.33,
  8.79 and 15.5, Beacon Town 8.35, 12.3 and 20.7 against 8.36, 12.7 and 21.2. On the workstation's RTX 4060 Ti at 3840 × 2160 under a headless GNOME Shell: the pulled pools as on
  the Mac. At Beacon Town the resident memory went from 3,470 to 2,762 MB at the snapshot and its median from 3,303 to
  2,678 MB, glibc's arenas from 83 to 4 and from 1,364 to 702 MB with 148 MB free against 681, and the frame gaps did
  not move beyond the load's noise (11.2, 18.7 and 33.7 ms at p50, p90 and p99 against 11.4, 19.7 and 30.8). At Town
  Fair the anonymous memory's median went from 1,777 to 1,605 MB, at the cliffs from 3,277 to 2,679 MB (glibc's free
  memory from 693 to 254 MB) and at the treehouse from 1,293 to 1,047 MB, where nvidia-smi's median went from 2,090
  to 1,720 MB. Engine patch 0048 took the treehouse's Vulkan memory
  from 1,445 to 1,364 MB. With 0048 and the release of replaced targets (prismarine's `render.md`) Town Fair's render
  targets went from 756 to 448 MB at the snapshot and nvidia-smi's median from 1,920 to 1,389 MB: the targets of the
  view's sizes before its resize had waited for a mark-sweep. The F7 review's ring (about 330 MB of render targets)
  exists only with diagnostics. The measurement before took it for targets.
- The GPU memory outside Flutter GPU's tally on the RTX (a measuring Vulkan layer, `scripts/ws/memtally`): at the
  treehouse the process's Vulkan allocations held 1,445 MB, of which the tally covered 1,042 MB. The rest is the
  embedder's backing stores (145 MB, 113 MB of them at the sizes before the view's resize, which patch 0048 frees),
  Impeller's host buffers (about 90 MB) and, at Ep201, the 4x MSAA colour and depth-stencil of the root layer (255 MB
  at 3840 × 2160, as NVIDIA's driver has no lazily allocated memory). nvidia-smi gave about 650 MB more than the Vulkan allocations
  at 3840 × 2160 and 150 MB more at 1600 × 900: the driver's own memory, the swapchain's images and GTK's GL context.
  The process made 93 Vulkan pipelines at the treehouse and 259 at Ep201.
- A session that the main menu starts with Enable Developer Options off keeps no record for diagnosis ([player](player.md)
  "Recordings and replays"). One pair of release builds on the Mac (2026-12-08, 90 s from the shipped debug menu's start
  at a 1280 × 720 point window, `$MCSM_DATA/evidence/devoff`), before against after: Ep201's Rival Town at loads 3.7 and
  4.7, the footprint's median from 4,202 to 3,953 MB, Flutter GPU's from 1,748 to 1,431 MB and the run folder from
  1.5 MB a minute to none. Ep101's Town Fair at loads 8.0 and 14.3, the footprint from 4,088 to 3,711 MB, Flutter GPU
  from 1,893 to 1,577 MB and the run folder from 0.8 MB a minute to none. The review's ring held about 316 MB of GPU
  memory. The frame times did not differ beyond the noise of the load (Rival Town's display ticks 8.4, 14.4 and 17.9 ms
  at p50, p90 and p99 against 8.4, 14.7 and 18.5). The GPU time of a frame is not measured in a release build.
- The review's ring keeps the window's picture with the UI's screens ([player](player.md) "Debug tools"). The ring
  stays at 640 × 360 in 8 bits a channel, about 316 MB. A picture in flight, at most 8 of them, holds about 0.9 MB until
  the ring receives it at the start of the next frame. Each kept frame allocates the picture's handles in Flutter and its
  texture's handle, beside the `HistoryMeta` that it allocated before. Pairs of release builds, main against the fix,
  30 s at S1's first choice in Ep101 (112–142 s) and at S2's in Ep201 (92–122 s) with the subtitles and the choice on
  screen (2026-12-09, `$MCSM_DATA/evidence/f7ui`, `bin/pair.sh` and `bin/stats.py`): on the Mac at a 1800 × 1037 point
  window and loads 7 to 22, four rounds, the tick gaps were 8.3–8.5 ms at p50 and 9.3–13.3 ms at p90 on both sides and
  the frames' build, raster and start after the vsync did not move beyond the noise. On the workstation's RTX at
  3840 × 2160 and 60 Hz under a headless GNOME Shell, four rounds, the ticks were 16.7 ms at p50 on both sides and at
  p90 in the rounds without a stretch of slow ticks. Such stretches came in both builds on both machines while other
  players and the oracle ran beside them.
- A run's record grows by its route alone, which the run now writes into its file and does not keep ([player](player.md)
  "Recordings and replays"). Pairs of release builds on the workstation's RTX under a headless GNOME Shell (2026-12-08,
  main 492f33fd against the fix, each pair side by side at loads 15 to 30, `$MCSM_DATA/evidence/leak`), the anonymous
  resident memory over the run after its warm-up, before against after: Ep201's Beacon Town free walk from the shipped
  debug menu for 12 minutes, idle, from minute 7 2,518–2,526 MB against 2,501–2,508 with Enable Developer Options on and
  2,386–2,452 against 2,441–2,476 with it off. Ep101's Town Fair for 10 minutes from minute 5 2,844–2,900 against
  2,840–2,875 with the option on and 2,845–2,943 against 2,885–2,906 with it off. The main menu with its live backdrop
  for 10 minutes from minute 3 1,936–1,977 MB against 2,099–2,122 with the option on and 1,962–2,000 against 2,041–2,068
  with it off, where the old space's capacity sets the offset. The Dart old space after a collection stays at 818–822 MB
  in Beacon Town and at 636–639 MB in the menu. The owner's Ep203 route (run 20261129-110812) replayed in real time for
  30 minutes at its 3600 × 2070 screen, about 1,180 s of the game: from minute 10 3,455–3,830 MB against 3,453–3,856
  with `--diagnostics=on` and 2,953–3,631 against 3,417–3,639 with it off, in steps at scene opens that the old space's
  live part follows (1,160 to 1,540 MB). Two heap snapshots of a debug player 300 s of game time apart in Beacon Town
  with the option on hold 1,042 and 1,047 MB, the difference JIT code and the sim's parsed clips. The route of such a
  run grows by about 1.3 MB a minute (39 MB in 30 minutes of the Ep203 replay), all of it in the sim's heap before the
  fix. On the Mac (main alone, 16 GB in swap, loads 12 to 65) the same cases stayed level after their warm-up as well:
  Beacon Town with the option off at a footprint of 3,724–3,789 MB from minute 2 to 11 and the menu at 3,769–3,814 MB.
  The frame times did not differ beyond the load's noise.
- A run that leaves the episode for the main menu and starts it again keeps one renderer, where it kept every one before
  (`FrameEnds` in "Memory over an episode"). Pairs of release builds on the workstation's RTX (2026-12-09, fix-leak
  against the fix, `$MCSM_DATA/evidence/leak2`) ran 15 minutes each with `MCSM_MENU_RUNS=4`: the main menu with its live
  backdrop, Ep201's Beacon Town from the shipped debug menu for 56 s of game time, then the pause menu's Main Menu and
  OK. A second player beside each converted the game in its setup, at loads 13 to 56. Before, three cycles ran in the 15
  minutes. Flutter GPU's memory in the three episodes was 1,067, 2,105 and 3,263 MB and 3,408 MB in the menu after the
  third. Its render targets were 284, 570, 857 and 1,139 MB. The GPU memory that nvidia-smi gives at the returns to the
  menu was 1,636, 2,668 and 3,674 MB. After, four cycles ran. Flutter GPU's memory was 1,069 to 1,147 MB in every
  episode and 1 MB in the menu before the backdrop's picture. nvidia-smi gave 1,449 to 1,558 MB. The Dart old space
  after a collection stays at 285 to 470 MB in both. The process's anonymous memory still grew by about 0.4 GB a cycle
  in both, from 2.6 to 4.1 GB in the fourth episode after the fix (the next item). In the second player after the fix,
  Ep101's Town Fair from the shipped debug menu while its own setup converted the game (the S1 menu's backdrop first, 8
  minutes of play at loads 29 to 40) holds Flutter GPU at 1,615 MB and its RSS at 3,278 to 3,604 MB. Its anonymous
  memory rose from 2.3 to 2.9 GB in the first 4 minutes and stayed at 2.82 to 2.87 GB in the last 3.
- A closed session frees the native memory of its isolates ("Memory over an episode"). Before the fix each session
  left the Enlighten solvers of its open scenes with three threads each, the pose store's blocks and the build
  isolate's plan blocks, and each open of the main menu left the solvers of the seven scenes that its read of S2's
  diagrams ticked. Release builds of f59fb51ec against the fix on 629adf0e3 (2026-12-12, `$MCSM_DATA/evidence/leak3`,
  `scripts/` and `ws/`) ran unattended cycles with `MCSM_MENU_RUNS`: the main menu for 40 s, the shipped debug menu's
  Ep201 Beacon Town or Ep101 Town Fair, the pause menu at 50 s of game time, then Main Menu and OK. On the M2 Pro
  (Metal, a 1280 × 720 window, the backdrop off, 18 to 21 GB of swap in use, loads 4 to 19) `heap` and `vmmap` ran 30 s
  after each return to the menu. Over ten cycles of Ep201 the C heap grew from 922 to 2,641 MB before and stayed at
  670 to 690 MB after, the threads from 94 to 515 against 30 to 31 and the footprint from 4.1 to 5.8 GB against 3.6
  to 4.1 GB. Over six cycles of Ep101 the C heap grew from 639 to 1,162 MB against 468 to 473 MB and the threads from
  73 to 199 against 31 to 33. On the workstation's RTX 4060 Ti (Vulkan, a headless GNOME Shell at 1920 × 1080, the
  backdrop on, loads 3 to 7) the anonymous memory of ten cycles of Ep201 grew from 3,578 to 9,286 MB before and from
  3,226 to 3,896 MB after. glibc's `mallinfo2` at the sessions' ends gave live allocations that level off at 860 to
  890 MB while the free memory of the arenas grew by 200 MB a cycle, which `malloc_trim` gives back. A sampling
  profile of the rest pointed at the driver's memory for the command buffers of `Texture.overwrite`, which Impeller's
  recycled command pools kept, about 40 MB a cycle (prismarine's engine patch 0047). Captures of D1 and of Beacon
  Town's free walk (route `ep201-btW`, 105 to 125 s) are main's byte for byte on both machines, D1 is the reference
  and the Khronos validation layer with its synchronization checks reported no error or hazard in three cycles on the
  RTX.
- The owner's Ep205 route (run 20261122-122038) replayed whole on the Mac (2026-12-02, under a memory cap of 12 GB,
  "Overlays packed into archives"): the footprint's median 4.76–4.96 GB and its peak 7.26–7.84.
- The same route on main 3fbdf85e's fixes (mcsm11, two runs, swap in use at every start; `$MCSM_DATA/evidence/memab`):
  Flutter GPU's peak 2.16–2.36 GB (at the end the cooked pools ~110 MB, the block store 4–116 MB, the plan buffers
  8 MB), the live heap at 3,700 s 1.97–2.09 GB.
- The old space's capacity with the rounds is in [engine](engine.md) (Ep201 to 100 s).
- With two scenes predicted, Ep201's 0–475 s on the RTX hold about 0.6 GB more while the key art is held: the resident
  memory's median 3,697–3,708 MB and peak 4,006–4,231 MB, the GPU memory's median 2,597–2,608 MiB.
- At an episode's end the end-of-episode menus (ui_menuEndOfEpisode, credits, stats) load over the last scene, still
  open as in the exe (+0.9 GB footprint). The main menu's key art and its prediction of the next episode's recap load
  before the last scene's release; its loads go within a minute.
- Ep204's carried torch (Fred's basement, the owner's route from 2,600 s) stays level at 7 plan buffers, 5 texel slots
  and ~245 MB of Flutter GPU buffers.

### S2 switch holds by stage

A hold runs from the switch's request to the first picture of a plan asked after it. Its parts overlap. A collection
stops every isolate. A compaction or a scavenge is also inside the sim's ticks and the UI's untimed time. Worker
jobs run beside the frame. The critical path is the open's sim ticks until the game's RenderDelay lets a frame draw,
then the first plan's build on the build isolate, its record on the UI and the GPU, with the collections between them.
In the table "list" is the build isolate's listing of draws inside the hold, "first plan" its build and "ready" the
UI's making ready of meshes, textures and pipelines inside the hold.

The sources are release replays of the owner's runs of 2026-11-29 (Ep201 `runs/20261129-193704`, Ep202
`20261129-020303`) and 2026-11-22 (Ep205 `20261122-174522`) with `--profile`, `MCSM_FRAME_LOG`, `MCSM_JOB_LOG=1` and
`--verbose_gc`, split per hold by `apps/mcsm_player/tool/holdsplit.py`. They ran on the workstation's RTX 4060 Ti under
Vulkan on its headless shell, at load 2.5–4 with 35–53 GB available and a warm page cache, under the measure lock with no
Windows VM running. The rows marked 2 are the predictions driven by the schedule (streaming step 2, 2026-12-01,
`$MCSM_DATA/evidence/stream3`); the rows marked 1 are the same replays with the scheduler and the engine's rounds
(step 1, main c6f49133) at switches that step 2 does not change. Values in ms.

| Switch | Step | Hold | Sim ticks | List + first plan | Ready + record | Loads in the hold |
|---|---|---|---|---|---|---|
| Ep201 recap from the boot | 1 | 3,067 | 585 | 1,085 | 529 | |
| Ep201 treasure room | 1 | 871 | 625 | 41 | 28 | |
| Ep201 treasure room after the pause menu (twice) | 1 | 66–92 | 54–64 | 40–70 | 22–32 | |
| Ep201 Beacon Town | 1 | 467 | 327 | 172 | 75 | |
| Ep201 key art | 2 | 1,017–2,167 | 696–1,619 | 183–246 | 142–190 | 4 meshes, 6 textures, 6 pipelines |
| Ep202 continue | 1 | 4,033 | 980 | 1,449 | 958 | |
| Ep202 restore at 620 s | 1 | 3,450 | 296 | 1,365 | 671 | |
| Ep202 Beacon Town rebuilt | 2 | 783 | 472 | 184 | 132 | 2 meshes, 2 textures, 9 pipelines |
| Ep202 restore at 1,690 s | 1 | 4,133 | 688 | 2,078 | 890 | |
| Ep202 wonderland forest | 2 | 950 | 344 | 674 | 49 | 1 texture, 1 pipeline |
| Ep205 continue | 1 | 3,567 | 715 | 1,294 | 932 | |
| Ep205 restore at 570 s | 1 | 2,967 | 265 | 1,153 | 753 | |
| Ep205 tower | 2 | 633–666 | 293–344 | 102–111 | 109–128 | 1 texture, 1 pipeline |
| Ep205 tower prison | 2 | 454–468 | 272–278 | 39–40 | 47–54 | none |
| Ep205 restore at 940 s | 1 | 2,117 | 483 | 949 | 333 | |
| Ep205 tower office | 2 | 966–1,083 | 586–672 | 499–623 | 121–154 | 2–3 textures, 6 shards, 2 pipelines |

- With the rounds the compaction is gone from the in-episode holds (0–38 ms) and stays in the boot, the continues and
  the restores (19–234 ms). The scavenges take 60–400 ms of a hold.
- The key art comes ready to its switch: the pause menu at 171 s predicts it, it is listed whole (17,202 draws) and made
  ready in the background and it stays held past its reason until the episode's end asks for it again 4 s before its
  switch. Its hold is the open's sim ticks, most of them the clips and chores that the open loads on the sim
  (321–1,262 ms, the spec's step 8). The second slot holds the scenes that the dialogs load meanwhile.
- The wonderland forest's prediction was given back once the need time of its `ScenePreload` had passed by 30 s and it
  was made ready in its hold (53 meshes, 265 pipelines). A passed need time no longer ends a prediction.
- A continue from a save is the slowest switch: the whole save's chores and clips parse on the workers, the first scene
  loads in the hold and the first plan and record make everything new. It has no prediction to start from; the continue
  and restore schedules are the spec's step 4.
- On the 16 GB Mac in swap (load 7–22, 11.9–15 GB of swap in use) `MemoryRoom` reads short, now and then with room
  for a second. The player keeps one slot there and gives the key art back when the pause menu closes: the key art's
  hold is 5,005–5,127 ms, with 2,801–2,858 meshes made ready in it. The footprint over these replays, median and peak:
  Ep201 0–475 s 4,784–4,839 and 6,014–6,182 MB, Ep205 570–1,000 s 4,715–4,997 and 5,987–6,251 MB.
- A long session on the Mac in swap holds the switches longer than a fresh replay: the owner's own Ep201 run held Beacon
  Town 2.6 s and the treasure room 3.2 s, 2.0–2.4 times the replays' on the same Mac, the paging of a footprint grown
  over the session.
- Through Ep201's recap the lines start within 0.01 s of their game time from the open, the exe's within 0.1 s
  ([s2/exe](../formats/s2/exe.md) "The recap at the wall clock").
- Cuts are not where the time goes. Past the game's own RenderDelay hold, the owner's Ep201 run added 6 ms at the
  median, 12 at p90 and 29 at most over 63 cuts; Ep202's run added 3, 21 and 43 over 28 cuts. No cut held 250 ms. The
  RTX's replays step one route frame a display frame of the headless shell and their cuts read 40–100 ms longer for it.

The parts of a hold:

- The render data of a predicted scene is ready before its switch and the rest of such a hold is CPU and collection
  time.
- The open's sim ticks are the game's setup (`g.scenes`, `g.scripts`), the movers' first poses (`g.movers`) and the
  chores and clips loaded on the sim the tick they are asked. A CPU profile of Beacon Town's open tick
  (`$MCSM_DATA/evidence/holdperf2`) splits it: the Lua scripts ~57 %, inside them the autosave (`saveGameToBundle`)
  ~15 % and the loads of chores and clips ~18 %. The ticks are game state and stay in the tick; their loads could be read
  ahead from the game's own lists.
- The worker jobs are parse jobs of the sim's preloader (chores, clips, agent entries) on worker isolates of the UI's
  isolate group: 0.6–6 s of job time beside an in-episode hold and 18–24 s beside a continue. Their garbage brings
  the scavenges that stop the UI, the build isolate and the sim.
- The build isolate's first plan of a scene costs about ten times a steady plan.
- On Vulkan a scene's pipeline states are made ahead as on Metal. Only draws the game never listed ahead make theirs in
  the frame: two pulled `ENLIGHTEN_1` forms at Ep205's tower office switch (`$MCSM_DATA/evidence/vkwarm`).
- The UI's making ready is 0.3–0.5 ms a mesh (GLB parse and upload). A texture and a shader shard are read in the frame.
- The codec is not in a hold: a first plan's encode takes 5–7 ms, its send ≤ 2 ms and its decode 2–6 ms
  (`$MCSM_DATA/evidence/holdperf3`).
- Skipping the idle-point collections inside a hold cuts nothing: the VM's own scavenges then copy the same survivors.
- The game's own look-ahead gives the timings ([s2/exe](../formats/s2/exe.md) "Background loads",
  [s2/data-files](../formats/s2/data-files.md) "Preload packages"): `ScenePreload` gives the next location the rest of
  the running dialog as its time budget, each scene's open preloads its first dialog node with 15 s of content and each
  dialog node's preload package lists the meshes, textures, clips, chores and sounds it needs with the second each is
  first needed.

The preload schedule's coverage, `route_plan --schedule` over the routes from their starts on copies of the Mac's game
folder (the episode's packages with the part derived from its files; the spec's "The schedule derived from the flow"):

| Route | In-episode switches: meshes · textures listed 1 s or more ahead | Cuts: meshes · textures listed | Listed 15 s or more ahead |
|---|---|---|---|
| Ep201 0–475 s | 99 % · 100 %; the key art 134 of 135 meshes, 266 of 267 textures | 100 % · 99 % of 30 cuts | 95 % |
| Ep202 0–1,760 s | 100 % · 99 % | 98 % · 99 % of 99 cuts | 97 % |
| Ep205 0–1,000 s | 100 % · 100 % | 100 % · 98 % of 111 cuts | 98 % |

The first scene of a boot or continue is listed in its own frame. The derived part lists the engine's lookups (SMAA's
area and search tables), the font pages and the UI's icons, which no package lists. It lists each next scene at the
open of the scene before it: the median lead over a route's switches is 377–655 s. It misses the textures of Jesse's
looks and armour, which PlayerChoice.lua builds by concatenation (`skM1_jesse201_skinAdmin_glow`,
`skM1_jesse201MagnusArmor_clothes`) and the crafting grid's blocks, which the Lua makes as agents with textures that a
chore swaps in at run time. The seconds ahead count from a file's first listing.

### S1 switches and the preload schedule

S1's schedule comes from GameApp.exe's own preload packages, which S1's slices record. The part derived from the
episode's files is added as for S2 ([pipeline](pipeline.md), the [spec](../superpowers/specs/2026-12-01-streaming-design.md)
"S1's packages"). Its coverage over the corpus's new-game routes
(`route_plan --route=<route> --slice=<episode copy> --at=<end> --schedule`):

| Route | In-episode switches: meshes · textures listed 1 s or more ahead | Cuts: meshes · textures listed | Listed 15 s or more ahead |
|---|---|---|---|
| Ep101 A, 0–1,700 s | 100 % · 100 % of 3 switches | 100 % · 100 % of 217 cuts | 100 % |
| Ep102 A, 0–3,499 s | 100 % · 100 % of 8 | 100 % · 99 % of 137 | 90 % |
| Ep103 A, 0–4,100 s | 100 % · 100 % of 11 | 100 % · 100 % of 841 | 100 % |
| Ep104 A, 0–2,500 s | 100 % · 100 % of 9 | 100 % · 100 % of 112 | 95 % |
| Ep105 A, 0–6,548 s | 100 % · 100 % of 8 | 100 % · 100 % of 968 | 100 % |
| Ep106 A, 0–6,519 s | 100 % · 100 % of 9 | 100 % · 100 % of 1,055 | 99 % |
| Ep107 A, 0–5,937 s | 100 % · 100 % of 10 | 100 % · 100 % of 709 | 100 % |
| Ep108 A, 0–5,985 s | 100 % · 100 % of 9 | 100 % · 100 % of 512 | 100 % |

The packages alone list most of Ep101's forest stage at its open, 0.1 s before its switch; the derived part lists it
as the treehouse's follower 604 s ahead. The files still missed are S1's `ui_dot` reticle, which the Lua makes at run
time, a backdrop's tree texture that the Wilderness's recap scene draws and neither its package nor its cook lists, as well as
textures that a chore swaps in, which only the package of another dialog lists (Petra's sick skin in Ep103's mansion,
the End and Soren's portal room). The recaps' own scenes follow each other within 5–30 s, which lowers the 15 s share of
Ep102 and Ep104.

The holds of Ep101's route A with the schedule (release replays on the Mac under the measure lock, load 4–15,
14.8–16.8 GB of swap in use, two runs; `$MCSM_DATA/evidence/s1sched.zip`), in ms:

| Switch | Hold | Sim ticks | The open's lazy loads | List + first plan |
|---|---|---|---|---|
| The boot's first scene, the End | 881–1,278 | – | – | – |
| The treehouse, 114 s | 529–616 | – | – | – |
| The forest stage, 604 s | 1,242–1,312 | 776–827 | 352–383 | 301–358 |
| The Wilderness, 1,047 s | 517–835 | 186–339 | 7–12 | 202–431 |

The schedule changes no hold beyond the run-to-run spread: the predictions already make each scene's render data ready
before its switch (0–1 mesh and texture loads in the holds either way). The forest stage's open still loads its chores
and clips on the sim in its ticks (the spec's step 8). The route's fingerprints are byte-identical with the session's
preloading on (`route_bench --preload --fingerprint`).

### Linux on a real display

The owner's TV on the workstation runs 3840 × 2160 at 119.88 Hz with variable refresh, under GNOME 50 on Wayland at a
fractional scale of 1.25. GTK 3 knows only integer scales: mutter gives a GTK window scale 2 and scales its buffers
down and GTK draws a window-sized cairo surface on its main thread every frame (13.5 ms at 3840 × 2160). Patches 0036
to 0038 of prismarine4 present every frame on Wayland from the raster thread to a swapchain on a subsurface over the
view, in SDR or HDR, render the view at the compositor's scale through `wp_viewport` and `wp_fractional_scale_v1` and
present in MAILBOX mode ([engine](engine.md)). On mutter's headless monitor a FIFO present of a subsurface waited up to
21 s.

The GTK embedder gives the engine no vsync callback. The engine then paces its frames by `VsyncWaiterFallback`, a timer
with a fixed interval of 1/60 s. Each frame snaps to that grid. On the TV at 120 Hz Flutter draws at most 60 frames
a second. A frame a little over 16.7 ms waits until 33.3 ms. The Windows embedder takes DWM's interval and reaches
the TV's rate. prismarine's engine patch 0041 gives the Linux embedder a vsync at the refresh rate of the monitor that
shows the view. On the workstation's headless shell at 3840 × 2160 and 120 Hz, Ep101's first scene (route A, 20–50 s)
ran at 59.7 frames a second with the engine of prismarine7 and at 114.3 with 0041, with the same stage times. The Town
Fair (690–712 s) is bound by the UI isolate's record at either rate (13–21 ms p50 by the machine's load). It ran at
33.9 and 48.4 frames a second with prismarine7 and at 41.0 and 53.2 with 0041, in two back-to-back pairs at loads of 6
to 10. The pacer and the GC's idle budget count in the interval of the engine's frames, which `VsyncInterval` of
prismarine_loop measures from their time stamps. The display's refresh rate counts only when the two agree within a
quarter. The TV reports 119.88 Hz and a headless shell reports no rate.

On the workstation (Ryzen 7 5800X, RTX 4060 Ti, a headless GNOME Shell at 3840 × 2160 and 60 Hz, the window maximized,
the patched engine; the menu 25–68 s with the live backdrop, whose own rate is 30 pictures a second; Ep201 from a new
game with `--seed=1`, 20–120 s, warm page cache):

| Run | Flutter frames/s | 3D pictures/s | Frame gap p99, ms | GTK thread | UI thread | Dart workers | GPU p50 |
|---|---|---|---|---|---|---|---|
| Menu, scale 1.25 | 59.4 | 29.8 | 26.2 | < 1 % | 28 % | 67 % | 65 % |
| Ep201, scale 1.25 | 59.3 | 53.9 | 25.5 | < 1 % | 43 % | 94 % | 67 % |
| Ep201, scale 1 | 59.4 | 54.4 | 25.0 | < 1 % | 42 % | 94 % | 67 % |

At 4K the UI isolate and the Dart workers (the sim, the build isolate, loads) take about 0.4 and 0.9 of a core in Ep201.
The 3D pictures stay near 54 a second, with the pacer stepping down at loads and cuts. A headless shell at scale 1
does not show the TV's case; measure such changes at the TV's scale (`scale.py 1.25` in "How to check it").

The game folder on the workstation is on a spinning disk. Ep201 from a new game on the patched engine at scale 1 with
the game folder's pages dropped (`cache.py drop`), then again right after: the recap's switch held 16.9 s against
2.95 s (its warm-up 6.9 s against 1.1 s; the hidden agents' 377 skinned meshes, 4.2 MB, read in 1.3 s against 0.23 s),
the first cut 1.17 s against 0.28 s and the treasure room's switch 4.6 s against 1.08 s. The cold run read 1.35 GB at
about 100 reads a second with 12.5 ms of wait each and it showed 31 pictures a second over its 120 s against 50.

### Windows in session 0

Runs over ssh on the workstation under Windows are in session 0, which has no display. The player renders there on
Vulkan on the RTX 4060 Ti, its window shows nowhere and the engine paces its frames at 60 Hz. These numbers do not
stand for play on the TV. The run is the owner's Ep201 route of 2026-11-29 (run 20261129-193704, a new game) replayed
to 205 s on Ep201 sliced on Windows, while `mcsm game update` made the rest of S2 beside it. The Mac's run is the same
route on the live folder at the same commit, under a landing gate's load. Both draw at the route's 3600 × 2070
(`$MCSM_DATA/evidence/win`):

| | Windows, session 0 | Mac, Metal |
|---|---|---|
| Frame gaps, p50, p90, p99, max | 16.6, 17.6, 27.5, 2,997 ms | 9.2, 13.2, 28.7, 2,886 ms |
| Frames over 33 ms, over 100 ms | 129, 26 | 143, 15 |
| S2 pictures a second | 50.8 | 89.4 |
| Cuts: count, p50, p90, max | 30, 194, 259, 564 ms | 28, 94, 122, 416 ms |
| Scene switches: count, p50, max | 6, 379, 5,988 ms | 4, 3,962, 5,306 ms |
| A plan from its ask to its submit, p50, p99 | 5.4, 36.3 ms | 13.2, 31.8 ms |
| A plan from its submit to the GPU's done, p50, p99 | 6.0, 10.1 ms | not comparable |

The RTX finishes a frame in about 6 ms; the 60 Hz pacing of session 0 bounds the run. The replay stepped the route's
120 Hz frames at 60 Hz and took 354 s of wall time for 205 s of game time. Its muted audio followed the wall clock
(345.8 s consumed against the Mac's 195.4 s) and at 60 s its subtitle was a line ahead of the Mac's while the pictures
matched. At 30, 100, 150 and 200 s pictures and texts match to the eye (side-by-sides in `sbs/`).

### Overlays packed into archives

The same overlays read from folders and packed into archives ([design](../superpowers/specs/2026-12-02-overlay-archives-design.md),
plan step A7; `$MCSM_DATA/evidence/archives7` and `$MCSM_DATA/evidence/archwarm`). The packed reader gives a folder's
spelling by lookup (`Archive.holds` keeps each answer for the process), a folder's entries from folders made once for
the process and reads entries on the archive library's threads (`bytesAsync`, `rangeAsync`, `readManyAsync`; a zstd
entry in one call, decoded with a context that each thread keeps). Headless on the Mac a new isolate's
`SliceOverlays.of` takes 3.4–5.9 ms packed and its first listing of `meshes/` 99–161 ms; 1,000 meshes read by eight
lanes of `bytesAsync` take 38 ms packed against 100–104 ms from the folder. A lookup through the stack takes 3.6–3.7 µs
packed against 8.3–9.5 µs from the folder.

The owner's Ep201 route of 2026-11-29 (`runs/20261129-193704`, a new game) replayed to 200 s, each run under the
measure lock, holds in ms from the run trace's `switch` events. On the workstation (Ryzen 7 5800X, the RTX 4060 Ti
under a headless GNOME Shell at 1920 × 1080 and 120 Hz, load 2.0–3.3) the folder form is the live game folder on the
spinning disk and a cold run follows a drop of the pages of `ep201`, `s2` and `s1` (`cache.py drop`). The drop needs
no privileges and leaves the folders' entries and inodes cached: the folder's cold holds are a lower bound. Two runs
each:

| Run | Recap, 0 s | Treasure room, 75.2 s | 171.0 s | 176.7 s | Cut at 79.9 s | Read from the disk |
|---|---|---|---|---|---|---|
| Folder, cold | 16,376–16,708 | 4,033–4,224 | 10,373–10,597 | 6,460–7,100 | 414–486 | 1.90–1.91 GB in 20,871–20,953 reads |
| Packed, cold | 5,600–5,713 | 2,333–2,633 | 7,795–7,894 | 4,733–4,747 | 99–116 | 1.01–1.02 GB in 11,945–11,958 reads |
| Folder, warm | 2,932–3,050 | 967–983 | 7,314–7,499 | 4,777–4,839 | 71–97 | none |
| Packed, warm | 2,666–2,786 | 837–903 | 7,332–7,716 | 4,790–4,910 | 82 | none |

The packed player makes 2.6 times the read calls (905,000–909,000 against 349,000–353,000) for a quarter of the bytes.

On the Mac (M2 Pro, 16 GB with 15–20 GB of swap in use, load 6–29; three runs each, interleaved, APFS clones of `s2`,
`ep201` and `ep205` packed) the packed form holds the recap 2.0–2.6 s against 2.9–4.1 s from the folder, the treasure
room 0.71–0.73 s against 0.83–1.12 s and the other switches and the cut at 79.9 s within the folder's spread, at the
same footprint (median 4.4–4.7 GB). macOS has no drop of the page cache without privileges (`purge` needs root). In
swap the Mac evicts file pages: every run there is warm in name only.

The owner's Ep205 route (run 20261122-122038) replayed whole on the Mac, folder and packed alternately, two runs each
(main 765c427c3), under a memory cap of 12 GB at a load of 3–63 with 15–21 GB of swap in use, holds in seconds:

| Run | Beacon Town, boot | Control Center, 1,700 s | Beacon Town, 3,144 s | Key art, 3,820 s | Ten switches in all | 689–690 cuts in all · median | Footprint median · peak, GB | Read from the disk |
|---|---|---|---|---|---|---|---|---|
| Folder | 4.0–4.1 | 0.6–1.0 | 1.0–1.2 | 12.7–13.0 | 21.9–23.3 | 43.5–50.6 · 0.052–0.060 | 4.76 · 7.26–7.32 | 5.8–6.6 GB |
| Packed | 3.0–3.2 | 0.6–0.8 | 1.1–1.2 | 12.8–13.3 | 20.6–24.6 | 43.1–55.4 · 0.052–0.065 | 4.90–4.96 · 7.70–7.84 | 3.1–7.4 GB |

The packed form holds the boot's first scene 0.8–1.2 s less and each of the other nine switches at most 0.3 s longer
than the folder's longest, apart from one run's tower at 601.6 s (2.1 s against 0.5–0.7 s at a load of 15–63). Its
footprint is 0.14–0.20 GB higher at the median and 0.4–0.5 GB at the peak. The bytes read from the disk follow the Mac's
evictions more than the form. The player makes 19.6–19.7 million BSD system calls packed against 19.9–20.0 million from
the folder (`proc_pidinfo`); macOS gives no count of read calls alone without root.

Packing with `--check` takes 21–26 s for `ep201`, 25–31 s for `ep205` and 134–168 s for `s2` on the Mac's SSD and
44–88 s for `ep201` and 831–1,247 s for `s2` on the workstation's spinning disk, at a resident set of 1.4–1.6 GB.

### Shader bundles at conversion

The entry cache of `prismarine_shaders` compiles each distinct program text once, with its includes in place, and puts
each shard's bundle together from its compiled entries ([one shader set design](../superpowers/specs/2026-12-03-one-shader-set-design.md),
plan step A2). The shard cache before it compiled a shard of 25 entries whenever any of its entries changed. Times of
`mcsm slice <install> --episode=… --only=shaders` and `mcsm cook <overlay> --programs` on the workstation's Linux (Ryzen
7 5800X, a container of 8 CPUs, 8 compiler jobs, cold caches in a data root of each arm, old and new interleaved at a
load of 5–13 from other work):

| Step | Shard cache | Entry cache |
|---|---|---|
| Ep201 slice, cold | 1,933 s, 1,330 shards (30,190 entries) | 1,041 s, 10,519 texts |
| Ep201 cook | 472 s, 196 shards | 314 s, 2,618 texts |
| Ep202 slice after Ep201 | 1,355 s, 706 shards | 495 s, 2,951 texts |
| Ep202 cook after Ep201 | 462 s, 200 shards | 218 s, 1,472 texts |
| Ep201, slice and cook | 2,405 s | 1,355 s |
| Ep202 after Ep201, slice and cook | 1,817 s | 713 s |

Both arms give the same slices byte for byte, 43,351 files of Ep201 and 37,754 of Ep202 with their bundles, and the
same cooked archives entry for entry. Linux compiles no Metal library. On the Mac the Metal compiler takes about 28 %
of the bundles' process time and still compiles once for each entry whose Metal source differs, which includes the
entry's own function name: the entry cache saves its compiles only across episodes, overlays and builds.

The whole season with the entry cache, cold at Ep201, each episode's slice and cook in turn in one data root (the same
container, load 6–10):

| Episode | Slice | Texts compiled | Cook | Texts compiled |
|---|---|---|---|---|
| Ep201 | 1,094 s | 10,519 | 320 s | 2,618 |
| Ep202 | 501 s | 2,951 | 222 s | 1,472 |
| Ep203 | 324 s | 1,084 | 189 s | 1,190 |
| Ep204 | 456 s | 2,359 | 175 s | 920 |
| Ep205 | 659 s | 3,952 | 279 s | 1,781 |
| The season | 3,034 s | 20,865 | 1,185 s | 7,981 |

The season compiles 28,846 texts in 4,219 s, where the shard cache compiled 176,373 stages. The cache holds 739 MB.

## How to check it

- Measure on a quiet machine through the measure lock, in short windows (`--start-at=t:<s> --until=<s>`), A against B
  interleaved on the same machine; note the load with each number.
- Prove equivalence first: captures byte-identical (D1 and the capture sets), `route_bench --fingerprint` identical over
  several routes (`--fingerprint --preload --realtime` for the preloading paths), `--mirror=1` clean, isolate-mode
  event logs identical.
- `--profile=<dir>` writes `frames.jsonl` (every section, `load.*`, `gap`, `loop.lag`, `loop.untimed`, paint passes and
  draw counts), `stalls.jsonl`, `timings.jsonl` and `summary.txt`; the sim adds `sim.tick`, `sim.tickCpu`, `sim.tickIPC`.
- S2 adds `s2.<group>` (the builder's pass groups, `s2.loads` its slice reads, `s2.potential`), with the build isolate
  `render.build` and `render.encode` (its time per plan), `render.decode`, `render.forward` (the UI's),
  `count.render.plans` (plans arriving in that frame), `count.render.records` (plans recorded), `count.render.dropped`
  (plans a newer one replaced before their record), `count.render.shown` (pictures painted for the first time: the
  pictures a second are these over the wall time) and `count.render.planInts`, `render.record` (split into `.setup`,
  `.render`, `.compute`; a record outside the step counts as timed UI work), `render.recordLoad`,
  `render.pipelines`, `render.prepare` and `count.render.draws`/`dispatches`. The runner's values are the previous
  frame's. `count.ui.bytes` gives the bytes of the UI model's deltas that the view applied since the last frame.
- A scene's background warm-up shows as `render.aheadList` (the build isolate's listing and encoding since the last
  frame) and `s2.aheadPrepare` (the UI's) and the log gives each warm-up's draws and time (`s2 ahead <scene> ready`);
  the sim's wait for a scene add's reads shows as `load.adds`.
- A frame's wait splits into `render.awaitPlan` (build request to the plan's arrival), `render.awaitHold` (arrival to
  the step that ends the hold) and `render.awaitRoom` (the wait for room on the GPU, with two frames on it).
  `render.awaitPlan` sums every plan a hold asked for: the UI asks one a frame while the first is built and the second
  and third wait behind the first's build and record. `MCSM_FRAME_LOG` gives each plan's record start, own submit, the
  GPU's end of it and its completion callback (`plan <n> asked … submit … gpu … done …`) and the room and the wait of
  each record (`plan-room <n> <room µs> <arrival to record µs>`). A profile row sums the sections of its records: divide
  by `count.render.records` for a record's own. `render.gpu` runs from submission to completion and with two frames on
  the GPU counts the wait behind the frame before; `render.gpuOwn` is the frame's own GPU time (from its submission or
  the previous frame's completion, whichever is later), which includes the time a submitted frame waits for the GPU to
  start it.
- A frame's `gap` is the wall time since the previous frame began: a long tick's sections (`load.host`, `syncHosts`,
  `tick.total`) are in the record before the one with the gap.
- A fast-forward start (`--start-at`) skips the frames that asked for a scene's background load and a switch to a
  scene added before the start loads in the switch's hold (its host and warm-up). A replay that measures a switch starts
  before the scene's add.
- `MCSM_FRAME_LOG` logs a slow record's passes (`slow record`), a slow state (`slow state`), each first-frame draw that
  still made a state and the reason (`states missed`), each render target made with its spec and the plan trace: the
  build isolate's messages and each plan's build, encode and send in `<log>.build`, the UI's ask, receipt and decode in
  the player's log, on one clock (`scripts/holdtrace.py` in `$MCSM_DATA/evidence/holdperf3`). `MCSM_JOB_LOG=1` logs each
  worker job by name.
- The S2 builder headless: `dart run tool/plan_check.dart <slice> - --script=… --chore=… --time=… --bench=<n>
  [--bench-ticks]` in `mcsm_game` (JIT; `--bench-ticks` moves the game between builds as the player does); a VM-service
  CPU profile of it finds the hot spots. `tool/route_plan.dart <route> --slice=… --at=<t> --build-from=<t0> --codec`
  builds every frame of a recorded route from t0 to t and prints the builds' time a frame and the draws the builder kept.
  `route_plan --slow` gives a slow build's groups, `--kept-by-pass` counts each pass's draws made anew, `--snapshot`
  starts from a snapshot, `--switch-warm[=shared]` lists a scene shown anew before its first plan as the switch's hold
  does, `--list-ahead=<scene> [--list-budget=…]` lists a scene as a prediction does in budgeted steps and
  `--read-hidden` reads the hidden agents as a hold does.
- `route_plan --digests` prints each `--at` time's plan as a hash of what `--out` writes: a change that keeps plans
  byte-identical is checked at many times in one replay. S1 with `--codec --build-from=<t>` digests that stretch's
  plans as read back through the codec, which checks the steady marks: a capture and D1 build their plans inline and
  never write them.
- The builder headless with a CPU profile of a route's stretch: `route_plan --clock=<file>` writes each frame's game time
  for `dart tools/profiler/profiler.dart profile <ws> <file> <out> w:<t0>:<t1>` (run the tool with
  `--observe --no-pause-isolates-on-exit`, or the VM waits at exit for a debugger). Shares within one profile compare;
  sample counts compare only between runs on an idle machine. `route_bench` with `BENCH_FRAMES` and `BENCH_PAUSE_AT`
  (which waits before a game time) and the `observe` tool profile the sim the same way.
- The UI isolate's own hot spots, which a profile build cannot show for S2: macOS `sample <pid>` on the release player,
  its Dart frames (`kDartSnapshotText + offset`) resolved from the build's `App.framework.dSYM` (`nm -n`, the offset plus
  the text section's 0x4000); on a loaded machine `sample` takes few samples of the player's many threads: sample
  2–3 s.
- The GPU's own work per encoder: an Instruments Metal System Trace attached to the player's pid
  (`xcrun xctrace record --template 'Metal System Trace' --attach <pid>`; attaching takes ~10–15 s: attach well
  before the moment), its `metal-gpu-intervals` table grouped by command buffer (a frame) and encoder id, identified by
  `MCSM_RENDER_PASS_LOG` (consecutive dispatches share one compute encoder). `xctrace --launch` starts the app of its
  bundle id, which can be another build. Each interval's event label (`Command Buffer n:Render Command k`,
  `Compute Command k`, `BlitPass`) gives its encoder's place in the command buffer. Encoders run side by side: a frame's
  GPU time is the union of its intervals, not their sum and a pass's span stretches while it shares the cores
  (`$MCSM_DATA/evidence/perf201/scripts`: `gpu_idx.py`, `gpu_span.py`, `gpu_blits.py`).
- The GPU's own time per pass at a window's size: `route_plan --out=<dir> --window=<w>x<h>` writes the plan built for
  that window and `research/2026-11-11/render/replay_trace.sh <player> <plan dir> <out>` (under `measure.sh`; `SLICE=`
  for another slice's shaders) replays it in the replay bench with the pass log and a Metal System Trace;
  `pass_gpu.py <out>` lists the modal frame's encoders by GPU time.
- `--gpu-bench` gives Flutter GPU's CPU cost per draw, bind and pipeline switch.
- The record alone: `--plan-replay=<dir> --slice=<slice>` with `PRISMARINE_REPLAY_BENCH=<n>` (or `MCSM_REPLAY_BENCH`)
  records a plan written by `plan_check --out` or `route_plan --out` n times more, each after the last is done on the
  GPU and prints the record's p10/p50/p90; the targets it writes to `<dir>/ours` compare byte for byte between builds.
- `MCSM_GPU_PASS_LOG` plus `dart run tools/profiler/bin/gpu_trace.dart` time GPU passes; per-pass times inflate when the
  GPU has slack. Its matching of traced frames to the pass log was made for flutter_scene's command buffers and finds
  no frame of the current runner's traces (0 of 22 on `$MCSM_DATA/evidence/s2r/gpuq_qm`), which it reports.
- The allocation budget and the collections against the frames: `apps/mcsm_player/tool/gc_frames.py <profile dir>
  <player log> [t0 t1] [--budget=<MB a frame>]` on a release run with `--profile` and `MCSM_DART_FLAGS=--verbose_gc`,
  unattended with `--background=on` (new-space bytes a frame, the frame gaps, the collections inside them by kind; exit 1
  over the budget). The budget on
  the Ep201 playtest route's 400–428 s is 0.65 MB a frame. The `alloc` lint finds allocations in the code
  ([testing](testing.md) "Code checks").
- A real-time run of a checkout starts the snapshot shadow, which replays the route on an isolate of the same group
  and adds its collections to the run's. A run that measures collections passes `--snapshots=read` or `off`, as a
  release runs.
- The GC in a release player: `MCSM_DART_FLAGS=--verbose_gc` logs every collection (its pause in ms, the fifth column) on
  stderr and `--new-gen=<MB>` sets the new generation's size (default 64). Setting `FLUTTER_ENGINE_SWITCHES` yourself
  makes the runner skip its own flags, the 64 MB new generation among them. The work inside a pause: macOS
  `sample <pid> <seconds> 1` on the release player (the engine keeps its symbols) and the stacks under
  `dart::Heap::CollectNewSpaceGarbage`. The frame of a collection: the GC log's clock fitted to `frames.jsonl`'s (the
  offset where the long pauses best fall inside long gaps). `--profile` has `gc.idle` (an idle point's collection,
  ms) and `gc.idleBudget` (the time it was given).
- What young collections copy: `MCSM_DART_FLAGS=--verbose_gc,--scavenge_census=<n>` prints after every n of them the
  MB copied within new space and promoted by class (the engine's `dart/0001`). `dart tools/profiler/profiler.dart
  heap_young <a> <b>` takes two heap snapshots of one profile run, such as `MCSM_HEAP_SNAPSHOT=<dir>:423,424`. It
  sums the objects of the later one that the earlier one does not hold by class and by the older object that holds
  them. `$MCSM_DATA/evidence/survivors/scripts/` fits a run's GC log to its frames by window (`report.py`,
  `gc_window.py`, `census_classes.py`).
- The bytes a frame of each isolate headless, counted to 256 bytes a part in a product AOT build: `dart run
  tool/alloc_check.dart` in `mcsm_game` ([testing](testing.md) "Code checks"). `alloc_run --parts` splits each
  isolate's part into its steps: the sim's tick and send, the UI's forward, apply and read, the build isolate's apply,
  make and write. `--phases` splits the sim's tick by game phase (`GameSession.onPhase`), each with its median frame,
  which leaves out one-off loads, `--groups` splits an S2 build by pass group (`EffectPasses.onGroup`) and `--loads`
  lists the files that the sim parses inside the window with the phase and game time. `alloc_run --plain` runs a
  window for `alloc_sites` on the profile engine's `dartvm`, a JIT that boxes doubles that product code keeps unboxed:
  rank its other classes.
- Allocation rates come from `--verbose_gc` (headless: `sim_gc_bench.dart` for the sim and its snapshots,
  `route_plan.dart --build-from=<t> [--codec]` for a builder). Dart 3.13's allocation profile reports heap contents, not
  rates.
- Allocation by call site, weighted by bytes: the patched Dart VM's `--heap_sample_traces=<bytes>` (prismarine's
  `third_party/flutter_engine/README.md`, `dart/0001`) with `--no-inline-alloc` and
  `dart tools/profiler/profiler.dart alloc_sites <ws> <seconds> [out.json] [--clock=<file> --from=<t> --to=<t>] --once`,
  then `alloc_flame <out.json>` for a flame graph (prismarine's `docs/areas/profiler.md`). The report gives each
  isolate (`main`, `mcsm sim`, `mcsm plan build`) on its own. Headless: the profile out dir's `dartvm` (`ninja -C
  out/host_profile_arm64 dartvm` after `flutter/tools/gn --runtime-mode=profile --mac-cpu=arm64 --no-lto
  --prebuilt-dart-sdk --no-enable-unittests`) running a kernel of `route_plan.dart` (`dart compile kernel`) with
  `--no-dds --enable-vm-service --profiler --profile_period=1000 --sample_buffer_duration=60 --no-inline-alloc
  --heap_sample_traces=65536`. The project's native libraries come from a `dart build cli` bundle of the same tool and
  are preloaded with `env DYLD_INSERT_LIBRARIES=…`, since macOS drops the variable on the way through `/usr/bin/timeout`.
  The player: a profile build (`flutter build macos --profile` with the profile out dir as local engine and host and
  `--extra-gen-snapshot-options=--no-inline-alloc`), the flags through `MCSM_DART_FLAGS`, among them
  `--sample-buffer-duration=120` (the engine takes it only with dashes), `--clock=<run>/frames.jsonl` and a run that
  goes on past the window. The default buffer keeps only the last seconds of samples: a read with `--once` then lost the
  sim and the build isolate. A read every second kept a tenth of the bytes. With the longer buffer the samples of
  Ep102's courtyard added up to 1.38 of the 1.45 MB a frame of the run's own `--verbose_gc` log. A profile build is not
  a release one (its boxed doubles in `Quat.rotate` do not come back in a product AOT test of the same code): measure
  release effects with `--verbose_gc`.
- Boxing in AOT code: `gen_snapshot --deterministic --print-flow-graph-optimized --print-flow-graph-filter=<names,
  comma-separated> --snapshot_kind=app-aot-macho-dylib --macho=<out> --macho-object=<out.o> <app.dill>` (the release
  engine's `universal/gen_snapshot_arm64`; the kernel from the mirror's `.dart_tool/flutter_build/<hash>/app.dill`;
  through `flutter build --extra-gen-snapshot-options` the commas split the filter) prints each matching function's IL:
  a `Box(…)` before a `StaticCall` or `DispatchTableCall` is a double or integer allocated per call.
- The Dart heap on every isolate of the running player: a profile build on the self-built profile engine
  (`$MCSM_DATA/engine/flutter/engine/src/out/host_profile_arm64` with the profile shell patch: it draws S2, which the
  stock profile engine cannot) with `MCSM_HEAP_SNAPSHOT=<dir>:<t>,…` ([player](player.md)), replayed through the route;
  then `dart tools/profiler/profiler.dart heap_diff <a> <b>…` compares them by retaining path (prismarine's
  `docs/areas/profiler.md`). In the player's snapshots `#14`, `#15` and `#16` are the roots of the UI, the sim and the
  build isolate. For snapshots of 1 GB, compile the tool for the workstation:
  `dart compile exe --target-os=linux --target-arch=x64 --packages=.dart_tool/package_config.json $(dart tools/profiler/profiler.dart --path heap_diff)`.
  `heap_report` sums a snapshot's classes by retaining path and `$MCSM_DATA/evidence/mem5/scripts/garbage.dart` sums
  the unreached objects by class and holder (a snapshot holds every object, reached or not). `sample <pid>` gives native
  stacks (symbols from the engine's dSYMs or `--split-debug-info`).
- What the sim holds, by owner: `route_bench` headless under the VM service with `BENCH_FRAMES` and a replica fed each
  frame (`--mirror`) and `dart tools/profiler/profiler.dart heap_owners [--fields]` at chosen game times (`heap204.sh`). The
  launcher passes `--ours=mcsm,package:flutter_gpu` unless you give `--ours`.
- Memory over an episode: a playtest's `trace.jsonl` carries `mem` once a second (resident set, macOS footprint,
  Flutter GPU's bytes, the decoded-audio cache, the old space's use and capacity; [player](player.md)). A replay with
  `PRISMARINE_MEM_LOG=15` logs each isolate's census and `MCSM_DART_FLAGS=--verbose_gc` gives the Dart heap: old space
  after each mark-sweep is the live heap. `MCSM_FREE=off` keeps every release off (the renderer's loads, the sim's
  clips, chores and prefetches and the builder's agents) for an A/B of the releases.
- On the workstation's RTX the whole route replays under the headless shell with a sampler of the player's RSS and
  nvidia-smi's GPU memory (`$MCSM_DATA/evidence/mem203/scripts`: `run.sh`, `shell.sh` at 120 Hz, as a replay steps one
  route frame a display frame; `curves.py` and `census.py` plot runs against the episode's scene opens).
- A cut's or scene switch's hold to its first picture: the run trace's `switch` events and `tool/switches.py`
  ([player](player.md)); `tool/holdsplit.py` splits each hold of a replay by stage and isolate ("S2 switch holds by
  stage"); `$MCSM_DATA/evidence/holdperf/scripts/pairs.py` compares base and fix pairs.
- A machine with memory to spare stands in for a Mac in swap through a memory-capped scope:
  `systemd-run --user --scope -p MemoryMax=1500M -p MemorySwapMax=8G <command>`. A slice on a spinning disk makes every
  cold read a seek: read the slice once before such runs (`$MCSM_DATA/evidence/swload/scripts/warm.sh`). Its pages count
  against the reading shell, not the capped scope, which then pages its own memory only, as a Mac in swap does.
- A cold Metal shader cache: macOS keeps the cache per bundle id and a copy of the app under an id of its own starts
  cold (`$MCSM_DATA/evidence/swap1/scripts/cold.sh`).
- The preload schedule's coverage of each switch's and cut's first plan, headless: `route_plan <route>
  --slice=<episode> --at=<end> --passes=@none --draws=@none --schedule[=<schedule.json>] [--verbose]` on an S2 episode,
  `route_plan --route=<route> --slice=<episode> --at=<end> --schedule[=<schedule.json>] [--verbose]` on an S1 one
  (`--verbose` lists the files that it missed). The route's end is its last game second: a replay past it runs on
  without input.
- The main menu's backdrop: `MCSM_MENU_BACKDROP=on` with `--menu --menu-press=wait,…`; an unattended menu without
  presses opens the brightness calibration and does not mount the backdrop.
- Real-GPU Linux A/B runs on the workstation compare pairs on that machine only. The scripts in
  `$MCSM_DATA/evidence/perfws/scripts` run the player under a headless GNOME Shell at 3840 × 2160 (`shell.sh`) and
  sample each run (`run.sh`: the frame log, each thread's CPU and run-queue wait, iostat, pressure, nvidia-smi).
  `frames.py` and `threads.py` sum a run, `commits.py` counts the Wayland commits of a run with `WAYLAND_DEBUG=client`,
  `scale.py 1.25` sets the headless monitor's scale for its session, `key.py ff1b` leaves the overview that the shell
  starts in (mutter redraws every frame there), `sshot.py` takes the compositor's picture through its ScreenCast API,
  `cache.py` drops or warms a folder's page cache and `prof.sh` records perf of a window of a run
  (`kernel.perf_event_paranoid` at most 2).

### Diagnosing a long frame gap

| Signal | Cause |
|---|---|
| `loop.lag` ≈ the gap | the isolate was busy: look at the frame's sections |
| no lag and no Flutter frame | the OS or engine stopped frames (window visibility) |
| `load.*` | a lazy load |
| sim wait high, game phases high, no load | the sim's own frame, or a CPU-loaded machine |
| `loop.untimed` high | the UI isolate held outside our timed work (the tick, a record outside it, an idle collection): GC pauses inside a frame, Flutter's frame, timers, messages, the OS |
| `sim.tick` far above `sim.tickCpu`, the long phase another in each frame | the sim's thread was off the CPU: a collection of another isolate, the address space's lock while another isolate maps and frees large native blocks, or a loaded machine; an off-CPU trace of the scheduler's switches (`worst/scripts/s1t-trace.sh`) gives the thread's states and kernel stacks |
| `loop.untimed` high | the UI isolate held outside our timed work: GC pauses, Flutter build/layout (the panel), timers, the OS |
| gap well above the bars, nothing untimed | idle: display refresh, the GPU or the OS |
| a gap of 40–150 ms at a route's window resize | every full-size render target made again (~70 targets, ~200 MB); Flutter's frame queues behind our command buffer with the GPU idle; one long frame per resize, not play |

## Open items

- The frame pipeline and `takePicture` ("The frame pipeline" above) are measured on the RTX under Linux only. Not
  checked: the M2 Pro, Windows with its FIFO swapchain of three images, a scene switch's first pictures, the auto pace
  with `takePicture` and the latency to the screen, which is a display frame longer where a plan finished within one. A
  picture could show a display frame after its step again while the build, the record and the GPU stay well inside a
  frame, at the cost of one skipped picture at the change. `takePicture` keeps one presentation copy more at times.
- The UI thread waits on a mutex in the engine (`std::mutex::lock` in libflutter) about 15 times a second in Beacon
  Town, 1 ms at the median and up to 4 ms ("The RTX at 120 Hz" above). Neither frame-pointer nor DWARF stacks reach its
  caller. A perf of an engine built with frame pointers would show the lock, for an engine patch. Not built.
- The escape's `skin once` (S1's build): 10.5 to 11.3 ms of GPU in one frame of five at 787–800 s against 0.1 ms ("The
  RTX at 120 Hz" above), the escape's only frames over 7.5 ms at p99. Not traced to its cause.
- S1's GPU passes ("S1's GPU passes" above): the escape's frames on the RTX at 3840 × 2160 stay over 7.5 ms at p90
  (9.2 to 9.4) and p99 (12.7 to 13.8) with the occlusion pass's cells. On the M2 Pro at 3024 × 1890 they took 17.2 ms
  at p50 before the cells. Left in order: the escape's slow frames, single post parts of 7 to 13 ms whose work is 0.2
  to 0.4 ms, which need a GPU time per pass from the engine (timestamp queries), as `MCSM_GPU_PARTS` cannot rank
  passes on Metal; the occlusion filters (0.9 ms on the M2 Pro, 0.5 on the RTX). One pass for the resolve, the glow's
  composite, the depth of field's composite and FX_PostColor cannot keep the frames byte-identical as it stands: the
  depth of field's prepare reads the glow's composite, and the 8-bit targets between the passes round each step. Two
  merges remain open, the resolve into the glow's composite and the depth of field's composite with FX_PostColor,
  each of about 0.13 ms on the RTX, with the targets' 8-bit rounding done in the shader. Not checked: the cells on
  Metal and the M2 Pro (the build translates the shader to Metal), D1 against its reference, S2's windows, the Vulkan
  validation layer, Windows and the corpus. Plan buffers in device-private memory are checked on the RTX under Linux
  only. Not checked: the M2 Pro, Windows, the Vulkan validation layer and S2's windows, whose skin batch output and
  cascade arguments are such buffers too.
- The sim's frame store (steps 2 to 5 of the [ECS frame
  store](../superpowers/specs/2026-12-15-ecs-frame-store-design.md)): the replicas still apply the live agents, the
  attachments and the property delta, which the [step 4
  plan](../superpowers/specs/2026-12-15-ecs-frame-store-step4-plan.md) leaves for later with its reasons. A pose that is
  not over a skeleton still comes as a map, as the store holds no joint names for it. After a new store the build
  isolate and the UI wait for its first slot, at most a second. A checked store has poisoned the slots before the latest
  one. A checked run can then miss the first slot of a new store. Not checked: a checked real-time run, `MCSM_ECS=off`
  and `--plan-build=inline` with the sim on its isolate in the player, `route_bench --ecs-check`, Fred Town's real-time
  ms, S1 episodes other than Ep102's courtyard and D1, Windows, the M2 Pro and the corpus.
- The UI thread's record (above): what is left of the escape's tail is the walk of S1's main and occlusion passes of
  about 1,000 draws a frame. The first record of a draw new to the runner at a cut takes about 20 µs in
  `_makePulled`'s string keys and maps. A walk of only the changed draws needs members and buckets that do not move by
  place. A draw made anew in every frame makes its pass walk: the glow over draws with the camera's axis in their block
  (`look_post_plan.dart`), the water's texture swaps and the sign posts' texts. Beacon Town's record is mostly the
  engine's replay of kept draws and the NVIDIA driver. An engine patch that keeps the descriptor sets of a kept record
  across frames, or replays a kept pass as one secondary command buffer (patch 0052), would cut it. Neither is built.
  The driver's calls are not counted yet. Rows with two records make the 90th percentile of Beacon Town at times.
  Not checked: the M2 Pro, Windows, the Vulkan validation layer, the corpus, windows other than the escape and Beacon
  Town and D1 against its reference (the captures were against main's).
  attachments and the property delta. The [step 5 plan](../superpowers/specs/2026-12-16-ecs-frame-store-step5-plan.md)
  designs their move into the store and leaves it for later, as it gives no milliseconds. A pose that is not over a
  skeleton still comes as a map, as the store holds no joint names for it. The poses are written at the extraction, not
  at the poses pass: the render step's late mix of a held skeleton refills a recorded pose in place. An anchor that
  moves and comes back within a frame is in `Anchor`'s change log, which the build's change walk visits once more. The
  build isolate's reader still holds the slot of each snapshot that it has not applied. A plan of more than about five
  frames still makes the sim go without slots, now with no whole write after it. A reader of prismarine_ecs cannot let
  go of one kept slot without binding it. `alloc_check` gives the escape's sim 1.2 and its build 0.9 KB a frame more
  than main, which is not traced. After a new store the build isolate and the UI wait for its first slot, at most a
  second. A checked store has poisoned the slots before the latest one. A checked run can then miss the first slot of a
  new store. Not checked: a checked real-time run, `MCSM_ECS=off` and `--plan-build=inline` with the sim on its isolate
  in the player, `route_bench --ecs-check`, S1 episodes other than Ep102's courtyard and D1, Windows, the M2 Pro and the
  corpus.
- The pulled passes' kept rows (prismarine `instancetables`) are measured on the M2 Pro only. Not checked: the RTX 4060 Ti
  under Linux and Windows, the Vulkan validation layer, the corpus and S1's montage. The next steps of the [scene
  instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md) are not built.
- The sim's movers phase in crowd scenes (above): the skeleton mixes stay most of the tick. S1 mixes every skeleton
  each frame. GameApp.exe's mixes of hidden and off-screen agents' skeletons are not traced, and Sky City has 10 hidden
  characters among its 58 posed skeletons. Not checked: a real-time pair on the player, the RTX, D1's frames, events
  and audio (8 GB of disk free), the corpus and the snapshot bytes before and after.
  under Linux and Windows, the Vulkan validation layer, the corpus and S1's montage.
- The local lights' kept casters and the main pass's rows (steps 2 and 3 of the [scene instance
  tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md)) are measured on the M2 Pro only. Not
  checked: the RTX 4060 Ti under Linux and Windows, the Vulkan validation layer, the corpus and windows other than
  Beacon Town, Fred Town, the cliffs and the office.
- The skin tables in place, the moving agents' kept draws and the shared rows of the pulled passes (steps 6 and 4 of
  the [scene instance tables](../superpowers/specs/2026-12-14-scene-instance-tables-design.md)) are measured on the M2
  Pro only. Not checked: the RTX 4060 Ti under Linux and Windows, the Vulkan validation layer with the shared rows, the
  corpus, S1's montage, captures with fin and windows other than Beacon Town, Fred Town, the cliffs, the office and the
  courtyard. `route_plan --replica` builds about nine draws a frame fewer than the sim path in Beacon Town at 441 to
  450 s, which is not traced. Steps 5 and 7 are not built.
- The sim's allocation cuts of `fix-simalloc` are measured headless only. Not checked: a release player pair with
  `--verbose_gc`, the corpus, episodes other than Ep102, Ep201 and Ep204 and D1's frames (its fingerprint and plan
  digests were). Main and the branch both fail `route_bench --mirror` on the Witherstorm route at 678.7 s
  (`obj_chestEllieInteriorA01`'s anchor, local and world in the replica), which is not traced.
- Collections after a start or a switch ("Collections and the frame graph"): the starts of Beacon Town and Fred Town
  still promote 0.7 GB of JSON that dies after two young collections in their first nine seconds, where main promotes
  1.4 to 1.9 GB. Left of the sampled decoding: the UI's mesh heads for the GPU, which `MeshStreams.parse` decodes whole
  for a small header, the material descriptions (`SliceMaterials.withLooks`), the sim's mesh bounds
  (`DrawnAgents._boundsOf`) and the particle files. A worker pool that starts an isolate for each job reads the slice's
  overlays and its caches again in each one. Not built: a compact form of the agent entries' value origins (an Expando
  entry and a path list per container of a decoded entry), of the chore resources' property maps and of the clips'
  samplers. Not checked: the RTX 4060 Ti, Windows and Linux, the corpus, a start from the main menu's save, the build
  and UI isolates' own heaps (a profile build's heap snapshots), episodes other than Ep101, Ep201 and Ep204, the menu's
  sound prefetch with the banks' text records, the final branch against main within one round (its runs came in a third
  round) and the cut heads under route_bench's fingerprints, which replay without the preload's workers.
- The parallel scavenger's workers wait for each other at its barriers, about a third of a steady scavenge on the Mac.
  The VM gives its tasks to the threads that are stopped at the safepoint, which can be a background job's thread at
  its lowered priority. A Dart patch could keep the tasks off threads below the caller's priority or take fewer workers
  when few objects survive. The engine could accept `--scavenger_tasks` in release builds for a test. Not built.
- A round of compaction leaves its pointers in the store buffer. The VM's next check then evacuates the whole new
  space (10 to 50 ms on the RTX). A Dart patch could keep the round's limit of the buffer until the next young
  collection, which keeps only the objects that still point into new space. Not built.
- Not checked with these changes: the RTX, Windows and Linux, the census again on main and the owner's play from the
  main menu with Developer Options off, which keeps no review ring.
- The builder's allocation cuts of `fix-zeroalloc` are measured headless only. Not checked: a release player pair with
  `--verbose_gc` on the same windows, the gate's run time of `alloc_check` on a loaded machine and the Fred Town
  snapshot after a change of the snapshot format (the window then replays from the route's start, about 6 minutes).
- Ep102's Redstonia courtyard (`adv_ellieCourtyard`) on the owner's RTX 4060 Ti under Windows at 3840 × 2071 and
  120 Hz. Its CPU stages are light there (the owner's `--profile` of 0.4.10, `$MCSM_DATA/evidence/cpu0411/rtx`: record 2
  to 3 ms, build 4 to 5 ms, sim 3 to 4 ms) and its GPU's own time is 12 to 13 ms at the median and 15 to 19 ms at the
  90th percentile, about 56 pictures a second unpaced. A replay looks faster than play because it leaves pacing off and
  steps a recorded frame each display frame. The pacer of 0.4.10 held 30 there for 14 minutes; 0.4.11's holds 40 and
  tries 60 (frame pacing above). GameApp.exe draws the same courtyard in about 3 ms a frame under Wine on the
  workstation's RTX ("The originals on the RTX under Wine" above). Not checked: the courtyard under Windows with
  0.4.11, the GPU's own time per pass at
  4K, and whether the late steps at every rate come from the raster thread lagging behind long GPU frames (trace with
  `MCSM_FRAME_LOG`).
- The build's parts ("The build's parts by scene"): what is left in Beacon Town follows the posed agents, the view
  and the scene more than the changes. The rigs' volumes pose about 42 members a frame for 2 drawn rigs (9 % of the
  build isolate), whose posed joints the skinning reads too. About 900 kept draws are checked a frame, each with its
  agent's frame, its skinning place and its roles (meshDrawPlan 13.5 %). A pass that keeps its draw list while the
  agents' frames and the frame-wide inputs hold would leave only the registrations. The scene box walks every agent
  and finds the caster groups through maps by agent and mesh (6 %), numbers by run would remove the maps. The lights
  walk every agent (4 %). The frame source's walk (3 to 7 %) and the snapshot's apply (4 to 7 %) are the replica's,
  which step 5 of the ECS frame store replaces. What is left of S1's build is in "S1's build" above. The escape's
  state of the sim store without free slots (above) is not traced to its cause. Not checked: Windows, the
  M2 Pro, the Vulkan validation layer, the corpus, Ep204's cliffs, Ep205's office, S1 scenes other than the escape
  and the courtyard and a replay with packed poses in `route_plan`, whose sim keeps poses as maps.
- S1's build ("S1's build" above): the second round's cuts and the census windows on main are measured on the
  workstation's RTX under Linux only. Left: the frames in which agents come into view (Ep106's 1,105 to 1,108 s, up to
  9 ms under perf), whose agents' and shadow draws are made new and whose skin once reads a rig's glb and decodes its
  JSON in the frame for each new primitive. A read of a scene's rigs off the frame, before their agents first draw,
  would take 1 to 2 ms off some of those frames. The rest grows with the agents in view. Sky City's build of one plan
  reaches 7.6 to 10.4 ms at p99 in the rounds above, the agents' draws of its posed skeletons, in frames in which the
  sim's tick is slow too. Not checked: Windows, the M2
  Pro, the Vulkan validation layer, the corpus and the census's S1 windows other than the escape, the courtyard, the
  Town Fair, D1, Ep106's 1,090 and 3,745 s, Ep105's 1,072 s and Ep101's 2,856 s.
- The change-driven S1 build (above) leaves the build of each visible agent's kept draws: each set's blocks given to
  the frame by role, its steady marks and the agent's lists. An agent whose texture flipbook keys move in each frame
  reads its look again and makes its draws again (10 agents a frame in Ep105's new world): its look could stay with
  the builder's constants by the look's texture epoch. Also left: the shadow passes' receivers, casters and occlusion
  draws walked by set each frame, the particles, the UI views, the outline hulls' draws made each frame and a scene's
  first frames, which read meshes, rigs and fonts in the frame. Not checked: the RTX 4060 Ti and Windows, the census
  windows other than the mansion and the escape in real time, the player's build by stage (a `sample` of the
  release player came back without stacks) and Ep108's arena walls, the scene with toon outlines.
- Beacon Town's free walk under Windows with 0.4.11 and engine prismarine16 (the record section above was measured on
  the workstation's RTX under Linux). Not checked: Windows, the record after prismarine16 on the owner's machine, the
  Mac under load with prismarine16, S1's Town Fair and Ep101 montage with shared frame tables, and engines without
  0051 (the runner keeps 512 places there; checked only by the fallback's code path).
- The present mode on Windows for the courtyard's shake. The owner's live run of 0.4.9 in MAILBOX mode
  (`$MCSM_DATA/evidence/owner-dumps-1213/dump-10`, the camera shaking over the whole segment) took 634 steps of 8.3 ms,
  609 of 16.7 ms and 95 of 25 ms in 18.4 s. Engine patch 0050 of prismarine15 presents in FIFO mode
  ([engine](engine.md)). The A/B runs on the owner's RTX before the release that takes prismarine15, on one build, in
  back-to-back pairs with the load noted.
  - Shake: play from the dump's save (`_saveslot1_checkpoint2` of ep102_male) through the courtyard's pans twice, once
    with `PRISMARINE_VK_PRESENT=mailbox` and once without. Take a dump at the same pan each time. Compare what the
    owner sees, the steps of each dump's `route.jsonl` and a PresentMon capture of each run with its present mode and
    the time between display changes. FIFO should hold the steps on one divisor with few longer steps. A replay of
    `dump-10/route.jsonl` from `--start-at=t:11.875` in both modes checks the show times alone, since a replay keeps
    the recorded steps.
  - Input latency: in both modes, film the screen and the keyboard at 240 frames a second over ten presses of the key
    that opens the pause menu, or read PresentMon's time until a present is displayed. FIFO should add 0 to 8.3 ms at
    120 Hz and more only when the GPU runs past the refresh.
- The pace of 0.4.11 in the courtyard on the owner's RTX, not run there (the workstation's GPU was in use): a live run of
  `$MCSM_DATA/evidence/pace0411/routes/courtyard-live.jsonl` with `--profile` should hold 40 for most seconds after its
  first windows. On the M2 Pro at 1920 × 1080 under load 5 to 18 the courtyard's GPU took 22 to 35 ms and both 0.4.10
  and 0.4.11 held 30 (98 % and 96 % of 180 s, one and three one-second tries of 40; `runs/base1`, `runs/fix1`). Not
  traced: why a step comes a display frame late after a long GPU frame while its tick's own work is under 1 ms. The
  engine's frame timings on the RTX show the raster thread over 8.3 ms in 16 % of frames (FIFO) and 13 % (MAILBOX);
  an `MCSM_FRAME_LOG` run there would show whether the UI's frame waits for the raster thread.
  - The run log gives `swapchain: FIFO, 3 images` for the default and `swapchain: MAILBOX, …` for the comparison.
- The steady memory after the cuts of 0.4.6 ([Memory](#memory)). Not checked: a pair of the glibc arena limit at quiet
  loads on the RTX (other agents' players ran beside every run; the frame gaps of Beacon Town and the cliffs moved both
  ways), other values than four arenas, Windows with engine patch 0048, a release with 0048, D1 and the captures on
  Windows. Left as they are: the root layer's 4x MSAA colour and depth-stencil of the Vulkan embedders (255 MB at
  3840 × 2160 on NVIDIA, which has no lazily allocated memory; without MSAA the UI's edges would change), the shader
  bundles that the engine copies (about 85 MB) and the decoded-audio cache's 256 MB. The migration to format 7 cooks
  S1's pools of the new form ([pipeline](pipeline.md) "Formats and migrations"). On a copy of the Mac's live folder
  Town Fair's pool went from 454 MB inflated to 21 MB. The player's peak footprint from the fair's load to 712 s
  of route ep101-A on the M2 Pro went from 2,876 and 2,921 MB to 1,897 and 1,905 MB in two rounds, with the same GPU
  memory after the load (`data/evidence/recook/`).
- The frame's allocation after S1's builder cuts ([Allocation](#allocation)): S1's windows still allocate 1.5 to 2 MB a
  frame against S2's 0.4 to 0.5. The draws that stay new objects after the particles' kept draws, headless over the same
  windows: at the courtyard the narrator's linear depth draws (3.8 a frame, `linear depth Narrator…`) and the crowd's
  skinned draws (about 0.5 a frame in each of the shadow, occlusion and main passes); at the Town Fair the crowd's
  skinned casters (8 a frame), their occlusion and main draws (5 a frame) and the stage's water (1.4 a frame in three
  passes), whose flipbook a chore swaps every 2 to 8 frames. A texture bound by frame role would keep the water's draws.
  No text draw was new in these windows. `DrawKeep`, which keeps the linear depth draws, keeps a draw whose geometry has
  streams, as a skinned one has, only while the geometry is the same object. The draws by role go without a record: an
  indirect draw whose arguments and vertices are at places of the frame table would let the engine send them again. A
  posed agent's bounds (a map of records each frame), the per-frame lists of `_scenePasses` and `_pass` and the look
  values' reads are the next of the builder's sites. The sim's and the UI's shares in S2 are flat (no site over 0.006 MB
  a frame): the snapshot's forward copy to the build isolate and the audio bridge's doubles are the largest. Not
  checked: the RTX, Windows, the corpus, S1 episodes other than Ep101 and Ep102, S2 episodes other than Ep201 and Ep204,
  the runner's own allocation by site in release and the particles' kept draws in a UI view or a render texture's view.
- S2's draws outside the pulled passes ([spec](../superpowers/specs/2026-12-11-s2-pulled-draws-design.md)). The local
  lights' shadow maps draw pulled. Left: the cinematic shadows (`cinShadow <n>`, 10 to 31 skinned draws of
  `depth/prez` a frame, about 0.1 ms of the M2 Pro's record), which need `depth/prez` with `PULLED`; the spec's census
  saw only the app's `depth/prez` forms there and no library pre-Z form, but no sweep of every S2 episode was run.
  The cascades' skinned casters (12 to 58 draws, left to their records). One prepare and one cull for a group of
  local shadow passes: a kept prepare costs about 30 µs a pass, 0.3 to 0.5 ms a frame at Fred Town. Each face as a
  draw's data in place of a bucket per face. The passes of one draw, the atlas mips (29 to 62 passes, 0.4 to 0.9 ms of
  the M2 Pro's record), HBAO and post. Not checked for the local shadows: the GPU's own 90th percentile at the cliffs
  in play beyond five pairs on the M2 Pro (0.9 to 1.8 ms higher in three, level or lower in two, level in the replay
  bench), the GPU's own time on the RTX with a working Vulkan swapchain at 3840 × 2160, Windows, the tablet's Intel GPU, S2's episodes beyond Ep202, Ep204 and Ep205 in real time and
  a long session's memory.
- Kept draws with the Vulkan draw records (prismarine's `retained-2`, engine patches 0043 and 0044). Not checked:
  Impeller's unit tests of the patches (no test build on either machine), the Windows and Linux arm64 builds of the
  patches, S1's fair and the cliffs at the 90th percentile beyond two rounds on the RTX next to another agent's jobs.
- The plan codec's messages between frames and passes found by name: not checked are the record ms on the RTX at a
  quiet load (the pairs ran next to a corpus run at loads of 13 to 52), the windows beyond Fred Town, Xara Town, S1's
  fair and S1's chasm in real time, and the memory of a long session. The writer keeps a slot per pass name and lets go
  of a slot's pass after 30 messages without it.
- Next in the ranking (perf samples on the RTX at 4K, perf-9 on prismarine9): an agent whose keys' version moves each
  frame has every key that its draws, materials and emitters read read again and compared (`_AgentKeys._holds` under
  `_agentKeysIn`, 7 % of the build isolate in Ep205's tower office; `EmitterKeys.readsSame` 1 % at the damaged town),
  most often for a chore's key that none of them reads. A property set that tells which of its keys changed since a
  version would let these reads stay kept. S2's particle step is 13 % of the build isolate at the damaged town, the
  emitters' placement 2.2 % in it. The frame source's per-agent update is 4 % in both isolates there, a third of it
  each agent set's deep version. The rig shadows' volumes pose every moving member's bones each frame (`rigVolume`, 6
  to 8 % of Fred Town's build isolate); posing them through the meshes' own palettes, whose rows the draws ask for
  later, measured no gain and was dropped. The sim's pose delta packs each changed pose into the pose store
  (`PoseStore.writeAddress` under `AgentWorld._posesTo`, 3 to 5 %). The S1 builder's agent draws are 48 % of its
  isolate (caster corners 8 %, joints 6 to 9 %).
- S1's montage of Ep101 still records ~15 ms a frame on the RTX's UI isolate (frames over 20 ms: 34–44 of 168). Its
  ~1,000 buckets break at every change of texture array between consecutive flower blocks: a bucket costs about 8 µs on
  Vulkan, where every draw writes a descriptor set. The runner's pulled prepare (~3.6 ms a pass at ~2,170 rows) runs in
  full every frame: S1's MaterialParams is a frame role, which made its rows not keepable. The montage's particles and
  water are new draws every frame. The pulled passes' kept rows write only the rows of new draws and the role
  rows. The montage with them and with the buckets' tables of 8 places is not measured.
- Ep205's switch holds on the RTX with the one shader set (`fix-shaders-next`, the plan's E3): no switch of the
  owner's run loads a mesh, texture or pipeline in its frame, and with the quiet that starts at the switch's frame
  (`RenderHost.switchAsked`) the tower office holds equal to or shorter than on main: 633 ms against 666 to 683 in two
  rounds at a load of about 2, and 1,150 to 1,165 against 1,116 to 2,024 in two rounds at a load of 4 to 16, each pair
  run back to back (`$MCSM_DATA/evidence/officehold/holds1_table.txt`). Not checked for that change: other episodes'
  switches whose open predicts a scene, S1, the Mac and Windows; the D1 reference and the corpus (it changes when
  background warm-ups list, not what a frame draws). The listing of a predicted scene costs the build isolate more
  in the player than headless (Beacon Town's first agent 140 to 373 ms in the office's hold against a whole office
  listing of 248 ms headless AOT), not traced.
- Synchronous reads of game files remain in the asset paths: GLB headers and JSON chunks (`GlbSource.of`, the look's
  `_Glb.read`), KTX2 headers, the material sidecars, one whole KTX2 (`Ktx2.fromBytes(f.read(rel))` in mcsm_look_scene's
  `assets.dart`) and the shader bundles. A packed overlay is mapped, so each is a copy from the mapping, but a cold page
  waits on the disk, which on an external disk or the workstation's HDD stalls a scene switch. After the shader work
  (the owner, 2026-12-04): list every synchronous read reachable from the UI isolate or a scene switch, make those
  asynchronous and add a lint against new ones in asset paths; settings files stay synchronous.
- Engine patch 0041 (prismarine's `fix-linuxcpu`) is not in an engine release. The library built for the check is in
  the workstation's agent folder `linuxcpu/engine-vsync/`. Not checked: its unit test `VsyncOnPeriodGrid`, since no
  machine keeps a Linux unit-test out dir; the TV at 119.88 Hz with variable refresh; a move between monitors; X11; the
  pacer's `VsyncInterval` in a real run on any platform (unit tests only).
- The Town Fair's frame after the build work (perf samples of every thread at 120 Hz on the workstation, loads 20 to
  36): the build isolate's agent draws are 44 % of its samples, the caster boxes 11 % (the joint chains of the caster
  palette most of it), the shadow passes 19 % and the plan writer 11 %; map lookups by agent name and block are 12 %
  spread over many callers. The UI isolate's pulled record and prepare are 35 % of its samples, the engine's Vulkan
  binds and driver about a third of that. Not measured: the real-time frame on the workstation, whose load stayed at
  20 to 36 through every run.
- On the workstation the player's own Dart work costs about twice the Mac's at the same moment with the same work. At
  the Town Fair (690–712 s, about 1,800 draws and 9,700 plan ints on both) the UI record took 6.8 ms p50 on the M2 Pro
  at 1080p and 13–21 ms on the 5800X at 4K, by the machine's load. No thread runs niced or `SCHED_BATCH` while the
  game plays. The run-queue wait of the UI thread stayed under 2 % at a load of 8. The cores ran at 3.6–3.8 GHz.
  The UI thread ran at 0.85–0.94 instructions a cycle at loads from 6 to 24. Old-space rounds ran back to back on
  the workstation (3 to 57 in 22 s) against 1 on the Mac. Two Dart workers marked at about 70 % of a core each, but
  turning the rounds off did not make the stages faster under the same load. Not settled: a quiet pair on the
  workstation (other agents' players and a Wine oracle ran through every run) and the same headless work on both CPUs.
- Linux on the owner's TV is not checked with prismarine4: its 120 Hz with variable refresh, the pictures that reach the
  screen (count the subsurface's commits), HDR on and off, MAILBOX against FIFO for judder, the menu and Ep201 against
  the headless numbers at scale 1.25. Not checked either: X11 (the GL path's opaque texture), the arm64 and debug builds
  (built only), pointer positions at a fractional scale by hand, a window moved between monitors of different scales,
  the pacer at 120 Hz (its slowest rate is every fourth display frame, 30 a second) and the Linux GPU's time per pass at
  4K (Ep201's GPU p50 is 67 % at 54 pictures a second). Stable 60 at 4K is not reached; the UI isolate, the workers and
  the GPU are next.
- The workstation's game folders are on its spinning disk: a cold Ep201 start holds its first switch 16–17 s against
  3 s warm and 5.6–5.7 s packed. Not decided: an SSD for the game folder there (the SSDs are the owner's).
- Packed overlays: the packed player makes 2.6 times the read calls of the folder's on the workstation, which costs no
  time warm. Not traced: which reader makes them. Not checked: a cold start on the Mac, Windows, the routes of episodes
  other than Ep201 and Ep205, S1 and the first `Archive.holds` of a game folder with every episode packed, which reads
  each other episode's central directory once a process (about 0.1 s each on the Mac).
- The preload schedule and the predictions it drives (the streaming spec's steps 1 and 2) are not checked for: Ep203 and
  Ep204; captures (a capture makes no scheduler and predicts nothing); S1's predictions with the second slot and S1's
  holds on the RTX; the Mac with memory to spare; the end of an episode whose pause menu was not shown (only the pause
  menu's script leads to the key art ahead and at the end the episode's last scene asks for it about 4 s before its
  switch, which leaves that key art to be made ready in its hold); a scene that `ScenePreload` asks for before the game
  added it, predicted from the horizon (no log line shows it in the replays); the run trace's bytes held ahead by kind.
- Not measured for the holds: the split of a mesh's or texture's load into its file read, decode and upload (the
  runner's tally times them together); the exe's wall-clock hold at a switch (its frame time is clamped at 0.1 s); the
  exe's file reads; a cold Vulkan pipeline cache against a warm one; a memory-capped scope on the workstation; S1 on
  the RTX; Windows; Ep203 and Ep204.
- The open's sim ticks are most of an in-episode hold: the Lua itself, the autosave's copy of every saveable runtime set
  and the chores and clips that its Lua picks at the open (the streaming spec's step 8). The build isolate's first plan
  of a scene costs about ten times a steady one. The parse jobs' garbage stops every isolate: off the group means a
  separate isolate group or native code (the streaming spec).
- The main menu's live backdrop (`adv_keyArt201` in a hidden session under the menu, `MenuBackdrop`) shows 11.4 s after
  its open on the Mac in swap. Its first plan is made ready before its record (`RenderHost.firstFrameFirst`: 1,194
  draws in 0.61 s, in steps of 4 ms of the UI isolate, `FrameRunner.prepare`'s `stepMs`) and the background warm-up
  lists the rest after the switch (`FramePlanMaker.markSeen`). The rest is the sim's boot of the scene (about 5 s;
  the tick that adds the scene 3.3 s headless), the first plan's build on the build isolate (2.2 s, its meshes read
  there for the first time), the UI's apply of the scene's add (2.0 s) and the first plan's making ready (0.6 s). S2's
  loading screen covers the menu's start until the backdrop's first picture ([player](player.md) "The main menu"):
  from the app's launch to the menu with its backdrop moving takes 11.7–15.9 s on the Mac in swap, with the still key
  art 0.9–1.0 s. The backdrop adds 2.3–2.4 GB to the footprint, 0.75–0.80 GB of it Flutter GPU textures and buffers. It
  gives way at the critical memory level or, where the OS gives it, under 2.5 GB available. A snapshot of the booted
  menu restored in place of the boot showed the picture 4.6–6.4 s after the open; it is not kept (the loading screen
  covers the start) and it is an input to the streaming spec.
- Parsing meshes, shader records and shader shards on worker isolates (`Isolate.run`) to take them off the UI isolate
  was tried and reverted: the workers share the UI isolate's isolate group and their allocations brought collections
  that stopped the UI isolate (the recap's hold 1.0 → 2.3–2.8 s of warm-up). Such work needs an isolate group of its own
  (`Isolate.spawnUri`, the bytes sent as transferable data) or native code.
- S2's main pass draws in pulled form with the Mesh programs merged per lighting key and surface flags, the only form
  of S2's main pass since 2026-11-29, its GPU cost accepted ([decisions](../memory/decisions.md)). On the Mac (Ep201,
  the replay bench at 1920 × 1080, load 7–8) it costs the GPU ~0.3 ms at 300 s (GPU p50 5.36–5.38 ms against
  5.07–5.10 from the records; the main pass 1.099 ms against 0.777) and in the title shot the record's p50 is 6.3–6.9 ms
  against 4.7–5.6. Capping the
  merged groups at 4 materials did not lower it (1.150 ms): the cost is the programs' form (the switch over its members,
  registers for the heaviest), not their membership. On the RTX 4060 Ti under Vulkan (2026-11-29, 300 runs, two rounds)
  the GPU cost does not show (2.05 ms against 2.01–2.04 at 300 s) and the record costs +0.1 ms at 300 s and +0.4–0.5 ms
  at 381 s. 1,629 of Ep201's 2,060 merged programs read no flag at run time, 354 read two and 77 three. Next: the merged
  programs' own cost on the Mac's GPU by their compiled code and its counters and the record's extra CPU time.
- What still grows over Ep205's route (`$MCSM_DATA/evidence/memeat`, `d6.txt`; the live heap ~0.8 GB, in steps at scene opens that stay: towerPrison +0.2,
  towerOffice +0.3 GB and ~0.3 GB at Fred Town's first crafting-station close): the property sets that the sim and its
  replicas do not drop (closed scenes' `runtime:` and `agent:` sets, 30,000 and 6,500 per store at 3,700 s; the
  replicas keep every set they were sent; the exe's own handling of them is not traced), the decoded manifest entries
  on each isolate, the build isolate's memos of agents a close did not forget, its kept mesh draws per shadow pass (a
  mesh keeps a draw per local light's face and rig shadow pass that ever drew it, `_MeshBatches.kept`, until the scene's
  close) and the pulled G-buffer's cooked pools of scenes no longer open. The sim's share is small (`heap_owners`
  headless, 700 → 2,100 s); the steps on the UI or build isolate need a profile player's heap snapshot.
- Still kept for good: the decoded manifest entries and the runtime property views on each isolate, the renderer's
  role views (one per frame role, small). The sim's caches of scenes read ahead and not opened (heads, props) are not
  given back.
- A replay holds its whole route decoded (`InputReplay`, ~100 MB per hour of route); a live run does not.
- The owner's growth on Windows with 0.3.0 (the main menu at 10.3 GB and 0.8 MB/s, free walk at 3 to 13 MB/s and frames
  down to 16 fps) matches a renderer kept per session and per open of the menu's backdrop ("Memory"): a conversion
  beside the menu opens the backdrop again when a season's first episode arrives, the look changes or a balance ends.
  Not measured: Windows itself, sessions of hours, the backdrop opened again by a conversion's balance and look change,
  and a run whose Enlighten duster results change every frame.
- The shader shards that a closed session loaded stay registered in Impeller's shader library, each with a Metal library
  or a Vulkan shader module, and so do the pipelines made from them in Impeller's pipeline library. Each cycle of the
  main menu and Ep201 adds 46 Metal libraries and about 16 render pipelines on the Mac, which hold less than 1 MB, and
  about 5 MB of the driver's memory for shader modules on the RTX. An engine patch could unregister a released shard's
  functions and drop their pipelines once the GPU has finished the session's last frame. Engine patch 0047, which
  frees the command buffers of Impeller's recycled Vulkan command pools, is in no engine release yet. Until it is,
  the RTX keeps about 40 MB of the driver's memory a cycle. Not measured: Windows, where a session's end calls the
  UCRT's `_heapmin`, and S1 on the RTX.
- Pipelines are one per shader pair and mesh (~2,700–4,200 after Ep203's first maze's release): keyed by vertex layout
  instead, far fewer would do.
- On a 16 GB Mac in deep swap the cut and switch holds of a long session are paging, not loads: the owner's Ep205
  playtest (run 20261122-122038, `$MCSM_DATA/evidence/cutperf`) had about eleven stalls of 2.5–6 s with the player's
  footprint at 6–7 GB and its resident set at 0.1–1.1 GB. A fresh player holds the terminal montage's switch at 2140.6 s
  in 0.50–0.52 s. The releases do not cause it: with `MCSM_FREE=off` the switches take the same. In a
  1.5 GB scope on the workstation every stage of a hold grows alike. The snapshot shadow adds to it: a second game of
  its own (~0.8 GB resident) whose schedule writes a snapshot at a scene open or a held frame, which is a cut (capped,
  cuts p50 162 against 83 ms and up to 7.4 s against 1.5 s with and without it; [decisions](../memory/decisions.md)
  "State snapshots"). Its cost is its resident memory, not when it works. Snapshots made from the route after the run
  would not cost a live run.
- S2's scene swaps under 100 ms ([spec](../superpowers/specs/2026-11-19-scene-swap-design.md)) are not reached. The
  floor of `adv_beaconTownDamaged`'s open is the game's setup in its tick, 162 ms of CPU; the UI then waits ~65 ms for
  the frame's snapshot of ~2,000 new agents' property sets. The episode's first scene from the boot is a load. A new
  game's first scene from the menu holds 100 ms; what is left there is the open's tick (~85 ms), the build isolate's
  first plan and the states no listing made (translucent variants the game's setup changes, UI views, a particle:
  4–15 ms each).
- With a cold Metal shader cache (after a build that changed the shaders, or a first launch) each new pipeline state is
  a compile on the UI thread (of those over 8 ms: median 29, p90 64, at most 158 ms; after a build single ones of
  440–750 ms). Stage 5 moves that cost from the switches into play, one state a frame while the next scene is
  predicted. Nothing short of the engine's prewarm without a wait (a pipeline state made on its compile threads) or a
  Metal binary archive ([engine](engine.md) "Open items") takes them off a frame.
- S2's scene loads: Beacon Town's add stays on its frame (the owner's decision): the agents' setup and their material
  runtime sets are game state and stay in that tick, where the exe adds it over ~10 s in the background. The recap's
  hold against the exe's blocking load of 1.3 s: its warm-up can start only once the draw answer brings the recap's
  camera. The caves' adds (the tunnels from Beacon Town, CaveWonders from the tunnels) take the same read-ahead and are
  not measured in real time.
- Ep201's crowd shots at 50.7 s and 64.3 s (30 and 10 characters made visible at once) hold 40–150 ms: the first frame
  builds their draws anew and records ~860 first-recorded draws with new render targets (four rig shadow maps, the
  glow mask and the motion target). Building and recording the hidden characters' draws at the boot hold (1,980 draws)
  did not shorten that frame: the main pass and the G-buffer draw pulled and the ~830 draws still new at the cut
  (local-light, cascade and rig-shadow casters) follow the shot's own lights. Not checked for the switches and crowds:
  other episodes, the inline sim (`--sim=inline`), a snapshot's restore inside a scene's last cut, Vulkan and the
  workstation. Not checked for the kept draws and rig slots: S1's frames beyond the codec's tests, the GPU memory of up
  to 16 rig targets (2 MB each), why the 64.3 s shot's ~760 draws are all new and a picture after a rig loses its slot
  to a 17th.
- Listing a prediction faster: the key art's whole listing (17,202 draws) takes 4.0–4.2 s of one core headless
  (`route_plan --list-ahead=adv_keyArt201.scene`), about a thousand frames in 2 ms steps. Listing it within a 2 ms
  budget left ~6,500 of its draws to its switch and was not kept.
- The heavy S1 scenes (late October measurements on a loaded machine, before the renderer merge): sim-bound TownFairHall
  (+Redux), TheEndMansionLab, the portal rooms and SorenCourtyard 104 (the heaviest sim, ~7 ms p50); UI-bound TownFair,
  WildernessTile and the Ellie scenes; the recaps load-bound. A fresh per-scene measurement on a quiet machine is due
  ([goals](../memory/goals.md)). The Lua stack boxes every number, a cost in the heaviest sim scenes.
- The move of the Lua VM to `prismarine_lua` left the headless sim 1–2 % slower at the frame's median, with the same
  results and the same allocation (`route_bench` over 300–600 s on the workstation: Ep202's `game.total` p50
  2.22–2.29 ms against 2.27–2.32; ep104-A's 1.87–1.90 against 1.89–1.94). The difference is in `g.render` (+0.03 ms),
  which runs no Lua. `g.movers` adds 0.01 ms. The VM alone is not slower on S1's profile. The guess is the code layout
  of the AOT build; the next performance run checks it with a CPU profile of the two builds.
- S2 at the play window is held by the GPU. The picture, not the exe's pass layout, is what must match
  ([decisions](../memory/decisions.md)): the levers are the passes in shapes of our own with the same pixels (the
  own-renderer design's R3, [spec](../superpowers/specs/2026-11-11-own-renderer-design.md)). The depth reduction reads
  the stencil through `stencilCopy`'s own pass (0.2 ms), which stencil texture views would remove ([engine](engine.md)).
- HBAO's lower presets (1–2, 4) need the exe's 1× and 2 × 2 paths, which are not built; presets 6 and 7 run on the
  built 4 × 4 path.
- Allocation, next: the rest of the preload jobs' parse garbage (a chore's and a sidecar's object graph), the rest of the
  sim's snapshot as flat records (the property delta, anchors, the snapshot object and the UI's forward of it), the
  chore engine's property mixes as typed slots (each mixed value a new boxed double or list), Lua vectors as one object,
  the builder taking the sim's snapshot directly without the UI's forward copy, the runner's per-pass objects (Flutter
  GPU's `RenderPass` and its vertex-view list, the pulled buckets' views), the sim's vector math and Lua values. A
  script thread's yield without a Dart exception in `prismarine_lua` (lists at each throw, about 25 a frame in Beacon
  Town), S2's particles kept in a pool, the fill's sine and cosine without a box and skinned draws kept while only
  their vertices move ([Allocation](#allocation) "Left in the sim" and "Left in S2's build"). Not checked for the cuts
  of `fix-alloc`: the M2 Pro, Windows, the corpus, S1 episodes other than Ep102, S2 episodes other than Ep201, Ep203,
  Ep204 and Ep205 and the player's UI isolate by site.
- Retained or indirect command encoding for static items, if per-draw encode remains the UI's largest cost.
- S1's skin once sources only grow, and each growth is a new view that crosses whole. Ep104's chasm adds a skinned
  mesh every 3 to 50 frames, and each addition sends the sources again, 47 MB copied twice on the build isolate and
  uploaded into a new device buffer by the runner. On the workstation's player (RTX 4060 Ti, load 5) the chasm's
  encode is 1.4 ms at p50 and 36 ms at p95. A growth sent as its new tail, which the reader and the runner append to
  the buffer that they hold, removes it with the same plans.

# S2's frame plan built off the UI isolate

Status: decided 2026-11-09.

## Goal

S2's heavy shots at a steady 60 Hz in the real-time player.
On the owner's BeaconTown route the UI isolate spends about 12 ms a frame building S2's frame plan and about 6 ms recording it, so the frame gap sits at about 22 ms in heavy shots.
The plan is plain data: the build moves to another isolate and only the recording stays on the UI isolate.
The plan for a given game frame stays byte-identical, captures stay deterministic, and the skipped-frame step carry keeps its meaning.

## Decision

### Where the plan is built

- **Chosen:** a dedicated build isolate (`s2 build`) holding its own replica `GameView`, fed by the UI isolate with exactly the snapshots and draw answers the UI's replica applies, in the same order, each forwarded just before the UI applies it.
  The build isolate runs the same `RuntimeFrameSource` and `FrameBuilder` over its replica as the UI did over its own, so its replica reads the same state at each build.
- Rejected: building on the sim isolate.
  The sim's tick is ~5 ms at p50 and ~14 ms at p95 in BeaconTown; with a 12 ms build after it the sim's frame would no longer fit in 16.7 ms, and the UI waits on the sim.
- Rejected: the sim sending its snapshots to the build isolate directly.
  The UI applies the sim's answers at several points (frames, held frames, `present`, `draw`, fast-forward snapshots), and a build must see exactly what the UI's replica saw; forwarding from the UI keeps that order for free, at the cost of one message copy on the UI.
- Rejected: extracting only the frame source's inputs.
  The builder reads keys lazily (any key of any agent, `KeyValue`), so an input list would be a second source of truth for what the plan reads.
- Inline sim (`--sim=inline`, a capture's default) keeps building on the UI isolate as before: its replica resolves texts live in the sim (`GameView.liveText`), which another isolate can't call.
  `--plan-build=isolate|inline` chooses; the default is `isolate` with an isolate sim.

### The build isolate's replica

- Pose blocks: a snapshot names native pose blocks that come back to the sim once the replica releases the frame that replaced them (`ReleaseOp`).
  The build isolate acknowledges each snapshot it applied; the UI holds its `ReleaseOp`s until the build isolate has applied that frame, so neither replica reads a released block.
- Touches: reads that make a property view or layer an agent's sets are reported to the sim (`TouchOp`) so it repeats them.
  The build isolate's replica now makes S2's reads, so its touches come back with its acknowledgements and the UI posts them to the sim.
  They reach the sim at most a frame later than when the UI's replica made them; a replayed route ignores replica touches (it plays the recorded ones), and a live run records them where they land.
- The forwarded snapshot leaves out the event-log tail, phases and timings, which the builder never reads.

### The plan across the boundary

- **Chosen:** an identity-keeping codec (`PlanWriter` and `PlanReader` in `mcsm_look`).
  The writer flattens a plan into integer, double, string and byte tapes; objects of the plan's shared kinds (draw states, blends, stencils, samplers, texture and buffer references, geometry, register maps, target and buffer specs, attachments, byte blocks, strings) are sent once and then named by id, so the reader rebuilds the builder's sharing graph.
  The runner keys its caches on object identity (GPU buffers per inline byte block, textures per file reference, samplers per state, pipeline keys per register map); a plain copy per frame would miss them all and make a GPU buffer a frame per static block.
- A byte block named again is compared with the copy sent before; one changed in place is sent again under a new id, so the reader never holds stale bytes.
- Ids unused for 256 messages are dropped on both sides, named in the message that drops them.
- Draws and resources are sent by value each frame (their maps are mutable).
- The scene warm-up's draws and the builder's potential draws use the same writer, in the same message order.

### Timing on the UI isolate

- `RenderHost.frame` keeps its decision point: the frame is skipped, and its step carried, when three frames are in flight; otherwise it asks the build isolate for this frame's plan with the frame's step (carry included) and the window's aspect.
  A frame is in flight from its build request until the GPU finishes it; a plan that arrives while two frames are on the GPU waits for one to finish, so the runner still never records with more than two on the GPU (its three copies of each frame buffer and presentation texture).
  Two in flight, as on the UI isolate, left a third of the heavy shots' frames unbuilt: the build's time counts against them.
- The plan arrives as an event; it is decoded, its potential draws prepared and the frame run then.
- A capture awaits the plan as it awaited the GPU (`settle`, `finish`).
- Profiles add `render.build`, `render.encode` (the build isolate's time a plan), `render.forward`, `render.decode`, `count.render.plans` and `count.render.planInts`; the builder's pass groups (`s2.<group>`) come from the build isolate.

### Found on the way

- A VM-service CPU profile of the heavy shots put 86 % of the UI isolate in the runner asking the shader index, once per draw, whether the slice has the depth-clamp pixel stage: the index's `containsKey` walked every shader. It now looks the key up.
- The opaque sort placed the camera agent per comparison (a third of the build); a frame now places it once.

## Verification

- `s2_plan_check --codec` builds every frame through a writer and reader kept across frames and writes the decoded plan: `--out` identical with and without it at BeaconTown Enter_7 3.0 s and the treasure room's cs_Enter_1 3.5333 s.
- Player captures (`--capture --sim=isolate`, 1280×720) on the owner's route byte-identical before and after, including the cuts at 337.2, 354.7 and 383.5 s.
- Tests: the codec round trip (JSON-equal plans over frames, identity kept for shared objects, a block changed in place sent again, eviction), the build isolate's replica against an inline build.
- Real-time measurement on the owner's route (290–390 s) before and after through the measure lock: gap p50/p90/max, `look` and `render.record`.

## Plan

1. The codec and its tests in `mcsm_look`; `s2_plan_check --codec`.
2. `GameView` forwarding hooks; the build side (`FramePlanMaker`: the frame source and builder over a replica) shared by the inline and isolate paths.
3. The build isolate and its UI proxy (forwarding, acknowledgements, held releases, touches, build and warm requests, close).
4. `RenderHost` on the proxy; `--plan-build`; profile sections.
5. Measure, compare captures and plans, update `docs/areas/perf.md` and `docs/areas/player.md`.

# Computation on the ECS store: the frame's extraction

A part of the [design](2026-12-16-ecs-compute-design.md). The owner on 2026-12-17 asked why the extraction still takes
0.4 ms and more when no state should move. After each tick the sim isolate runs `FrameExtractor.extract`. It writes the
slot of the sim's frame store (`SimStore.write`), runs the extensions' frame and packs the frame message. The build and
UI isolates should find everything they read of a frame in the store when the tick ends. This plan times the parts,
moves the largest ones into the tick's own writes and lists what stays in the message.

## The parts of the extraction

`MCSM_EXTRACT_PARTS=1` times the parts as `x.*` sections of the frame's timings in the player and in `route_bench`. It
times the port's copy of the message as `sim.send`. The table has main 383cd04bc in the release player on the workstation's
RTX (`app-exm`, Vulkan, `DN=5`, 4 pose workers, `--snapshots=off`), in ms as p50/p90. Beacon Town is the Ep201 owner
route from its start until 490 s, with the frames from 435 s. Sky City is the ep105-A route until 2416 s, with the frames
from 2375 s. The loads are the workstation's one-minute load averages at the run's start and end.

| Part | Beacon Town (load 16→24) | Sky City (load 17→13) | Work |
|---|---|---|---|
| sim tick | 10.79 / 14.36 | 9.88 / 12.08 | |
| sim.extract | 0.662 / 0.889 | 0.614 / 0.724 | the whole extraction |
| x.poses | 0.165 / 0.198 | 0.167 / 0.192 | copies each changed pose into `Pose.joints`, twice per pose |
| x.rest | 0.146 / 0.198 | 0.129 / 0.190 | the extensions' `afterTick` and `takeFrame`, the UI mod's bindings and screen deltas |
| x.publish | 0.083 / 0.116 | 0.103 / 0.118 | `FrameWriter.publish`, the change logs and the port message |
| x.worlds | 0.081 / 0.095 | 0.081 / 0.103 | the worlds of the attached agents on a joint of a posed parent |
| x.head | 0.037 / 0.055 | 0.024 / — | the message's lists and the walk of the active scenes' agents |
| x.begin | 0.036 / 0.043 | 0.029 / — | the copy forward into the next slot |
| x.moved | 0.034 / 0.043 | 0.030 / — | the walk of every chore state for the moved flags |
| x.props | 0.012 | 0.012 | the property delta |
| x.world | 0.012 | 0.008 | the world delta of attachments and poses without a skeleton |
| x.looks | 0.011 / 0.131 | 0.005 / 0.006 | the look keys of the frame source |
| sim.send | 0.048 / 0.067 | 0.047 / 0.064 | the port's copy of the message |

The headless numbers of `route_bench` in the JIT agree in order. A probe of the UI mod in Beacon Town counted 179
bindings and 0.22 ms a frame in the JIT. Of that, 148 agent reads took 0.06 ms, 8 scene mirrors 0.09 ms, 4 chore
bindings 0.025 ms and 13 property bindings 0.015 ms. Each agent read calls `agentPlace` and about 40 property reads,
also when nothing changed.

## The moves in order

1. **Poses written in place.** The pose mix writes each world pose into the open slot's `Pose` of the sim store itself,
   on the pose workers. The sim store gives a pose its place in the joints pool at its first copy. A new component of
   the pose store, `PoseOut`, keeps the place, the frame of the last write and the frame of the last change. A single
   `PoseRun` row holds the open slot and its frame. The sim store implements `PoseTarget` with the addresses of the
   joints pool in each slot. After the tick it marks the `Pose` rows and the pages that the mix changed. The copy of
   each changed pose goes. A new entity, a frame written whole and a pose that the mix did not write in this frame are
   copied as before. A new target restarts the pose workers.
2. **The UI mod's frame.** The UI's agent reads are property reads. The property sets become store rows in the
   [props plan](2026-12-17-ecs-compute-props-plan.md). Until then the UI isolate cannot read them in place. This step
   makes the sim's reads change driven. An agent reader keeps the inputs of its last full read. These are the versions
   of the agent's and its camera's property sets, both worlds, the render size, the scene's priority, the rollover,
   the texture overrides' version and the text. A reader that finds them unchanged writes nothing and stops. A reader
   of a skinned joint or of a subtitle reads in full each frame. Both change without a version. A scene mirror keeps
   the list of its readers until the scenes' next `liveVersion`. A chore binding walks the playing chores by index.
3. **The scenes' walk.** The extraction compares the active scenes with the last sent ones in each frame, every agent
   of each scene included. The agents change only with a new `liveVersion`. The walk now runs only then.
4. **The attachments.** A new component, `Attachment`, holds the runtime attachment record that the sim's world keeps
   for each live name: whether a record is set, whether it holds a location, its agent and node as string ids and its
   initial transform as doubles. The sim store writes it with the parents. The replica's world takes the records of
   the entities whose `Attachment` changed in the bound slot, by the slot's change log or, after a missed slot, by
   the versions since the slot bound before. The world delta of the message carries no attachments then. A name
   without a live entity keeps its last record on the replica.
5. **Later, after the property sets.** The binding moves to the UI isolate and reads the agents' rows, the worlds of
   `Placement` and the camera of the bound slot. `x.rest` then leaves the sim. The screen deltas become changes of the
   UI isolate's own model.
6. **The writes in the tick.** The store's slot begins as the tick starts, after the frame before it went out. As
   the tick ends, the store writes the frame into the slot: the anchors, the poses, the parents, the attachments, the
   moved flags, the worlds, the look keys and the camera. It then publishes the slot. The extraction of the frame
   only gives the slot's frame in the message. The tick end writes only when the frame before it went out, which a
   fast-forward does not do. A frame that the tick end did not write, a new store and a pool without room are written
   by the extraction as before. The worlds
   of attached agents follow their changes: an attached agent's world is made only when its anchor, its attachment,
   its parent's world or the pose of the parent that it hangs from by a joint changed, parents first, in place of a
   walk over every attached agent in each frame. The world delta skips the attachments, which the rows carry.
7. **The events.** The event log's lines and the one-shot commands to the player are events, not state. A slot holds
   state. A replica that misses a slot would lose its events. They go into a byte ring in native memory beside the
   store, `EventRing`: per frame with events one record, the JSON of the events as UTF-16 code units. The frame
   message carries the ring's address and its end after the frame's record. The player's isolate fills the frame's
   event fields from the ring as the frame arrives, in the frames' order. It writes the place up to which it read
   into the ring's first word. The sim writes no byte that the reader has not read. A frame whose record finds no
   room, or whose events JSON does not hold, keeps them in the message as before. The ring is on for a player whose
   sim runs on its own isolate and for `route_bench`. The screen deltas stay in the message until step 5. The sim
   sends no sounds: the audio bridge plays them on the sim's isolate.
8. **Later, the rest.** The moved flags could come from the chore engine's mover changes in place of a walk of every
   state at the tick's end. The publish belongs to prismarine's writer.

## Parts that stay in the message

- The draw answers. A `DrawFrame` answers the player's `DrawRequest`, which the player makes after its host sync.
- The one-shot commands to the player and the event log's lines for a frame whose record found no room in the ring,
  and for a player that shares the sim's isolate.
- The property delta, the world delta of poses without a skeleton, the run-time manifest entries and the property
  agents. The props plan moves the first. The others are rare.
- The extensions' frames, the UI's screen deltas, until step 5.
- The frame's timings.

## Results

The owner moved the timing pairs off the RTX for this part. The numbers below are rough. They come from `route_bench`
in the JIT on the workstation with `MCSM_EXTRACT_PARTS=1`, the replica from 5 s before the window, main 383cd04bc with
the timing commit (`exm`) and this branch (`ex4`, 97c966384) side by side under one load. The loads were about 35 in
the first pair and 25 to 32 in the second. Times are in ms as p50/p90.

| Part | BT main 1 | BT branch 1 | BT main 2 | BT branch 2 | Sky main | Sky branch |
|---|---|---|---|---|---|---|
| extract | 0.94 / 1.56 | 0.59 / 0.96 | 0.86 / 1.22 | 0.58 / 0.84 | 1.29 / 4.49 | 0.87 / 4.18 |
| x.poses | 0.17 / 0.22 | 0.01 / 0.02 | 0.17 / 0.20 | 0.01 / 0.02 | 0.20 / 0.32 | 0.01 / 0.02 |
| x.head | 0.13 / 0.22 | 0.01 / 0.03 | 0.10 / 0.14 | 0.00 / 0.03 | 0.09 / 0.12 | 0.03 / 0.04 |
| x.rest | 0.24 / 0.40 | 0.22 / 0.32 | 0.24 / 0.36 | 0.22 / 0.30 | 0.37 / 2.38 | 0.31 / 1.70 |
| x.worlds | 0.10 / 0.12 | 0.10 / 0.12 | 0.09 / 0.11 | 0.09 / 0.11 | 0.12 / 0.17 | 0.13 / 0.21 |
| x.publish | 0.06 / 0.07 | 0.05 / 0.06 | 0.05 / 0.07 | 0.05 / 0.06 | 0.07 / 0.09 | 0.07 / 0.08 |
| x.begin | 0.05 / 0.07 | 0.05 / 0.07 | 0.05 / 0.06 | 0.05 / 0.07 | 0.05 / 0.07 | 0.06 / 0.07 |
| x.moved | 0.04 / 0.05 | 0.03 / 0.05 | 0.03 / 0.04 | 0.04 / 0.04 | 0.06 / 0.08 | 0.05 / 0.06 |
| x.props, x.world and x.looks, the sum of p50 | 0.06 | 0.05 | 0.05 | 0.05 | 0.06 | 0.06 |

The poses and the scenes' walk leave the extraction. In Beacon Town the pose mix wrote 1,371,573 poses in place and
the sim store copied 212. In Sky City it wrote 1,801,478 and the store copied 565. The UI mod's frame changed little.
A probe in Beacon Town found about 4 drawn agents read a frame. Most of them move. The cost of `x.rest` is the
visibility checks of the hidden bound agents and of the mirrored scenes' agents, which are property reads. Step 5
removes it.

The checks ran on the workstation against main. The route fingerprints of the six windows equal main's. These are
the courtyard, D1's route, the escape, Beacon Town, Fred Town and Sky City. A hash of the UI mod's frame bytes per
frame equals main's over the six routes. The mirror check found no difference in the courtyard, D1's route, the
escape, Beacon Town and Sky City. In Fred Town it ran without a difference until about 1300 s and then hit its time
limit. The store check of Beacon Town found no difference. In Sky City the store check stops at 197.2 s on a `-0.0`
anchor that main's store has too. The plan digests of Beacon Town and the escape equal main's. The captures of D1's
route, Beacon Town, Fred Town and the courtyard equal main's byte for byte, events and audio included. Sky City's
capture did not run while a gate held the lock. `alloc_check` passed over the gate's data. The tests of mcsm_chore,
mcsm_runtime, mcsm_look, the UI mod and the player's sim passed. The lints passed. `flutter analyze` and the analyze
lint report main's findings.

The writes in the tick and the event ring, measured the same way from saved states in route_bench against the
integration branch at 7d7d102ff, side by side in one agentbox slot, ms p50/p90, rough:

| Part | Beacon Town before | Beacon Town after | escape before | escape after |
|---|---|---|---|---|
| extraction | 0.32 / 0.45 | 0.12 / 0.18 | 0.33 / 0.45 | 0.12 / 0.20 |
| x.rest, the UI mod | 0.12 / 0.17 | 0.09 / 0.14 | 0.07 / 0.16 | 0.09 / 0.16 |
| x.props | 0.02 / 0.02 | 0.01 / 0.02 | 0.02 / 0.03 | 0.02 / 0.03 |
| the rest of the extraction | 0.18 | about 0.01 | 0.24 | about 0.01 |
| the store's write in the tick, w.* | none | 0.08 | none | 0.15 |

The extraction keeps the UI mod's frame, which props step 4 removes. It keeps the property delta, which the props
work moves. The mirror check of every frame and the store check found no difference for 18 s from the saved states in
both windows. The event ring held 82 records in Beacon Town and 101 in the escape, none without room.


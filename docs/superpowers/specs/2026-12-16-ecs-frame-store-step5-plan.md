# ECS frame store in mcsm: step 5 plan

The steps of the [design](2026-12-15-ecs-frame-store-design.md). This plan covers its step 5: the sim's systems write
the store where they compute its state, the replicas go, and the movers' and chores' per-agent data become components
where a profile shows that their layout costs time. Each area is landed alone with plans and captures identical. Quick
unit tests and `dart analyze` run on the Mac. Builds, player runs, digests, captures, `alloc_check`, profiles and
timings run on the workstation.

The owner's target is the CPU side of a frame within 7 ms at 120 fps on the RTX 4060 Ti at 3840 × 2160. The sim is the
longest stage in Beacon Town's free walk (route ep201-owner, 435 to 490 s): after step 4 its tick is 5.1 to 5.5 ms and
its extraction 1.45 to 1.68 ms at the median, which puts the sim's frame at about 7 ms before its p90. Each change is
judged by the milliseconds that it takes off the sim's tick and extraction and off the build.

## Where the time goes

A perf profile of the release player on the RTX workstation, main 422675c85 in Beacon Town's free walk from 445 s
for 20 s (`perf record` at 999 Hz with the Dart symbols, `$MCSM_DATA/evidence/ecs5/`), gives the sim's isolate 15,002
samples. In the profiled run the tick was 5.09 ms and the extraction 1.57 ms at the median, so 1 % of the samples is
about 0.07 ms a frame.

| Part of the sim | Share | ms a frame |
|---|---|---|
| The poses pass (`updatePoses`) | 25.7 % | 1.7 |
| The values pass (`updateChoreValues`) | 15.7 % | 1.05 |
| The extraction (`FrameExtractor.extract`) | 23.5 % | 1.57 |
| of it: the store's write (`SimStore.write`) | 20.1 % | 1.34 |
| of that: the worlds of the attached agents (`AgentWorld.worldInto`) | 7.5 % | 0.50 |
| of that: the poses copied into the pool (`_writePose`) | 6.2 % | 0.42 |
| of that: the anchors, parents and moved flags of every entity | 3.3 % | 0.22 |
| of it: the attachments' walk of the world's delta (`LocationInfo ==`) | 1.7 % | 0.12 |
| Lua (`scriptManagerStep`) | 7.5 % | 0.50 |
| The view test of the render step (`DrawnAgents.update`) | 7.0 % | 0.47 |

The extraction is the store's write. Within it the attached agents' worlds are mostly name lookups: the parent's
attachment (`parentOf`, 3.8 %) and the nodes' anchors (`_anchorInto`, 2.7 %) for every attached agent and each of its
parents in every frame. The poses go into the pool one float at a time through a setter that finds the entity's row
again for each float, and the absolute poses, which no reader of the store reads, take half of them.

The build's isolate has 11,188 samples. The frame source's reads of the replica's property sets (`PropSet.deepVersion`
and `PropSet.get` under the frame source) are about 2 % of them, and the apply of a snapshot is 0.08 ms. The poses
pass is mostly the clips' samples (`Clip.sampleJointSlot`, 5.4 % of the sim) and the joint mixes, the exe's
arithmetic. Its walk over the bindings is about 3 %.

## Area 1: the sim's systems write the store

The slot of a frame is begun as soon as the slot before it is published, so the sim's systems write into it while the
frame ticks. A frame whose slot could not be begun then drops those writes and is written whole at its extraction, as a
frame that found every slot held is today. A write in place that finds no room in its pool also drops the rest and has
the store made again larger.

1. Anchors in place. A `GameAgent` holds the entity of its name while the name finds it (`storeEntity`) and gives each
   new local transform to the store (`AnchorSink`): the Mover's write, Lua's setters, the attachment scan and the
   chores' placement all go through the agent's setters. The store writes `Anchor` at once. The walk over every entity
   that copied the seven floats of each anchor goes.
2. Poses noted in place. `AgentWorld.onPose` receives each world pose that an agent's record takes in place of another
   object, as the poses pass and the render step's late mixes record them, and the store notes its entity. The
   extraction writes each noted pose into `Pose` in one pass over a kept list of floats (`writeJoints`). The pool is
   not written at the poses pass itself: the render step's late mix of a held skeleton refills the lists of the pose
   that the poses pass recorded, and that pose stays the same object. The absolute poses leave the schema. The world's
   delta no longer walks the poses for the store (`sendsPoses: false`). A pose that is not over a skeleton still goes
   in the snapshot as a map, from the names that the store noted.
3. Placement. After the poses, the extraction writes the worlds as a system over the changes: an unattached entity's
   from its anchor when `Anchor`'s change log of the frame holds it, its parent changed or it is new; an attached
   entity's from its parent's world of this frame, times the parent's joint under its pose, times its anchor. The
   attached entities are kept in the order of their chains, parents first, and an attached entity is made again only
   when its anchor, its parent's world or, for a joint, its parent's pose changed in the frame. These are the same
   products in the same order as `AgentWorld.worldInto`. A chain whose parent has no entity, and a chain of 15 or more
   attachments, still goes through `worldInto`. The parents are read again only when the attachments or the live agents
   changed.
4. The moved flags: the walk over the chore states stays, and only the entities that started or stopped moving are
   written.
5. The look keys and the camera stay as they are: they are written only after one of their keys was written (0.2 %).
6. The world's delta compares a sent attachment by identity before its values.
7. Checks: the store data test, digests of Beacon Town's window, one capture of Beacon Town, then a profile of the
   branch.

## Area 2: the replicas go

The profile puts the build's reads of the replicas at about 2 % of the build and their apply at 0.08 ms a frame on each
isolate. The property delta is under 0.1 % of the sim. This area takes the replicas out for the design's sake more
than for milliseconds, and its order follows its risk.

1. Attachments. A component `Attachment` per entity: the parent's entity, the node's string id, the attachment's
   rotation and translation, written by the sim where `AgentWorld` records or drops a runtime attachment and read
   again when the scan or the live agents change. Its version moves only with an attachment, which the frame source's
   walk of a chain needs. The snapshot's `WorldDelta.locations` and `removedLocations` go.
2. Live agents. An entity per live name holds the entry that the name finds. The replicas also need every other live
   entry of a name and its scene's priority: a pool of entries on the name's entity, with the scenes as ids of the
   string table. The snapshot's `liveAgents` goes.
3. The property delta needs a design of its own. The build reads arbitrary keys of each agent through its look, with
   values of many types and the sets' parents. Two forms: property sets as entities whose keys are a pool of key
   Symbols and typed values with a version per set, or a change log of the keys written per set in the store, read
   into the replica's sets. Both keep a reader's copy of the sets, since the reads walk the parents. The design is
   written before it is built.
4. The UI's replica reads the camera, the drawn camera's world and the prefs' set. Once 1 to 3 are in the store, the UI
   reads those from it and its replica goes. The build's replica goes last.

## Area 3: the per-agent data of the movers and the chores

The poses pass is 25.7 % of the sim in Beacon Town, and most of it is the clips' samples and the joint mixes, whose
arithmetic and order stay the exe's. In Ep105's Sky City (route `ep105-A`, 2374 to 2417 s) the poses pass is about
60 % of the tick. A profile of Sky City on the RTX after area 1 decides whether the per-agent data of the movers and
the chores move into components: only a walk whose cost is the layout, such as the bindings' walk or the lookups by
name, is moved, and only where it measures faster.

## Checks

1. Narrow while working: `route_plan --replica --rows --codec --native --digests` over Beacon Town's window against
   main, the store data test, one capture.
2. Once at the end, over the areas built: the digests over Beacon Town, Fred Town and the courtyard against main; captures of D1,
   Beacon Town, Fred Town and the courtyard on the workstation, byte for byte against main, the last three with
   `--sim=isolate`; `route_bench` fingerprints of those routes and of Sky City; `alloc_check` with the sim's, build's
   and UI's KB a frame against main; the sim's tick and extraction, the build's CPU, the record and the frame gap in
   Beacon Town and Fred Town, main against the branch in two back-to-back RTX rounds; the tests of the touched packages,
   the lints and `flutter analyze` of the player.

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
samples. In the profiled run the tick was 5.09 ms and the extraction 1.57 ms at the median. 1 % of the samples is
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

## Recovery after a long hold

A plan that takes long, such as the first plan after a scene switch, holds every slot that the sim publishes meanwhile:
the build isolate keeps the slot of each snapshot until it applies the snapshot. The sim then finds no free slot. On
main each such frame made the next one write every entity whole, and the plan after the hold spanned more snapshots
than `SnapshotChanges` knew (8), which made it walk every agent. That plan took long in its turn and held the slots
again. S1's Witherstorm escape through the courtyard switch never recovered in 2 of 5 runs, and Ep105's Sky City did
not either on the branch of area 1.

1. A frame that finds no free slot keeps its noted poses and attachments and notes the moves of its agents. The next
   frame with a slot writes only those: no frame is written whole after a hold.
2. `SnapshotChanges` keeps the changes of 128 snapshots, about a second at 120 frames a second. A plan after a longer
   hold walks every agent once.
3. A reader whose new slot was not copied from the slot bound before it, as after a slot that did not arrive, marks
   the entities whose `Anchor`, `Placement` or `Pose` changed after that slot's frame by their versions, in place of
   every agent.
4. Checks: the store data test with every slot held for 90 frames, whose slots must match the replica and whose marks
   by version must equal the change logs of the slots between; Sky City and the escape through the switch on the RTX,
   with the build's ms after the hold.

## Area 1: the sim's systems write the store

The slot of a frame is begun as soon as the slot before it is published. The sim's systems write into it while the
frame ticks. A frame whose slot could not be begun drops those writes and is written whole at its extraction, as a frame
that found every slot held was before.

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
   attachments, still goes through `worldInto`. `AgentWorld.onLocation` gives the names whose runtime attachment the
   world recorded or dropped. Only their parents are read again, and every entity's when the live agents changed. In
   Sky City the walk over every entity's parent at each move of the world's attachment version was 3.9 % of the sim.
4. The moved flags: the walk over the chore states stays, and only the entities that started or stopped moving are
   written.
5. The look keys and the camera stay as they are: they are written only after one of their keys was written (0.2 %).
6. The world's delta compares a sent attachment by identity before its values.
7. Checks: the store data test, digests of Beacon Town's window, one capture of Beacon Town, then a profile of the
   branch.

## Area 2: the replicas go

The profile puts the build's reads of the replicas at about 2 % of the build and their apply at 0.08 ms a frame on each
isolate. The property delta is under 0.1 % of the sim. Taking the replicas out gives no milliseconds in Beacon Town or
Sky City, and this step does not build it. The parts and their design stay here for the step that does, in the order
of their risk.

1. Attachments. A component `Attachment` per entity: the parent's name and the node as ids of the string table and the
   attachment's rotation and translation as doubles, written by the sim where `AgentWorld` records or drops a runtime
   attachment. Its version moves only with an attachment, which the frame source's walk of a chain needs, and its
   change log moves the replica's `locationVersion`. The world keeps the attachment of a name for the name's life,
   live or not, and the replica's `parentOf` reads it for a parent that is not live: such attachments need entities of
   their own. The snapshot's `WorldDelta.locations` and `removedLocations` go.
2. Live agents. An entity per live name holds the entry that the name finds. The replicas also need every other live
   entry of a name and its scene's priority: a pool of entries on the name's entity, with the scenes as ids of the
   string table. The snapshot's `liveAgents` goes.
3. The property delta. The build reads arbitrary keys of each agent through its look and the builder, with values of
   many types, through the sets' parents, write targets and embedded sets, and marks its agents by the sets' deep
   versions. Two forms fit the store.
   - Property sets as entities of a second schema: per set a pool of key Symbols, a pool of typed values (numbers and
     colours as floats, strings and handles as ids of the string table, containers encoded as bytes), a pool of parent
     sets, the write target, the flags and a version. The reader walks the parents in the store and decodes a value
     when it reads it.
   - A change log: per frame the keys written in each set with their encoded values in a byte pool of the store, which
     the reader applies to its own sets.

   The first re-implements the property store's reads over the store and decodes a Dart value at each read. The second
   keeps the reads and the reader's sets as they are and takes the delta out of the message, at the cost of encoding
   each written value once. The second is the one to build.
4. The UI's replica reads the camera, the drawn camera's world and the prefs' set. Once 1 to 3 are in the store, the UI
   reads those from it and its replica goes. The build's replica goes last.

## Area 3: the per-agent data of the movers and the chores

A profile of Ep105's Sky City on main (route `ep105-A` from 2380 s, the release player on the RTX) gives the sim's
isolate 9,001 samples at a tick of 7.25 ms and an extraction of 1.35 ms at the median. The poses pass is 45.7 % of
them: the clips' samples 12.5 %, the joint mixes (`JointFrame.mix`) 10.5 %, the copy of each mixed joint into the
agent's kept joint values (`JointFrame.store`) 5.5 % and the look-ats 3.7 %. The values pass is 18.9 % and the
extraction 14.9 %. Lookups by name are about 3 %.

The samples and the mixes are the exe's arithmetic. The part that the layout costs is `JointFrame.store`, which writes
seven floats a joint into two typed lists of each of the agent's joint values, objects spread over the heap, and the
fill of the store's poses from the same objects. A pose as one flat list of seven floats a joint per agent, written by
the mix and copied whole into the store, would take most of both: about 0.5 ms in Sky City and under 0.1 ms in Beacon
Town. It changes the chore engine's pose type, which every reader of a pose uses: the world's joint poser, the
look-ats, the private look nodes, the snapshot's packer and the held skeletons' lists. This step does not build it.

## Checks

1. Narrow while working: `route_plan --replica --rows --codec --native --digests` over Beacon Town's window against
   main, the store data test, one capture.
2. Once at the end, over the areas built: the digests over Beacon Town, Fred Town and the courtyard against main;
   captures of D1, Beacon Town, Fred Town and the courtyard on the workstation, byte for byte against main, the last
   three with `--sim=isolate`; `route_bench` fingerprints of those routes and of Sky City; `alloc_check` with the sim's,
   build's and UI's KB a frame against main; the sim's tick and extraction, the build's CPU, the record and the frame
   gap in Beacon Town and Fred Town, main against the branch in two back-to-back RTX rounds; the tests of the touched
   packages, the lints and `flutter analyze` of the player.

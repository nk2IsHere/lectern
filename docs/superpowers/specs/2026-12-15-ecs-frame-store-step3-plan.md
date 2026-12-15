# ECS frame store in mcsm: step 3 plan

The steps of the [design](2026-12-15-ecs-frame-store-design.md). This plan covers its step 3: the build isolate reads
placement, poses and the look keys of the frame source from the sim's store and drops those parts of its replica, one
area after the other. Quick unit tests and `dart analyze` run on the Mac. Builds, player runs, digests, captures,
`alloc_check` and timings run on the workstation.

## Part 1: the reader in prismarine

1. Branch `ecs3b` from `main`. `FrameReader.listen(onFrame, keep: true)` keeps each slot that arrives without binding
   it. `bindFrame(frame)` binds the kept slot of that frame and releases the slot bound before and every kept slot of a
   lower frame. The sim publishes the next slot before the build isolate has built the plan of the last one, so the
   build binds the slot of the snapshot that it applies.
2. A reader that keeps its slots gets, when it subscribes, every published slot that the writer has not taken for a
   frame since, oldest first. The build isolate attaches to a new store with the snapshot that carries its descriptor,
   after the sim published that frame and maybe the next one.
3. A reader on the writer's isolate gets each published slot inside `publish`, without a port message. The tools that
   keep a replica on the sim's isolate (`route_plan --replica`, `alloc_run`, the store data test) step their frames
   without returning to the event loop.
4. Checks: the package's tests with a kept slot, a bind that releases the lower ones, a late subscription and a reader
   on the writer's isolate.

## Part 2: the build's reader

1. `SimStoreReader` keeps the slots and binds the slot of each snapshot's `storeFrame`. A snapshot without a slot (the
   sim found every slot held) keeps the slot bound before, is counted and gives a log line. After an attach the build
   isolate waits for the snapshot's slot, at most a second.
2. `GameView` takes the reader. With it the replica's world reads the store (`StoreNodes`, `StorePose`), applies no
   anchor or pose records and marks the agents that the bound slot's change logs hold as changed
   (`SnapshotChanges`). A new store marks every agent. Without it the view is unchanged: the UI's replica and an inline
   sim's view keep applying every record until step 4.
3. The build isolate makes its view with the reader unless `MCSM_ECS=off`. The UI leaves the records out of the
   snapshots that it forwards to the build isolate (`_slim`) under the same switch. `route_plan --replica` and
   `alloc_run`'s build replica make theirs the same way.

## Part 3: placement

1. The anchors: `StoreNodes`, the replica world's nodes, read each live name's `Anchor` by its entity. A name without
   an entity has no anchor and takes the scene's transform, as before.
2. The world of an attached agent: the frame source reads `Placement.world` of its entity, which the sim made with
   `AgentWorld.worldInto`, in place of the walk over its parents and the joint of its parent. An unattached agent's
   world is still made from its anchor, which costs a compose and keeps the agent's held values.
3. The attachments stay in the replica. They come only when they change, and `parentOf` reads the scene's Location
   Info of names that the store does not hold.
4. The changes: the logs of `Anchor` and `Placement`. The store logs an entity only when bits of its values changed,
   where the records named every anchor that the sim sent. The frame source compares the values it keeps bit for bit,
   so an agent that the walk leaves out keeps the same values.

## Part 4: poses

1. `StorePose` reads one entity's joints from the bound slot's pool as a `PoseReader`. The joint names are the
   skeleton's `PoseKeys`, which the snapshots still send once per skeleton.
2. `AgentWorld.poseOf` answers the world pose of a replica whose poses are in a store. A pose that is not over a
   skeleton (`Pose.skeleton` -2) has no joint names in the store and still comes in the snapshot as a map.
3. The frame source's skin compares the store's floats with its copy, as it compares a packed pose's.
4. The absolute poses are not read on the build isolate and are not kept there.
5. The changes: the log of `Pose`.

## Part 5: look state

1. The frame source reads `Runtime: Visible`, `Camera Facing`, `D3D Mesh`, `D3D Mesh List` and `Render Share Skeleton
   With Agent` from `Visibility` and `LookState`. Mesh stems are made once per string of the store's table.
2. The replica keeps applying the property delta. The look's other keys and the builder's key versions read it until
   step 4.

## Part 6: checks

1. Narrow while working: `route_plan --replica --rows --codec --native --digests` over Beacon Town's window against
   main, and the store data test.
2. Once at the end: the digests over Beacon Town, Fred Town and the courtyard against main; captures of D1, Beacon
   Town, Fred Town and the courtyard on the workstation byte for byte against main; the build isolate's ms
   (`render.buildCpu` and the snapshot's apply, `render.snapApply`) at p50/p90/p99 in Beacon Town and Fred Town, main
   against the branch in two back-to-back RTX rounds; `alloc_check`; the tests of the touched packages, the lints and
   `flutter analyze` of the player.
3. `MCSM_ECS_CHECK=1` on the build isolate leaves out the anchors and the poses, which its replica reads from the store.
   It compares the rest: the live names, their order and entries, the parents, the worlds that the replica makes from
   the store's anchors and poses, the look keys and the camera. `route_bench --mirror --ecs-check` keeps the whole
   comparison over a replica that applies every record.

# ECS frame store in mcsm: step 4 plan

The steps of the [design](2026-12-15-ecs-frame-store-design.md). This plan covers its step 4: the UI isolate reads the
sim's store, the sim stops packing what the store holds, the build replica's remaining parts move to the store, and the
readers find entities and mark changes by number. Each part lands alone with plans and captures identical. Quick unit
tests and `dart analyze` run on the Mac. Builds, player runs, digests, captures, `alloc_check` and timings run on the
workstation.

## The replicas' reads

The UI's replica, with plans built on the build isolate, reads the frame number, the clock, the scenes, the draw
answers, the extensions' parts, the event log's tail, the time, the camera and the prefs' property set (`prefs.prop`,
for the F1 panel and the window mode). Of the world it reads one matrix, the drawn camera's (`worldCamera`, for the
review and the recorder). It applies the anchor and pose records, the poses, the skeletons, the chore states and the
attachments in every frame and reads none of them.

An inline sim's view and a view whose isolate builds the plans (`--plan-build=inline`) read what the build isolate's
replica reads. The tools that keep a replica (`route_plan --replica`, `alloc_run`, `route_bench --mirror`) read the
same.

The scenes, the texts, the draw answers, the extensions' parts and the log's tail stay messages. They are small and
change rarely or carry strings that the store's tables would only copy (the design's "Not in scope").

## Part 1: the UI isolate

1. `GameView` takes what its isolate reads: a view for the UI with a build isolate (`GameView.ui`) reads the camera
   and the drawn camera's world from the store and applies no anchor or pose records, poses, skeletons, chore states
   or attachments, and marks no changes. It keeps the property delta, the live agents and the run-time entries. The
   property delta goes with the build replica's in part 3.
2. The session makes that view with a `SimStoreReader` when the sim runs on its own isolate and plans are built on the
   build isolate. It waits for the slot of a store attached with a snapshot before it applies the snapshot, at most a
   second, as the build isolate does.
3. `worldCamera` reads the camera's `Placement.world` in the bound slot. A camera agent without a live entity reads the
   replica's world as before.
4. A view with a store reads `runtime.camera.current` from the store's `Camera`. The view keeps one `CameraView` and
   makes a new one when the component's version moves.
5. Checks: digests of Beacon Town's window over a replica (the build's path does not change), one capture of Beacon
   Town with the sim in its isolate.

## Part 2: the sim's snapshot

1. With the store, the world's delta gives the changed poses only to the store (`notePose`): no pose blocks, no pose
   records. A pose that is not over a skeleton still goes as a map. The store numbers the skeletons itself.
2. With the store, `takeDelta` visits no anchors and makes no anchor records.
3. With the store, the snapshot carries no `cameraCurrent`, no chore states (`stateOrder`, `moved`) and no pose or
   anchor records. The views read the camera from the store and the moved flags from `Placement.moved`.
4. Every view reads the store: an inline sim's view and the tools' replicas attach a `SimStoreReader` on the writer's
   isolate, which gets each slot within `publish`. `mirrorDiff` compares the moved flags with `Placement.moved` and the
   states' order only for a view without a store.
5. `MCSM_ECS=off` keeps the records as before, for the timing pair.
6. Checks: digests of Beacon Town's window, the store data test, one capture.

## Part 3: the build replica's remaining parts

1. The skeletons' joint names go with the store's tables (`StoreTables.skeletons`), again with each new store, and the
   reader keeps them per store. The store numbers the skeletons of its poses itself. The snapshot's `skeletons` are
   empty with the store on.
2. The attachments and the live agents stay messages in this step. They change at scene changes and attachment events
   only, and the replica applies them then, which costs no work in a steady frame. Moving the attachments needs a
   component of their own: `Placement` holds the node as two hex words, which loses a node that is not 16 hex digits, and its
   version moves with every world written, where the frame source's walk needs a version that moves only with an
   attachment. The live agents need every live entry of a name, where the store holds the entry that the name finds.
3. The property delta stays with the replica in this step. The build reads the keys of each agent through its look
   (`LookKeyReads`, the builder's key reads), and the store would need these keys from the build and a pool of typed
   values per entity that the sim writes. In step 2's `alloc_run --parts` of Beacon Town the build's apply allocated
   about 4.6 KB a frame and the plan's make about 114 KB.
4. A pose that is not over a skeleton still goes as a map. Lua makes such poses, and the store holds no joint names for
   them.
5. Checks: digests of Beacon Town's window, the store data test.

## Part 4: entities by agent key and changes by entity

1. The store's tables carry the agent key of each entity spawned. `SimStoreReader` keeps an entity per agent key in a
   typed list, and `idOfKey` replaces the lookups by lower-cased name. The frame source finds an agent's entity by the
   key of its entry.
2. `SnapshotChanges` keeps the entities that the slot's change logs hold, as numbers, beside the names that the
   property sets give. The frame source keeps its agents by entity and marks them without a name.
3. Checks: digests of Beacon Town's window, the store data test.

## Part 5: checks

1. Narrow while working: `route_plan --replica --rows --codec --native --digests` over Beacon Town's window against
   main, the store data test, one capture.
2. Once at the end: the digests over Beacon Town, Fred Town and the courtyard against main; captures of D1, Beacon Town,
   Fred Town and the courtyard on the workstation, byte for byte against main, the last three with `--sim=isolate`;
   `route_bench` fingerprints of those routes; `alloc_check` with the sim's, build's and UI's KB a frame against main;
   the UI's record and the frame gap in Beacon Town, main against the branch in two back-to-back RTX rounds; the tests
   of the touched packages, the lints and `flutter analyze` of the player.

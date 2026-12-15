# ECS frame store in mcsm: plan

The steps of the [design](2026-12-15-ecs-frame-store-design.md). This plan covers its step 2: the schema of the first
components, the sim's writes beside today's messages and the checked comparison in the build isolate. Quick unit tests
and `dart analyze` run on the Mac. Builds, player runs, digests, captures, fingerprints, `alloc_check` and timings run
on the workstation.

## Part 1: the store's two additions in prismarine

1. Branch `ecs2` from `ecs`. An `f64` field type: a camera's field of view and clip planes are doubles. Its setter
   compares the 64 bits of a value.
2. `FrameWriter.fitsPool`: a check before a pool resize. The sim makes its store again with a larger pool before a
   write that would not fit.
3. Checks: the package's tests with an `f64` component in the test schema.

## Part 2: the schema

1. `packages/mcsm_game/lib/src/ecs/sim.yaml` and its generated `sim.g.dart`. One entity per live agent name, the
   lower-cased name that the world keys its records by. Entity 0 is the session and holds the camera.
2. `Placement`: the parent's entity, the node Symbol, the attached and moved flags and the world matrix that
   `AgentWorld.worldInto` makes. `Anchor`: the seven floats of the anchor records. `Pose`: the packed pose's skeleton
   and its joints in a pool, the same for the absolute pose. `Visibility`: the entry that the name finds and
   `Runtime: Visible`. `LookState`: the agent keys that the frame source reads besides `Runtime: Visible`, mesh files
   and names as ids of a string table. `Camera`: `cameraCurrent`. `Order`: the place of the name among the live names.

## Part 3: the sim's writes

1. `SimStore` in `mcsm_game/lib/src/ecs/`, owned by `FrameExtractor`. It makes the store at the first frame with
   room for half as much again as the live names and the joints of their poses need, again at twice the size when a
   spawn or a pose would not fit, and again smaller when a scene change leaves fewer than a quarter of its entities
   live. Readers attach to each new store.
2. At the end of `extract`, after the world's delta: `begin`, the entities in step with the live names when the live
   agents changed, the anchors of every entity, the worlds of the attached and of those whose anchor or parent moved,
   the poses that the delta sent, the keys of the entities whose property sets moved while one of the read keys was
   written, the moved flags, the camera, then `publish`.
3. A frame without a free slot writes nothing and the next frame writes every entity whole.
4. `FrameSnapshot.storeFrame` is the frame of the slot. `FrameSnapshot.store` carries the descriptor of a new store,
   the entities spawned and despawned with their names and the strings added, only when they changed.
5. `MCSM_ECS=off` turns the writes off, for the timing pair. The writes allocate nothing in a steady frame.

## Part 4: the build isolate as a reader

1. `SimStoreReader` attaches to each descriptor that a snapshot carries and keeps the names and the strings.
2. With `MCSM_ECS_CHECK=1` the store is checked and the build isolate compares the slot of each snapshot with its
   replica after it applied the snapshot: the live names and their order, the entry, the anchor, the parent, the
   world, the moved flag, both poses, the keys of each agent whose property set the replica has made, and the camera.
   The first difference fails the build with the frame, the agent, the component and the field.
3. A snapshot whose slot has not arrived, at a reader's attach, is counted and not compared. The moved flag is left
   out on the build isolate, whose replica gets no chore states.
4. `route_bench --mirror --ecs-check` runs the same comparison headless over a route, with the moved flag.

## Part 5: checks

1. The checked comparison over Beacon Town (route ep201-owner, 425 to 490 s), Fred Town, the courtyard (route
   ep102-court) and D1's route, in real time.
2. `route_plan --replica --rows --codec --native --digests` of the four windows against the base tree. Captures of D1,
   Beacon Town, Fred Town and the courtyard with the sim in its isolate, byte for byte against the base tree.
   `route_bench` fingerprints of the four routes.
3. `alloc_check` against the base tree. The tests of mcsm_game, mcsm_runtime and mcsm_look, the lints and `flutter
   analyze` of the player.
4. The sim's ms with and without the writes, in Beacon Town's free walk, a timing pair under the measure lock.

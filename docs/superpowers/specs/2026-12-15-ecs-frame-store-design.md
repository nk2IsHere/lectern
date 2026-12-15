# ECS frame store in mcsm

prismarine's `docs/specs/2026-12-15-ecs-frame-store-design.md` defines the store: columns in shared native memory, dense
ids, typed accessors generated from a schema, change versions, queries, systems, and slots handed between isolates. This
spec is mcsm's use of it: which state becomes components, who writes it and how the replicas go.

## Why

On the RTX at 3840 × 2160 the original Minecraft2.exe runs Beacon Town's free walk at about 6.6 ms a frame and is held by
its GPU there, with about 2,000 draw calls and 800 dispatches a frame. Our GPU takes about 4 ms in the same scene; our
CPU stages add up to more than the frame: the sim about 4 ms, the build 4 to 5, the record 2.6, plus collections that
stop every isolate (`data/evidence/drawcount/`, perf.md). The sim packs each frame's changes (`FrameSnapshot`,
`WorldDelta`, `PropDelta`), the UI and the build isolate apply them to replicas of the world, and the builder walks its
replica by name (hash lookups were 9 to 12 % of the build). The owner approved one shared store on 2026-12-15, with
typed accessors and an ECS harness over it.

## Components

The first set covers what the build isolate reads from its replica each frame. The schema is
`packages/mcsm_game/lib/src/ecs/sim.yaml`. An entity is a live agent name, lower-cased, as the world keeps one record
per name and the frame source places, poses and reads the keys of an agent by its name. Entity 0 is the session.

| Component | Fields | Source on the sim |
|---|---|---|
| `Placement` | the parent's entity, the node Symbol in two words, `attached`, `moved`, the world matrix (`f32[16]`) | `AgentWorld.parentOf`, the chore states' movers, `AgentWorld.worldInto` |
| `Anchor` | seven floats, translation then rotation | the anchor that the name's agent visits into the anchor records |
| `Pose` | the skeleton and the joints of the pose and of the absolute pose, seven floats a joint in a pool | the world's poses that the delta sends |
| `Visibility` | the entry that the name finds, `Runtime: Visible` | the scenes' live agents, the agent's property set |
| `LookState` | `Camera Facing`, `D3D Mesh`, `D3D Mesh List`, `Render Share Skeleton With Agent` | the agent's property set |
| `Camera` | the agent, the field of view and the clip planes, on entity 0 | `cameraCurrent` |
| `Order` | the place of the name among the live names | the scenes' live agents |

The code changed the first sketch of this list in these points.

- The anchor is in `Anchor` alone. `Placement` holds what the world adds to it: the parent and the world matrix.
- `Visibility` holds the entry and `Runtime: Visible`. `AgentHide` writes `Runtime: Visible`, which covers the hidden
  flag. The render layer is a scene's (`Scene Render Layer`) and no agent's. The entry gives the agent's scene.
- `LookState` holds the keys that the frame source reads of each agent, with mesh files and agent names as ids of a
  string table that goes to the readers with the names. A mesh key keeps apart a handle's file and a plain string,
  the two forms that the frame source reads. The keys that `LookKeyReads` and the builder's key reads record are
  known only to the look of each agent on the build isolate. They move in step 4, as a list of keys that the build
  sends to the sim or as the property sets in components. The store's version of the component is the version that
  changes with any of its keys.
- The camera's field of view and clip planes are doubles, which prismarine's `f64` field type holds.
- `Order` is the order of the live names, the replica's `liveNames`. The frame source walks a scene's entries in the
  slice's order, which `Visibility.entry` gives.

Entity ids are dense per session. The names of the entities spawned and despawned and the strings added go to the
readers with the snapshot of the frame that changed them (`FrameSnapshot.store`), with the descriptor of a new store.

## Writers and readers

The sim writes the components at the end of its tick, through the generated setters, then publishes the slot
(`SimStore`, owned by `FrameExtractor`). It writes after the world's delta and before the property delta, where nothing
writes the game, and only what may have changed: every anchor, the parents when the attachments or the live agents
changed, the world of each attached agent and of each agent whose anchor or parent moved, the poses that the delta sent,
and the keys of the agents whose property set moved in a frame that wrote one of them. A store has six slots and room
for half as much again as the live names and the joints of their poses need, since `begin` copies the whole arena. A
spawn or a pose that finds no room makes it again at twice the size that ran out, and a scene change that leaves fewer
than a quarter of its entities live makes it again smaller. Its readers attach to each new store. A frame that finds
every slot held writes nothing and the next frame writes every entity whole. `MCSM_ECS=off` turns the writes off. The
build isolate and the UI subscribe. The build reads the slot it got, runs its systems (gather, placement, skinning
inputs, lights' casters) over the changed entities and writes the instance tables' changed rows (instance tables steps 1
to 6). The UI reads the components it needs (cameras, the shown scene, texts), so its replica can go.

## Exactness

- Values keep their types: the poses stay the float32 values the packed poses carry, transforms stay as the replica
  computes them.
- Plans identical by digest (`route_plan --digests --codec --native`) at every step, D1 identical, captures with the sim
  in its isolate byte for byte, the corpus at the end.
- A checked build (`MCSM_ECS_CHECK=1`) compares the store with the replica each frame in step 2 and fails on the
  first difference. The build isolate compares a snapshot's slot after it applied the snapshot. It holds the slot
  until the next one arrives, and the next one is sent after the snapshot. It compares the live names and their
  order, the entry, the anchor, the parent, the world, both poses and the camera of every entity, and the keys of each
  entity whose property set the replica has made, which are those the build reads. The build isolate's replica gets
  no chore states, which give the moved flag. `route_bench --mirror --ecs-check` compares the moved flag too, over a
  replica fed whole snapshots on the sim's isolate.

## Steps

1. prismarine's step 1 (the package).
2. The schema of the components above and the sim's writes, beside today's messages; the checked comparison in the
   build isolate over Beacon Town, Fred Town, the courtyard and D1's route.
3. The build isolate reads placement, poses and visibility from the store and drops those parts of its replica.
4. The rest of the build's reads, then the UI's; the replicas and the snapshot fields that the store replaced go.
5. The sim's hot state moves into components: the movers' and chores' per-agent data (the movers spec of 2026-12-15).

Each step lands alone, measured as build and record ms and KB a frame (`alloc_check`) on the windows above.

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

The first set covers what the build isolate reads from its replica each frame. The names below are the schema's.

- `Placement`: the Mover anchor and its parent (`LocationInfo`), the world transform the build uses, and flags for
  attached and moved.
- `Pose`: an agent's joints as the packed poses carry them today (`WorldDelta.poseRecords`), in a pool column with each
  skeleton's offset and joint count, and the absolute poses where the replica has them.
- `Visibility`: shown, hidden by script, render layer, and the scene the agent belongs to.
- `LookState`: the property values that the look reads (the keys `LookKeyReads` lists), as ids and numbers, with a
  version that changes when any of them does.
- `Anchor`: the anchors as `WorldDelta.anchorRecords` carries them.
- `Camera`: the current camera's view, from `cameraCurrent`.

Entity ids are dense per session; the tables from agent names to ids go to the readers at each scene add. The order of
agents that the build depends on stays as a column (`order`).

## Writers and readers

The sim writes the components at the end of its tick, through the generated setters, then publishes the slot. The
build isolate and the UI subscribe. The build reads the slot it got, runs its systems (gather, placement, skinning
inputs, lights' casters) over the changed entities and writes the instance tables' changed rows (instance tables
steps 1 to 6). The UI reads the components it needs (cameras, the shown scene, texts), so its replica can go.

## Exactness

- Values keep their types: the poses stay the float32 values the packed poses carry, transforms stay as the replica
  computes them.
- Plans identical by digest (`route_plan --digests --codec --native`) at every step, D1 identical, captures with the sim
  in its isolate byte for byte, the corpus at the end.
- A checked build compares the store with the replica each frame in step 2 and fails on the first difference.

## Steps

1. prismarine's step 1 (the package).
2. The schema of the components above and the sim's writes, beside today's messages; the checked comparison in the
   build isolate over Beacon Town, Fred Town, the courtyard and D1's route.
3. The build isolate reads placement, poses and visibility from the store and drops those parts of its replica.
4. The rest of the build's reads, then the UI's; the replicas and the snapshot fields that the store replaced go.
5. The sim's hot state moves into components: the movers' and chores' per-agent data (the movers spec of 2026-12-15).

Each step lands alone, measured as build and record ms and KB a frame (`alloc_check`) on the windows above.

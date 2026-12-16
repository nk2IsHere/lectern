# Computation on the ECS store

The [frame store](2026-12-15-ecs-frame-store-design.md) carries the sim's state between isolates. Steps 1 to 5 moved
state into it, and the frame's CPU fell by about 1.8 ms: the sim's extraction from 1.76 to 0.45 ms and the build by
0.5 ms in Beacon Town on the RTX 4060 Ti. The hot loops did not move. The sim's chores and poses, and the build's
gather, posing, shadows and plan writer, still walk Dart objects and copy their results into the store or out of it.
The store's columns are never the data that a hot loop computes over, and no loop runs on more than one core. The
owner on 2026-12-16: the computation moves into the ECS, as systems over the store. This spec is that move.

## Goal

The RTX at 3840 × 2160 at 120 fps, a frame graph flat within the stage budgets at the worst 1 %: sim 6 ms, build 7 ms.
On main after 2026-12-16's landings, p50/p90/p99 in ms (census round 6, `worst/runs/c6-*`):

| Window | Sim tick | Of it, movers and poses (p50) | Build |
|---|---|---|---|
| Ep105 Sky City | 6.12 / 6.91 / 8.95 | 3.42 | 4.37 / 6.73 / 11.1 |
| Ep201 Beacon Town | 4.2–5.4 at p50 | about 1.8 | 3.6–4.0 at p50 |
| S1's escape (one-plan frames) | | | 4.6 / 6.8 / 9.3 |

A system over columns runs without pointer chasing, type tests or boxed numbers, and a system over disjoint chunks runs
on several cores at once. The workstation has 16 cores, and the sim and the build use one each.

## Rules

- **The store holds the data of record.** A component that a system computes is not also kept in Dart objects. The
  object path for that data is removed in the same step, not kept beside it.
- **The exe's arithmetic and order.** A system does the same float32 and float64 operations in the same order per
  agent as the code it replaces. Fingerprints of `route_bench`, plan digests and captures stay byte for byte.
- **No allocation per frame** in systems and workers.
- **Static data in native tables.** Clips, skeletons, group masks, mirror tables and meshes' bind data are read-only
  native tables that every isolate reads by id, made once at load.
- **Workers are Dart isolates.** No game logic moves to Rust (owner, 2026-12-10).
- **Change-driven.** A system visits the entities whose inputs changed, by the store's versions, where its output
  holds otherwise.

## The parts

### 1. Parallel systems in prismarine_ecs

A `WorkerPool` of Dart isolates attaches to a writer's store. The writer begins a slot and runs a schedule. A system
that declares itself parallel is split by chunks. The writer sends each worker a range of chunks of the slot that it
builds, in one small message without objects, and waits for every worker's reply. Each worker writes only the rows of
its chunks, so no two isolates write the same memory. Versions are per row and per chunk, so the workers set them
without a race. A system that appends to a change log gets one log per worker, joined in worker order after the
system, which keeps the log's order the same as a single isolate's.

- The tables of a worker can write the slot under construction, and only inside a system's run.
- Read-only native tables (`AssetTable`: typed columns and pools, made once, described and attached like the store)
  hold the static data.
- A system can depend on another system's output for other entities, such as look-at targets. The schedule runs
  such a system after its inputs, in stages, and a stage is parallel only when its systems read nothing that its
  own runs write.
- Measured in a bench: the speed-up of a system over 1, 2, 4 and 8 workers, the round trip of an empty stage, and
  exactness against one isolate.

### 2. The sim's poses as systems

Per agent and frame the poses pass samples each animation binding's clip, mixes the entries of each joint, solves
look-ats and finishes the pose into joint worlds. The numeric core is already struct-of-arrays (`JointFrame`). The
binding walk, the plans per binding (`_PosePlan`), the clip samplers and the skeletons are Dart objects, and the
walk over bindings alone took about 15 % of Sky City's tick (perf.md "The sim's movers phase in Sky City").

- **Asset tables:** each clip's keys and samplers, each skeleton's parents, rest values and bone tables, the group
  masks and the mirror tables, by id.
- **Components:** `Binding` rows per agent in a pool (clip id, time, weight, mask id, mirror, additive, priority and
  the blend fields), written by the chore engine only when a binding's control values change; `PoseLocal` and
  `PoseWorld` pools per agent; `LookAt` (target entity, node, limits).
- **Systems:** sample and mix per agent, the look-at stage after its targets' worlds, finish into `PoseWorld`. The
  first three run parallel over agents. The store's `Pose` component becomes `PoseWorld`, read in place by the
  build and the UI.
- **What stays in Dart:** the chore engine's control (which bindings play, their times and weights, events, Lua).
  The values pass moves in a later part if profiles still show it.

### 3. The build's posing from the store

S1's posing and S2's skin tables read `PoseWorld` and the meshes' bind tables, and a system writes the joint
matrices into the GPU joint table directly, parallel over agents. The build's own posing pass and its Dart joint
objects are removed. In S1's escape posing and joint info were about 18 % of the build.

### 4. The build's gather and shadow casters over components

The gather reads `Placement`, `Visibility` and new `Bounds` and `DrawRefs` components by change, and writes the rows
of the instance tables. The local lights' caster lists come from a system over `Bounds` by light. Both run parallel
over chunks. The frame source's walk of every agent goes.

### 5. Then, by profile

The chores' values pass, the plan writer from components, and particles, each only where the census after parts 2 to 4
still shows it.

## Order and proof

Part 1 (prismarine) and part 2 (mcsm) start together. Part 2 first runs its systems on the sim isolate with the
existing `Schedule`, and uses the workers once part 1 is on main. Parts 3 and 4 follow part 2. Each part is a landing
of its own with:

- fingerprints of Sky City, Beacon Town, Fred Town, the courtyard, the escape and D1's route, identical to main;
- plan digests in the same windows and captures byte for byte on the RTX, D1 included;
- `alloc_check` per isolate;
- the sim tick and the build, one-plan frames, in Sky City, Beacon Town and the escape, as two back-to-back rounds on
  the RTX with the load noted;
- after a part that touches the sim, one corpus at 8 jobs.

The census after each part is the scoreboard.

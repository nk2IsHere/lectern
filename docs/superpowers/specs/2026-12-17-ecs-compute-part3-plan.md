# Computation on the ECS store: part 3 plan

Part 3 of the [design](2026-12-16-ecs-compute-design.md): the build's posing reads the poses of the store and runs as a
chunk system. Quick unit tests and `dart analyze` run on the Mac. Builds, digests, captures, `alloc_check` and timings
run on the workstation.

## The build's posing before this part

The frame source (`runtime_frame_rows.dart`) asks the world for a `JointPoser` of each posed agent over its world pose.
It keeps a copy of the pose's floats and compares it bit for bit in each frame. On a change:

- S1 asks for a palette's joints in the agent's root space. `JointPoser.globalInto` composes each joint from its parent
  into a table of 16 floats a joint. The rows are copied out per palette, and the builder's `_TtJointMath` makes the
  JointInfo block from the agent's world, the rows and the mesh's inverse binds. Skin once copies the blocks into its
  joint table.
- S2 asks for the skin rows of a palette. `_skinRow` composes the joint through `JointPoser.localAt` with
  `JointPrefixes`, multiplies it by the inverse of the rest chain, which it makes once per joint through
  `World.jointLocal`, and keeps three rows a joint in the agent's skin table. The batched skinning copies the rows
  by places into its palettes.

## The design

- **`JointBinds`**, an asset table with one row per skeleton and pose layout: the joint count and per joint the parent,
  the slot in the pose, the rest value and the inverse of the rest chain. vector_math makes the inverse once, as
  `Matrix4.inverted` did.
- **`JointKernel`**: per joint the local matrix from the slot's value or the rest value, as
  `setFromTranslationRotation` makes it, then `identity × local` for a root and `parent × local` for the rest, each
  product in `Matrix4.multiply`'s order and rounded to float32. Then per joint the skin rows of `joint × inverse rest`.
  These are the operations of `JointPoser` and `_skinRow`, one for one.
- **`JointWorlds`**, a `ChunkSystem` over the sim's frame store as the build isolate's reader holds it. It visits the
  entities whose `Pose` changed since its last run and runs the kernel over the pose's floats where they are in the
  slot. It writes into `JointRows`, an asset table of the build's own with one row per entity: its bind, the skeleton
  id that the bind was made for, a run of 16 floats a joint for the joints and one of 12 for the skin rows. It writes
  nothing in the store. It goes to the workers from 8 rows on.
- **`BuildJoints`** owns the tables, the schedule and the pool. Once per bound slot it gives each changed entity
  its bind on the build isolate and runs the schedule. A table that is full is made again at twice its size, every
  entity is posed again and the pool starts again over the new tables. The pool has `MCSM_JOINT_WORKERS` worker
  isolates over the build isolate's reader, 0 for none. The frame sources over one runtime, the shown scene's and each
  UI scene's, share one bind table, kernel and joint rows.
- **The frame source** reads the entity's runs. S2's skin table is the skin run and the places are joint indices. S1's
  rows are copied from the joint run per palette. `jointOrigin` reads the joint run's translation. An agent's pose
  version moves with its entity's `Pose` version, its bind and the store.
- **Without a reader**, in a frame source over a runtime of its own and with `MCSM_ECS=off`, and for a pose that is not
  over a skeleton, the frame source poses through `JointPoser` as before, lazily per joint over the world's poser.
  The sim's view test and its Enlighten probe points are such readers. They read poses during the tick, before the
  store holds them, and the world's other readers refill its poser with the newest pose between their reads. The
  kernel's rows of the first read in a tick missed those refills: Fred Town's probe SH from 1614.5 s differed in its
  fourth digit.

## What goes

The posing of the player's build isolate and of a replica through `JointPoser`: their frame source composes no joint
in Dart. `JointPoser.globalInto`, `JointPrefixes` and `_skinRow` stay for frame sources over a runtime of their own.

## Not in this part

- S1's JointInfo product of the agent's world, the rows and the inverse binds stays in the builder's `_TtJointMath`.
  Skin once copies the JointInfo blocks into its joint table and S2's batch copies rows by places into its palettes.
  Writing them from a system needs a table of each frame's palettes from the builder, with their blocks and places.

## Steps

1. `JointBinds`, `JointKernel` and a data test that compares the kernel with `JointPoser` and `_skinRow` bit for bit.
2. `JointRows`, `JointWorlds` and `BuildJoints`, with a test of the system on one isolate and on 2 workers.
3. The frame source over a replica reads the runs.
4. Checks once at the end: plans by digest in the escape, the courtyard, the Town Fair, Beacon Town, Fred Town and Sky
   City; captures byte for byte on Vulkan, D1 included; `alloc_check`; tests, lints and `flutter analyze`. The build's
   CPU on one-plan frames in the escape, the courtyard, Beacon Town and Sky City against main on the RTX.

## Results

Measured on the workstation against main 479790f58 (part 2 with prismarine b38d792), the branch at 70dd4ed2a.

### Exactness

- Plans by digest over a replica (`route_plan --replica --rows --codec --native --digests`), 30 times in each window,
  are main's: the courtyard, the Town Fair, the escape, Beacon Town, Fred Town and Sky City. The first pass at
  29d0483fa, whose frame sources over a runtime of their own ran the kernel, gave other plans in Fred Town from
  1614.5 s. The probe SH of seven draws differed in its fourth digit, as the sim's Enlighten probe point read its
  `Render LightEnv Node` joint from the kernel's rows of the tick's first read. Main gave its digests again in a
  second run.
- Captures of the player on Vulkan are main's byte for byte, with the same events and audio: D1 24 frames, Beacon Town
  8 and the courtyard 4.
- `JointKernel` against vector_math's products in a unit test, bit for bit, over skeletons with parents after
  children and rotations with zero components. The joint system on one isolate and on 2 workers gives the kernel's
  rows.

### Allocation

`alloc_check` gives main's KB a frame on every isolate: the escape sim 106.0, build 384.4, UI 43.0; Beacon Town sim
131.8, build 181.0 against main's 181.1, UI 11.5. Both trees fail Beacon Town's limits of the sim, 117, and of the
build, 142, by the same amounts. The Fred Town window fails on both trees, as its run finds no store bundle of
checkpoint 69. The alloc lint counts main's places.

### Checks

The tests of mcsm_runtime, mcsm_game and mcsm_look and the player's sim tests pass. mcsm_game's tests peak at
9,157 MB. The lints code_shape, alloc and game_names pass. `flutter analyze` of the player gives main's 7 infos.
`privacy_check` needs the private repository, which the workstation lacks. The analyze lint could not run its Flutter,
clippy and format parts in the container. `dart analyze` of the changed packages on the Mac gives main's infos.

### Timing

The player on the RTX under the timing lock, release builds, the route from its start without snapshots, the build's
CPU in ms at p50, p90 and p99 on the frames of one plan. Load is the machine's load average at the run's start and
end. The joint system runs on the build isolate (`MCSM_JOINT_WORKERS=0`) unless a line says otherwise. The runs of the
escape pose the sim on its isolate (`MCSM_POSE_WORKERS=0`): with 4 pose workers both trees fail there, below. The
other windows pose on 4 workers.

| Window | Run | Load | One-plan build |
|---|---|---|---|
| The escape, 752 to 800 s | main r1 | 2.7, 1.9 | 4.39 / 6.47 / 8.93 |
| | branch r1 | 1.8, 1.7 | 4.03 / 5.72 / 8.31 |
| | main r2 | 1.6, 1.8 | 4.20 / 6.09 / 8.17 |
| | branch r2 | 2.2, 1.7 | 4.15 / 5.77 / 8.20 |
| The courtyard, 3 to 21 s | main r1 | 1.6, 1.3 | 2.00 / 2.43 / 3.60 |
| | branch r1 | 2.8, 2.4 | 1.95 / 2.42 / 3.81 |
| Beacon Town, 435 to 490 s | main r1 | 2.6, 2.1 | 3.09 / 4.15 / 4.99 |
| | branch r1 | 1.5, 1.5 | 2.90 / 3.93 / 4.95 |
| | branch r1, 2 joint workers | 2.2, 1.7 | 2.91 / 3.97 / 4.77 |
| | main r2 | 1.4, 1.5 | 3.10 / 4.22 / 5.08 |
| | branch r2 | 3.0, 2.3 | 2.88 / 3.92 / 4.82 |
| Sky City, 2375 to 2416 s, sim poses on its isolate | main r1 | 2.5, 1.6 | 3.25 / 4.32 / 7.11 |
| | branch r1 | 1.9, 1.6 | 3.27 / 4.51 / 6.99 |
| | branch r2, 2 joint workers | 1.4, 1.4 | 3.14 / 4.17 / 6.34 |
| | main r2 | 2.1, 1.6 | 3.42 / 4.46 / 6.40 |

The build's one-plan median falls by 0.05 to 0.36 ms in the escape, by 0.05 in the courtyard and by 0.19 and 0.22 in
Beacon Town. In Sky City it holds on the build isolate, 3.27 against 3.25 ms, and falls from 3.42 to 3.14 with 2 joint
workers. Main's runs of one window vary by up to 0.19 ms between rounds. The joint system poses every joint of each
changed entity, where `JointPoser` composed only the joints of the palettes asked for and their parents. Sky City's
58 skeletons change in every frame.

### Open items

- S1's JointInfo product of the agent's world, the rows and the inverse binds stays in the builder's `_TtJointMath`,
  with `_JointGroup`, the JointInfo blocks and skin once's joint table. S2's batch copies the rows by places into its
  palettes. A system that writes them needs the agent's world, which the frame source places, and a point in the
  build after the draws are known. The draws that bind JointInfo themselves copy its bytes as they are built.
- Frame sources over a runtime of their own keep `JointPoser`: the sim's view test and probe points, the tests and
  tools, and the player with `MCSM_ECS=off`.
- The system poses every bound entity whose pose changed, also an agent that the frame source asked for once and no
  longer draws.
- A full rows table or bind table is made again at twice its size, and every entity is bound and posed again. Runs are
  not reused.
- `MCSM_JOINT_WORKERS` stays 0 by default. 2 workers gave no clear gain in Beacon Town and one pair's gain in Sky
  City, which more pairs would settle.
- The player fails on main and on the branch with the sim's poses on 4 workers: in the escape from 745 s, "Worker 2
  failed in the system pose mix. RangeError (length): Invalid value: Not in inclusive range 0..127: 130", and in Sky
  City from 2371.6 s a worker that did not finish a stage within 10 s on main, and "Worker 3 failed in the system pose
  mix. RangeError (length): Invalid value: Not in inclusive range 0..32767: 34966" on the branch. These are part 2's
  pose workers.
- The escape's capture fails on both trees for the same reason. Captures of Fred Town, the escape and Sky City were
  not compared.

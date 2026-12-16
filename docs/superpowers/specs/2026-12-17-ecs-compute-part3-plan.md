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
  isolates over the build isolate's reader, 0 for none.
- **The frame source** reads the entity's runs. S2's skin table is the skin run and the places are joint indices. S1's
  rows are copied from the joint run per palette. `jointOrigin` reads the joint run's translation. An agent's pose
  version moves with its entity's `Pose` version, its bind and the store.
- **Without a reader**, in sessions over their own runtime such as tests and tools and with `MCSM_ECS=off`, and for a
  pose that is not over a skeleton, the frame source runs the kernel per agent on its isolate over the pose's floats.
  It keeps the copy of the pose as before to find a change.

## What goes

`JointPoser.globalInto` and its product, `JointPrefixes` and the prefixes of `localAt` and `World.jointLocal`, the
build's use of `JointPoser`, and `_AgentSkin`'s posed table, stamps, rests and prefixes with `_skinRow`.

## Not in this part

- S1's JointInfo product of the agent's world, the rows and the inverse binds stays in the builder's `_TtJointMath`.
  Skin once copies the JointInfo blocks into its joint table and S2's batch copies rows by places into its palettes.
  Writing them from a system needs a table of each frame's palettes from the builder, with their blocks and places.

## Steps

1. `JointBinds`, `JointKernel` and a data test that compares the kernel with `JointPoser` and `_skinRow` bit for bit.
2. `JointRows`, `JointWorlds` and `BuildJoints`, with a test of the system on one isolate and on 2 workers.
3. The frame source reads the runs. The build's posing paths go.
4. Checks once at the end: plans by digest in the escape, the courtyard, the Town Fair, Beacon Town, Fred Town and Sky
   City; captures byte for byte on Vulkan, D1 included; `alloc_check`; tests, lints and `flutter analyze`. The build's
   CPU on one-plan frames in the escape, the courtyard, Beacon Town and Sky City against main on the RTX.

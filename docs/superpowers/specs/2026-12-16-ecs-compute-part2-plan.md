# Computation on the ECS store: part 2 plan

Part 2 of the [design](2026-12-16-ecs-compute-design.md): the sim's poses pass runs as a system over components on a
pool of worker isolates. Quick unit tests and `dart analyze` run on the Mac. Builds, player runs, fingerprints,
digests, captures, `alloc_check` and timings run on the workstation.

## The split between control and computation

The chore engine keeps its control in Dart. Its walk over the playing chores decides which bindings play, at which
time, weight, priority, mask and mirror, and solves the look-ats. It no longer samples a clip, makes a joint entry or
mixes a joint. Each binding that adds joints writes one record into its agent's `Binding.ops` pool instead, with the
ids of asset tables in place of the clip, the skeleton and the mask. A system then runs each agent's records over the
columns, the pools and the asset tables.

The control writes every playing binding's record in each frame. The times of nearly every binding move in each
frame, and the store's setters mark an agent changed only when bits differ. A change-driven control, which writes a
record only where a controller moved, is a later step if a profile shows the walk.

## The pose store

The computation needs a writable slot in every frame, as the agents' joint values of one frame are the blend base of
the next. A reader of the sim's frame store may hold every slot, so the poses have a store of their own,
`PoseStore`, which only the sim's isolate writes and only its workers read. Its slot of a frame stays bound until the
next frame's poses pass, where every reader on the sim's isolate reads it. The sim's frame store copies the changed
`PoseWorld` ranges into its own `Pose` at the extraction, a bulk copy per agent.

The schema is `packages/mcsm_chore/lib/src/pose/poses.yaml`. One entity per posed agent, by its lower-cased name.

| Component | Fields | Written by |
|---|---|---|
| `Binding` | the run of the schedule that runs the agent, the skeleton's row, `ops: pool f64[8]`, `values: pool f32[8]` for literal joint values | the control, before each run |
| `PoseLocal` | the joint values that the next frame blends from, by name slot | the system |
| `PoseAbsolute` | the absolute pose, two ranges | the system |
| `PoseWorld` | the pose, two ranges | the system |
| `PoseHints` | the key search hints of each sampled track | the system |
| `PoseRun` (single) | the run that the system runs | the control |

The two ranges of `PoseAbsolute` and `PoseWorld` are the two pose lists that each agent alternated between, so that the
state of the last frame keeps its map while the new one is written. Each finish writes the range that the latest state
does not hold. The pose maps of `AgentState` become views over these ranges, two per agent and kind. They read the
store in place, implement `PoseReader` and keep the identity changes that the replicas and the deltas use.

## Asset tables

`PoseAssets` holds `AssetTable`s made at the first use of a skeleton, a plan or a mask and never changed after:

- skeletons: per joint the rest value, the bone's scale and rotation adjust, and the name slot (a skeleton with
  repeated joint names keeps one value per name);
- plans: per clip, skeleton, group mask and mirror table the clip joints in sample order, each with its target joint,
  mask weight, rotation and translation samplers or rest values and, when mirrored, the constants of the mirror's
  stored-space transform; then the joints that an additive mask reaches without a track;
- samplers: the address of the clip layer's native key pool, the first key time, the keys, the first value, the
  width, the step and sorted flags and the value of a track with one key;
- masks: a group mask's weight per joint, and the mesh joints of an agent's run-time skeleton.

A table that is full is made again at twice its size with its rows copied, and the worker pool starts again over the
new tables. Until the new pool replies, the schedule runs on the sim's isolate, which gives the same bytes. A clip's key
pool stays alive while a binding holds the clip, and only bindings that hold their clip write records.

## The ops

Each record has eight float64 words: the op, the layer and six arguments. Integers are exact in a float64.

| Op | Effect |
|---|---|
| `sample` | samples a plan at a time into a layer, with the weight, priority, additive mix and hint base, and adds the additive mask's identity entries when asked |
| `entry` | adds one literal value from `Binding.values` to a joint of a layer |
| `merge` | mixes each joint of a child layer and adds its main and additive parts to the parent, as `addMixedAt` did |
| `cover`, `covered` | adds identity entries for the joints that a nested chore's mask reaches and its layers leave out |
| `blend`, `blendEntry`, `blendEnd` | S2's blend graph, the entries' samples summed per joint and normalised |
| `finish` | finishes a layer into one range of the agent's pose: the main mix over the held value, the additive part, the hold rules, the mesh joints and the private looks that follow it as `look` records |

The order of the records is the order of the old walk, and the system adds the entries of each joint in that order.
The kernels are `JointFrame`'s, operation for operation. The values that the control alone can make stay literal:
a chore's `SkeletonPoseValue` bones and the private look nodes, which the control mixes from the look-ats' solutions.

## The system

`PoseMix` is one `ChunkSystem` over the agents that have `Binding`. It runs the records of each agent whose
`Binding.run` is the `PoseRun.run` of the schedule's run, in per-isolate scratch, and writes `PoseLocal`, the two
ranges and the hints of its own rows. Its scratch holds the value slots and the entry chains of one agent at a time.
The look-ats' axis chores are records of their host like any nested chore.

The poses pass runs the schedule once per attachment depth that holds parents of posed agents, as the parents were
mixed ahead of their children's gather, then once for the rest. The render step's mix of the held skeletons runs it
once more over those agents.

A stage of the pool splits its rows into parts at multiples of 32 rows, for the bit columns, and runs on the workers
from 64 rows on. Sky City has 58 posed skeletons in one chunk. prismarine's chunk systems get a part size and a least
row count of their own: a stage whose systems write no bit field splits at any row.

## What goes

`_PosePlan` and `_addPlanEntries`, the engine's `JointFrame` and `JointLayer` and the joint half of the gather's
layers, `_Current`'s joint value lists, `mainA`, `mainB`, the posed and absolute lists, `_JointMap`, and the world's
recording of the poses. `JointFrame`'s kernels move into the system.

## Steps

1. prismarine: the part size and least rows of a chunk system, with tests.
2. The schema, `PoseAssets`, the record writer and the system, with a test that runs the records of a gathered frame
   on one isolate and on 1, 2 and 4 workers and compares the bytes.
3. The engine's poses pass writes records, runs the schedule and makes its states from the views. The tests of
   mcsm_chore and mcsm_runtime pass unchanged.
4. The world, the sim's frame store, the snapshot and the extraction read the views. The session starts the pool with
   `MCSM_POSE_WORKERS` workers, 4 by default, 0 for none.
5. Checks once at the end: the fingerprints, digests, captures, `alloc_check`, tests and lints of the brief, and the sim's
   tick and movers phase in Sky City and Beacon Town on 0, 1, 2 and 4 workers against main on the RTX.

## Not in this part

- The look-at's solve, which reads the world's poses of the last frame, and the private look nodes stay in the
  control. They are about 4 % of Sky City's sim.
- The values pass.
- A control that writes only the records whose controllers moved.

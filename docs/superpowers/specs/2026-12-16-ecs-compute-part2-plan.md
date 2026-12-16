# Computation on the ECS store: part 2 plan

Part 2 of the [design](2026-12-16-ecs-compute-design.md): the sim's poses pass runs as a system over components on a
pool of worker isolates. Quick unit tests and `dart analyze` run on the Mac. Builds, player runs, fingerprints,
digests, captures, `alloc_check` and timings run on the workstation.

## The split between control and computation

The chore engine keeps its control in Dart. Its walk over the playing chores decides which bindings play at which
time, weight, priority, mask and mirror. It also solves the look-ats. It no longer samples a clip, makes a joint entry or
mixes a joint. Each binding that adds joints writes one record into its agent's `Binding.ops` pool instead, with the
ids of asset tables in place of the clip, the skeleton and the mask. A system then runs each agent's records over the
columns, the pools and the asset tables.

The control writes every playing binding's record in each frame. The times of nearly every binding move in each
frame. The store's setters mark an agent changed only when bits differ. A change-driven control, which writes a
record only where a controller moved, is a later step if a profile shows the walk.

## The pose store

The computation needs a writable slot in every frame, as the agents' joint values of one frame are the blend base of
the next. A reader of the sim's frame store may hold every slot. The poses have a store of their own,
`ChorePoses`, which only the sim's isolate writes and only its workers read. Its slot of a frame stays bound until the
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

The two ranges of `PoseAbsolute` and `PoseWorld` are the two pose lists of each agent. The state of the last
frame keeps its map while the new one is written. Each finish writes the range that the latest state
does not hold. The pose maps of `AgentState` become views over these ranges, two per agent and kind. They read the
store in place, implement `PoseReader` and keep the identity changes that the replicas and the deltas use.

## Asset tables

`PoseAssets` holds `AssetTable`s made at the first use of a skeleton, a plan or a mask and not changed after:

- skeletons: per joint the rest value, the bone's scale and rotation adjust and the name slot, one per distinct name;
- plans: per clip, skeleton, group mask and mirror table the clip joints in sample order, each with its target joint,
  mask weight, rotation and translation samplers or rest values and, when mirrored, the constants of the mirror's
  stored-space transform; then the joints that an additive mask reaches without a track;
- samplers: the address of the clip layer's native key pool, the first key time, the keys, the first value, the
  width, the step and sorted flags and the value of a track with one key;
- masks: a group mask's weight per joint and the mesh joints of an agent's run-time skeleton.

A table that is full is made again at twice its size with its rows copied. The worker pool starts again over the new
tables. Until the new pool replies, the schedule runs on the sim's isolate, which gives the same bytes. A clip's key
pool stays alive while a binding holds the clip. Only bindings that hold their clip write records.

## The ops

Each record has eight float64 words: the op, the layer and six arguments. Integers are exact in a float64.

| Op | Effect |
|---|---|
| `sample` | samples a plan at a time into a layer, with the weight, priority, additive mix and hint base. Adds the additive mask's identity entries when asked |
| `entry` | adds one literal value from `Binding.values` to a joint of a layer |
| `merge` | mixes each joint of a child layer and adds its main and additive parts to the parent, as `addMixedAt` did |
| `cover`, `covered` | adds identity entries for the joints that a nested chore's mask reaches and its layers leave out |
| `blend`, `blendEntry`, `blendEnd` | S2's blend graph, the entries' samples summed per joint and normalised |
| `finish` | finishes a layer into one range of the agent's pose: the main mix over the held value, the additive part, the hold rules, the mesh joints and the private looks that follow it as `look` records |

The order of the records is the order of the old walk. The system adds the entries of each joint in that order.
The kernels are `JointFrame`'s, operation for operation. The values that the control alone can make stay literal:
a chore's `SkeletonPoseValue` bones and the private look nodes, which the control mixes from the look-ats' solutions.

## The system

`PoseMix` is one `ChunkSystem` over the agents that have `Binding`. It runs the records of each agent whose
`Binding.run` is the `PoseRun.run` of the schedule's run in per-isolate scratch. It writes `PoseLocal`, the two
ranges and the hints of its own rows. Its scratch holds the value slots and the entry chains of one agent at a time.
The look-ats' axis chores are records of their host like any nested chore.

The poses pass runs the schedule once per attachment depth that holds parents of posed agents, as the parents were
mixed ahead of their children's gather, then once for the rest. The render step's mix of the held skeletons runs it
once more over those agents.

prismarine's chunk systems get a least row count of their own. A stage whose systems write no bit field splits its
rows at any row. `PoseMix` writes no bit field and goes to the workers from 4 rows on. Sky City has 58 posed
skeletons in one chunk. A run of fewer than 256 records, such as the parents of an attachment depth or the held
skeletons, mixes on the sim's isolate, where it costs less than the workers' hand-off.

## What goes

`_PosePlan` and `_addPlanEntries`, the engine's `JointFrame` and `JointLayer` and the joint half of the gather's
layers, `_Current`'s joint value lists, `mainA`, `mainB`, the posed and absolute lists and `_JointMap`.
`JointFrame`'s kernels move into the system as `PoseMixer`. The world keeps its records of the poses, which now hold
the views. The sim's frame store copies the views' floats whole.

## Steps

1. prismarine: the least row count of a chunk system and splits at any row for stages without bit fields, with tests.
2. The schema, `PoseAssets`, the record writer and the system, with a test that runs the records of a gathered frame
   on one isolate and on 1, 2 and 4 workers and compares the bytes.
3. The engine's poses pass writes records, runs the schedule and makes its states from the views. The tests of
   mcsm_chore and mcsm_runtime pass unchanged.
4. The world, the sim's frame store, the snapshot and the extraction read the views. The player's sim and route_bench
   start the pool with `MCSM_POSE_WORKERS` workers, 4 by default, 0 for none. Other sessions mix on their isolate.
5. Checks once at the end: the fingerprints, digests, captures, `alloc_check`, tests and lints of the brief. The sim's
   tick and movers phase in Sky City and Beacon Town on 0, 1, 2 and 4 workers against main on the RTX.

## Not in this part

- The look-at's solve and the private look nodes stay in the control. The solve reads the world's poses of the last
  frame. They are about 4 % of Sky City's sim.
- The values pass.
- A control that writes only the records whose controllers moved.

## Results

Measured on the workstation against main 22a116e03, the branch at f4e865959 with prismarine b360aef. The poses run on 4
workers unless a line says otherwise. The asset table fix 0f394587b came after the second pass. Its checks are
mcsm_game's tests and the fingerprints of Sky City and Beacon Town, which are main's.

### Exactness

- `route_bench` fingerprints are main's byte for byte: the courtyard (ep102-court to 20 s), D1's route (the treehouse
  seed to 60 s), the Witherstorm escape (origperf-wither to 800 s), Beacon Town (ep201-owner to 490 s), Fred Town (route
  20261121-214458 to 1620 s) and Sky City (ep105-A to 2417 s).
- Plan digests over a replica are main's in Beacon Town, the escape and the courtyard, 30 each.
- Captures of the player on Vulkan (tree 44f6df087) are main's byte for byte: D1 24 frames, Beacon Town 8, Fred Town 5,
  the courtyard 4, with the same events and audio. The later commits change no value: an int plus 0.0 is the int's
  double.

### Allocation

`alloc_check`, KB a frame of the sim's isolate:

| Window | main | branch before the word fix | branch |
|---|---|---|---|
| Witherstorm escape | 107.5 | 136.2 | 105.9 |
| Beacon Town | 90.2 | 128.6 | 89.8 |

The build's and the UI's numbers are main's. mcsm_game's tests peak at 8,253 MB on the branch with the asset table fix,
12,961 MB without it and 7,508 MB on main. The Fred Town window fails on both trees, as its run finds no store bundle
of checkpoint 69. The courtyard window starts in another scene on both trees.

AOT in Dart 3.13.5 on x64 compiles `int.toDouble()` as a call to `_Double.fromInteger`, which boxes each result, 16
bytes. An int plus 0.0 converts in registers. A test program and the player's disassembly show both forms. The record
writers used `toDouble()` for every integer word, which was the branch's whole excess. Main's player has 357 such
calls, some in per-frame code: `FrameRecorder._drain`, `LookFrame._lightPrint`, `LookFrame._groupKeys`,
`UiAgentReader.read` and the post, shadow, particle, text and outline plans. The alloc lint does not count them.

The pose workers' isolates are outside `alloc_check`. In the player's disassembly `PoseMix` and `PoseMixer` box no
double. Their int boxes allocate only for values past 2^30. Their scratch allocates only when it grows.

### Timing

The player on the RTX under the timing lock, release builds, the route from its start without snapshots, ms at p50,
p90 and p99 of the window. Load is the machine's load average at the run's start and end. Runs of the same round are
back to back, with other agents' runs of the lock between them.

| Window | Run | Load | Tick | Movers | Chores | Build CPU |
|---|---|---|---|---|---|---|
| Sky City, ep105-A 2371.6 to 2418 s | main r1 | 11.3, 5.3 | 8.69 / 10.00 / 14.62 | 4.82 / 5.50 / 8.49 | 2.14 | 5.35 |
| | main r4 | 12.3, 7.2 | 8.04 / 10.20 / 13.04 | 4.22 / 5.46 / 7.19 | 1.98 | 5.25 |
| | branch r4 | 6.4, 13.3 | 9.08 / 12.74 / 20.65 | 3.62 / 5.42 / 8.30 | 2.95 | 7.80 |
| | main r5 | 9.3, 4.0 | 7.41 / 8.51 / 13.72 | 4.00 / 4.61 / 6.87 | 1.84 | 4.60 |
| | branch r5 | 3.9, 2.8 | 4.53 / 5.94 / 8.54 | 1.87 / 2.29 / 2.96 | 1.37 | 3.82 |
| Beacon Town, ep201-owner 430 to 492 s | main r1 | 5.0, 4.1 | 3.95 / 5.12 / 7.03 | 1.43 / 1.89 / 2.67 | 0.84 | 3.27 |
| | branch r4 | 7.3, 3.7 | 3.38 / 4.05 / 5.04 | 1.01 / 1.20 / 1.52 | 0.75 | 3.19 |
| | branch r5 | 2.5, 4.2 | 4.12 / 5.10 / 6.63 | 1.23 / 1.50 / 2.00 | 0.97 | 3.59 |
| | main r5 | 3.8, 2.0 | 3.66 / 4.36 / 5.28 | 1.32 / 1.62 / 1.97 | 0.76 | 2.99 |

The branch's Sky City run of round 4 overlapped the second pass of the checks, six `route_bench` runs and the test
suites of this branch. Its chores and build grew with it. In round 5 the movers phase of Sky City falls from 4.0 to
1.9 ms and the tick from 7.4 to 4.5 ms, with main's run at the higher load. Main's Beacon Town run of round 4
overlapped main's test suite at load 21.6 and is left out.

Beacon Town's round 5 ran both trees at loads from 2 to 4. The movers phase falls from 1.32 to 1.23 ms, while the chores
phase grows from 0.76 to 0.97 ms and the build from 2.99 to 3.59 ms. The tick grows from 3.66 to 4.12 ms. The branch's
round 4 run reads 3.38 ms. The runs of one tree vary by more than the difference. The cause of the larger chores and
build in round 5 is not known. The candidates are the four pool workers, which spin for 50 µs after each stage. Another
candidate is the extraction's copy of every pose view.

The speed-up by the number of workers was not measured. The runs on 0, 1 and 2 workers were stopped for the
hand-back.

### Open items

- The look-at's solve and the private look nodes stay in the control. No `LookAt` component exists yet.
- The control walks every playing binding in each frame and writes all its records.
- Asset rows are not reused. A table that fills is made again at twice its size, 6 times on Sky City's route. The pool
  restarts over each new table.
- The snapshot holds the pose store's values under new codecs. The branch reads none of main's snapshots. Runs that
  start from a snapshot need new ones.
- prismarine b360aef (the least row count of a chunk system) needs its landing and the pin. mcsm_chore depends on
  prismarine_ecs at 1f0bf79 until then.
- perf.md still mentions `JointFrame` in the poses pass.
- `int.toDouble()` in main's per-frame code, above.
- mcsm_game's tests peak 0.7 GB above main. Every session's first pose store has room for Sky City's records. The
  asset tables are freed by `close` or by a Dart finalizer, which does not run when a test's isolate ends.
- The speed-up by workers, 0, 1, 2 and 4, in Sky City and Beacon Town.

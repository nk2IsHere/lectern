# Computation on the ECS store: part 5 plan

Part 5 of the [design](2026-12-16-ecs-compute-design.md): the build's draw making of each agent as systems over the
store. The owner on 2026-12-17: no game data is manipulated outside the ECS store; each object path moves into
components and systems, and the old path is removed. Quick unit tests and `dart analyze` run on the Mac. Builds,
digests, captures, `alloc_check`, profiles and timings run on the workstation.

## Where the time goes

Part 4's profiles of main on the RTX gave S1's agents' draws 41 % of the escape's build, of them the joints and posed
boxes about 12 %. Part 3 moved the posing into `JointWorlds` over the sim store. What stays in the agents' draws:

- S1's JointInfo blocks. The frame source copied each palette's joints out of `BuildJoints`' rows into kept lists,
  compared them with the last frame's, and gave them a fill number (`rowsFill`). The builder's `_TtJointMath` then made
  the block from the agent's world, the copied rows and the mesh's inverse binds as Matrix4 objects. `_JointGroup`
  shared a block between palettes of the same joints. The caster boxes and the LightEnv points read the same copies.
- Skin once's joint table, which copies the JointInfo blocks into ranges, and S2's batched skinning, which copies the
  skin rows by places into its palettes.
- MaterialParams, written whole when the lighting moves, the lighting solve and the caster boxes of each set.
- The shadow passes' draw lists, 9 to 18 % of the build.

## The design

### 1. Joints straight from the build's joint rows

- **`JointTable`** on `SceneAgent` replaces `SceneAgent.joints`. `poseJoints(palette)` gives each palette joint's
  index in a table of 16 floats a joint in Matrix4's order. A frame source over a replica gives the entity's run of
  `BuildJoints`' joint rows, which `JointWorlds` wrote, copied once per pose into a list of the agent's own. A frame
  source over a runtime of its own gives its posed table of `JointPoser.globalInto`. `jointsVersion` moves with each
  pose and is unique over the agents' joint states, as agents of one name in several sources share a builder's memo
  by name.
- **One kind of float list in the readers.** AOT reads a float list through a call that boxes each float wherever a
  loop can meet more than one kind of list: the build's native rows, views of them and Dart's own lists. Part 3's
  readers met all three, which put Beacon Town over its allocation budget (below). The frame source therefore copies
  an entity's skin rows and joints with one `setRange` per pose into lists of the agent's own, and the readers read
  only such lists.
- **`JointInfoMath`** makes a palette's block from the agent's world, the joint table by index and the binds as one
  list of floats, made once per palette state. These are `_TtJointMath`'s float operations in the same order.
- **Changes.** A palette state keeps its block while the world's bits, the table, the run and the version hold. When
  only the joints moved, the block is written into the ring's next block and kept as the last one when both hold the
  same bits, as the old compare of the rows kept it.
- **The caster boxes and LightEnv points** read the joint table by index and keep a box by the table's version.
- **What goes:** `SceneAgent.joints`, the frame source's `_joints`, its kept joint rows and their spare lists,
  `rowsFill`, `_JointGroup`, and `_TtJointMath` over Matrix4 binds.
- **Skin once and S2's palettes.** Skin once keeps copying each changed JointInfo block into its range of the joint
  table, and S2's batch keeps copying the skin rows by places from the entity's run. A system that writes them in place
  needs the frame's table layout before the draws are made, which the builder finds only at the dispatch. That is the
  next step of this part, with the draw state below.

### 2. Each agent's draw state as components of the build store

On part 4's build store (`build.yaml`), which is on main but not on this part's base:

- **Entities:** each S1 set of a drawn agent and each S2 batch, beside part 4's casters.
- **Components:** `DrawSet` (the agent's entity, the mesh, palette and material ids), `Lit` (the lighting members of
  MaterialParams, with the light ids and the solve's inputs), `SetBounds` (the posed sphere and box) and `CasterBox`.
  A system writes the MaterialParams bytes of the changed sets into the plan's native blocks
  (`NativePlanBlocks`), the lighting members only when the solve moved.
- **Systems:** `SolveLights` over the sets whose agent moved or whose lights changed, `PoseBounds` over the sets of
  the agents whose joints moved, from `BuildJoints`' rows, and `WriteParams` over the changed `Lit` rows. Each runs on
  the build isolate unless its rows in a frame pass a threshold, as part 4 found workers slower for a few changed
  rows.
- **What goes:** `_AgentSets.heldBy`, the sets' Dart lighting memos and caster box memos.

### 3. The shadow passes' draw lists from the components

The shadow passes read `CasterBox` and the light bits of part 4's `Reach` and keep each face's list by the changed
rows, in place of the walk of each light's casters.

## Part 3's allocation in Beacon Town

The gate's `alloc_check` of part 3 failed in Beacon Town only: the sim's isolate at 131.8 KB a frame and the build's at
181.1, against main's 89.8 and 107.0 and the budgets 117 and 142. The agents' data copy on the workstation lacks the
save store of the window's route, whose start then differs, and gave every tree the higher numbers; over the gate's
data mirror the trees differ. `alloc_run --phases --groups` put the bytes in the sim's render step (9.4 to 51.4 KB)
and the build's collect group (12.9 to 87.1 KB). Neither runs part 3's new code on the sim's isolate, and a variant
whose `_storeRows` returned before it read the store still allocated as much. The bytes come from the compiled code:
with the store path reachable, the readers of `SkinTable.rows`, such as `viewWorldOf` that the sim's view test and
the build's gather run for every agent, and the skin batch's and the rig volumes' loops, met a view of the native rows
beside Dart's own lists, and each float that they read was boxed. Giving the whole native table in place of the view
left the numbers as they were; copying the rows into the agent's own list brought them to main's. The fix is commit
b702093fa on `fix-ecsc3-alloc` (part 3 alone) and the copies in this part's `JointTable`.

## Steps

1. `JointTable`, `JointInfoMath` and the caster boxes and LightEnv points over the table, with a unit test of the
   kernel against vector_math bit for bit. Built.
2. Skin once's joint table and S2's palettes written in place from the rows, once the layout is known before the draws.
3. The draw state as components of the build store, after a rebase on part 4.
4. The shadow passes' draw lists from the components.
5. Checks once at the end: plans by digest in the escape, the courtyard, the Town Fair, Beacon Town, Fred Town and Sky
   City; captures byte for byte on Vulkan (D1, Beacon Town, the courtyard); `alloc_check`; tests, lints and
   `flutter analyze`. The build's one-plan CPU in the escape, the courtyard, Beacon Town and Sky City against main on
   the RTX.

## Results

Measured on the workstation, the branch at afae3ddd2 (step 1 and the copies), part 3's head 70dd4ed2a, main 58d166da9
(part 4 and part 2) and `fix-ecsc3-alloc` b702093fa (part 3 and its fix alone).

### Exactness

- Plans by digest over a replica (`route_plan --replica --rows --codec --native --digests`), 30 times in each window,
  are part 3's, which were main's: the courtyard, the Town Fair, the escape, Beacon Town, Fred Town and Sky City.
  `fix-ecsc3-alloc` gives part 3's in Beacon Town and the escape.
- Plans by digest from frame sources over a runtime of their own (`route_plan` without `--replica`), which pose through
  `JointPoser` and read the posed table, are part 3's in the courtyard and the escape, 20 times each.
- Captures of the player on Vulkan are part 3's byte for byte, with the same events and audio: D1 24 frames, Beacon
  Town 8 and the courtyard 4.
- `JointInfoMath` against vector_math's `w · posed · bind`, mirrored, bit for bit in a unit test, with joints by index
  after another agent's run, a joint the skeleton lacks, fewer binds than joints and no table.

### Allocation

`alloc_check` over the gate's data mirror, KB a frame of the sim, the build and the UI:

| Window | Main | Part 3 | Part 3 and its fix | Branch |
|---|---|---|---|---|
| The courtyard | 79.4, 241.5, 51.7 | 79.4, 243.2, 51.7 | 79.4, 243.2, 51.7 | 79.4, 243.2, 51.7 |
| The escape | 122.8, 590.0, 179.1 | 123.8, 592.7, 179.1 | 123.8, 592.7, 179.1 | 123.9, 592.7, 179.1 |
| Beacon Town | 89.8, 106.7, 11.5 | 131.8, 181.0, 11.5 | 89.8, 106.8, 11.5 | 89.8, 107.0, 11.5 |
| Fred Town | 159.2, 187.7, 25.3 | 177.5, 219.1, 25.3 | 159.2, 187.4, 25.3 | 159.1, 187.4, 25.3 |

Every window is within its budget on the branch and on `fix-ecsc3-alloc`. Part 3 fails Beacon Town's. The S1 windows'
1.7 and 2.7 KB of the build over main are part 3's head too, which lacks part 4. The alloc lint's counts went down,
and its baseline is lowered.

### Checks

The tests of mcsm_runtime, mcsm_game (peak 9,354 MB), mcsm_look and the player's sim tests pass. The lints code_shape,
alloc and game_names pass. `flutter analyze` of the player gives main's 7 infos. `dart analyze` of mcsm_look and
mcsm_game on the Mac gives main's one info each. `privacy_check` needs the private repository, which the workstation
lacks, and the analyze lint's Flutter, clippy and format parts do not run in the container.

### Timing

The player on the RTX under the timing lock, release builds, each route from its start without snapshots, the build's
CPU in ms at p50, p90 and p99 on the frames of one plan. Load is the machine's load average at the run's start and
end. The escape and Sky City pose the sim on its isolate, the courtyard and Beacon Town on 4 workers. The joint system
runs on the build isolate. Main has part 4, which the branch lacks. Part 3's head is the branch's base.

| Window | Run | Load | One-plan build |
|---|---|---|---|
| The escape, 752 to 800 s | main, under a gate's tests | 6.6, 7.7 | 7.56 / 9.93 / 13.30 |
| | branch | 3.7, 2.4 | 4.01 / 5.44 / 7.88 |
| | main | 2.8, 1.9 | 3.98 / 5.93 / 7.91 |
| | branch | 1.3, 1.3 | 3.99 / 5.67 / 7.70 |
| | part 3's head | 1.5, 1.6 | 3.99 / 5.69 / 7.71 |
| | branch | 1.6, 1.6 | 4.18 / 6.34 / 9.06 |
| The courtyard, 3 to 21 s | branch | 2.1, 2.0 | 2.05 / 2.42 / 3.99 |
| | main | 1.6, 2.1 | 1.73 / 2.08 / 3.48 |
| | part 3's head | 1.5, 1.3 | 2.00 / 2.39 / 3.81 |
| | branch | 1.2, 1.1 | 1.89 / 2.33 / 3.82 |
| Beacon Town, 435 to 490 s | branch, the load rising in the run | 1.5, 4.3 | 3.68 / 4.97 / 7.64 |
| | main | 2.4, 1.6 | 3.05 / 4.14 / 4.96 |
| Sky City, 2375 to 2416 s | branch | 1.9, 1.4 | 3.29 / 4.47 / 6.99 |
| | main | 2.9, 1.5 | 3.19 / 4.13 / 5.70 |

Step 1 gives no gain that the runs show. Against part 3's head the courtyard's median falls by 0.11 ms in one pair and
the escape's rises by 0.19 in the other, which is within the spread of one tree's runs. The JointInfo blocks, their
copies and the posed boxes were about 12 % of the escape's build in part 4's profile of main. Main's courtyard is
0.3 ms faster than part 3's head and the branch, which is part 4's work on S1's view and walks. Beacon Town's branch
run was slower in the sim's tick too, 4.24 against 3.32 ms at the median, as the machine's load rose during it. It
was not repeated.

### Open items

- Skin once's joint table and S2's palettes still copy the JointInfo blocks and the skin rows. Writing them in place
  needs the frame's layout of the tables before the draws are made.
- The frame source copies each changed entity's joints and skin rows once per pose into lists of the agent's own.
  Native lists in every reader, `_identityRows` and the posed tables included, would let the readers read the rows in
  place.
- Steps 2 and 3 need part 4's build store and start after the rebase.
- Captures of Fred Town, the escape and Sky City were not compared. The player with `MCSM_ECS=off` was not run.
- Beacon Town's timing needs a pair at a steady load.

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

### 2. Skin once's joint table and S2's palettes in place

- **The held layout.** Skin once lays out its joint table at the dispatch, after the passes: a range per JointInfo
  block in the order of the blocks' first places, as long as the longest span of its places. The layout of the last
  dispatch is known before the draws, and it is the frame's layout in every frame whose places are last frame's in the
  same order with the same spans. A palette state with a range in this held layout writes its JointInfo bytes in place
  into that range of the buffer that the next dispatch turns to, and the dispatch copies only the ranges that its
  buffer does not hold yet. The buffer is free: a plan holds a buffer until the third plan after it.
- **A new layout.** A frame whose places changed lays out again at the dispatch. The states in the table first copy
  their bytes into blocks of their own, and then the dispatch copies every range as before. A palette without a range,
  a new one or one of a draw that binds JointInfo itself, writes a block of its own.
- **One kind of list.** Every float list that JointInfoMath writes is a view of a byte buffer, the table's ranges and
  the states' own blocks alike. AOT stores a float through a call that boxes it where a loop meets more than one kind.
- **S2's palettes.** The batch writes each palette's rows from the agent's skin rows by places into its range of the
  batch's texels. A palette whose draw, rows, places, first texel and pose version are last frame's is not read: the
  texels hold its rows as last frame wrote them.
- **Not in this step.** A layout from the components, a range per palette entity that holds while the entity lives,
  would let a system write every block before the draws. It changes the table's bytes and so every plan's digest, and
  the step keeps the plans byte for byte.

### 3. Each agent's draw state as components of the build store

On part 4's build store (`build.yaml`), in a store of S1's views (`AgentBoxes`, the look store):

- **The walk in passes.** A view's walk of its agents runs as three passes over the agents in the view's order: each
  agent placed with its look, sets, memo and bounds (`PlaceBounds`), then the lighting of every agent's objects
  (`SolveLights`), then the draws. An agent's own steps keep their order. No pass reads what a later pass of another
  agent writes: the solve's probe states, the joint tables and the memos are each agent's own, and the duplicates of
  the stage read the bounds of the agents before them as the draws pass meets them. A record of the walk holds what
  the builder's shared scratch held for one agent.
- **Entities:** each S1 agent of a view whose caster box the shadows read, and each lit object of an agent in a view,
  beside part 4's casters.
- **`BoxPose` and `CasterBox`.** The view's walk writes each caster's world times its render scale, the version of its
  joint table and its caster skin into `BoxPose`. `PoseBounds`, a chunk system over the poses that changed, writes the
  posed box of the palette spheres, or the union of the meshes' boxes, and its eight corners into `CasterBox` before
  the shadows read them. `CasterBoxMath` makes them from the joint table by index and the binds as one list of floats,
  with vector_math's float operations in the same order. The joint tables and caster skins are Dart lists beside the
  store, which keeps the system on the build isolate. The view test of an agent out of its bind-pose spheres reads the
  same posed box at once.
- **`SetBounds`.** `PlaceBounds` writes each object's sphere, its sets' spheres through the agent's world merged in the
  order of the sets, for the agents that moved and for rows that the store gave anew. The solve, the view test, the
  view depth and the stage duplicates read the rows.
- **`Lit` and `LitHeld`.** `SolveLights` packs each object's lighting into its `Lit`, the lighting members of
  MaterialParams in the block's layout, when the solve gives another lighting. `WriteParams` writes a set's block from
  its object's `Lit`, two range copies. `LitHeld` holds the lighting that the blocks of the memo's kept sets hold, and
  each memo has a stamp that its rows carry. The lighting moved, and the kept sets' blocks are written again, unless
  the memo's rows hold this frame's lighting objects or their `LitHeld` holds their `Lit` bit for bit, as the memo's
  packed copy decided before.
- **Not built.** `DrawSet` and the held check of an agent's sets: the sets are the rig's primitives and materials,
  Dart objects that the draws are made from, and `_AgentSets.heldBy` compares the identities of the frame source's
  key set, mesh list and texture swaps and of the look. A row holds them once the frame source gives them as integer
  versions. `PlaceBounds` and `SolveLights` run on the build isolate: the solve's lights by group, slot-0 hysteresis
  and LightEnv samples are Dart objects of the frame. `WriteParams` into the plan's native blocks needs the plan
  writer to give the builder a block of the frame to write in place.
- **What goes:** the caster skins' Matrix4 skins, `_posedBox`, `_casterCorners`, `_Bounds`' spheres, the packed
  lighting by object, the memo's packed copy of the lighting and its lightings, the lighting scratch and the walk's
  shared scratch. `_AgentSets.heldBy` stays.

### 4. The shadow passes' draw lists from the components

- **S1's maps.** A group's mask has bit k when shadow light k lights it. The masks are made again when a light of the
  list or its groups change. A caster keeps the bits of the lights that it casts into, a set those whose shadows and
  projectors it receives, and an agent's sets those of the view's lights that cast, while the masks hold. A light's
  casters are the casters with its bit and corners from `CasterBox`, in the view's order. These are `castsFor` and
  `receivesFor` of each light as bits, the same answers.
- **S2's faces.** Part 4's `Reach` gives each light its casters. A face keeps its casters' answers of the face test by
  their entities in the build store, where it kept them by their places in the light's list. A light whose list
  changed, as a caster's reach flipped, keeps the answers of the casters that the list still holds.
- **Not built.** An S1 map's fit and caster draws kept while its caster's `CasterBox` row and the light hold, and a
  light's casters list edited by the changed rows in place of listed again.

### 5. The gather and the plan writer from components

A JIT profile of main 525bc3e2e over Beacon Town's alloc window, 443 to 449 s (`alloc_run --plain` under the
profiler's `observe`), gives the build 31.4 % of the samples. Of the build, the gather of the changed agents is 13 %,
of it their visits 11 %, the frame source's walk of the changed agents 7.5 %, the main pass's and the other passes'
rows 9.5 % and 7.8 %, the key light's scene box 5.1 %, the plan writer 4.4 % and the frame's lights 2.8 %.

- **The walks of every agent that remain.** The key light's scene box and the frame's lights still walked every
  agent in every frame. Each keeps its per-agent results by the agent's place in the agent list, the union of its
  meshes' boxes and its light kinds, and makes them again for the agents that the frame source made again since
  (`ChangedAgents`). The scene box is the union of the kept boxes in the agents' order, which keeps its ties. A source
  without changes, another agent list, an agent without a number or a keys' version and an agent that came to be or
  stopped being of a light kind make every agent's again. Built.
- **The gather from components.** The gather visits the changed agents and the passes write their rows from the draws'
  objects. Its next form reads the sim store's `Placement` and `Visibility` by their versions and a `Bounds` of the
  build's store, and a system writes the instance tables' rows of the changed draws, so that a visit makes only the
  draws that a key changed. It would visit the agents that the gather visits now, as the frame source's walk takes its
  changes from the same store. A visit's time goes to posing, placing and the agent's keys. The checks that columns
  would replace are under 2 % of the build, each read in place at about three times a Dart field's cost. Not built
  ("The roles, the gather and draw making's rest" below).
- **The plan writer from changed rows.** The writer sends the roles of the frame's delta (`RoleDelta`), which
  `FrameSlots` finds by a walk of every role and a set of the steady blocks. A role map kept from frame to frame would
  spare the walk and the kept draws' registering of their roles, under 2 % of the build, a change of prismarine's
  `RoleMap` and `FrameSlots`. Not built. S1's kept draws looked each role up by its block in an identity map. They now
  give it by its row. Built.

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
2. Skin once's joint table in place at the held layout and S2's palettes read only when their pose moved. Built.
3. The draw state as components of the build store: `BoxPose`, `CasterBox` and `PoseBounds` with `CasterBoxMath` and
   a unit test of it against vector_math bit for bit; the walk in passes; `SetBounds`, `Lit` and `LitHeld` with
   `PlaceBounds`, `SolveLights` and `WriteParams`. Built. `DrawSet` is not, as it pays at most the draws' checks.
4. The shadow passes' lists: S1's casters and receivers by light bits, S2's faces by caster entity. Built. Maps kept
   by the changed rows are not, as a quarter of the escape's maps hold from frame to frame.
5. Checks once at the end: plans by digest in the escape, the courtyard, the Town Fair, Beacon Town, Fred Town and Sky
   City; captures byte for byte on Vulkan (D1, Beacon Town, the courtyard, the escape and Fred Town); `alloc_check`
   over the gate's data mirror; tests, lints and `flutter analyze`. The coordinator times the build on the RTX.

## Results

### Step 1

Measured on the workstation, the branch at afae3ddd2 (step 1 and the copies), part 3's head 70dd4ed2a, main 58d166da9
(part 4 and part 2) and `fix-ecsc3-alloc` b702093fa (part 3 and its fix alone).

#### Exactness

- Plans by digest over a replica (`route_plan --replica --rows --codec --native --digests`), 30 times in each window,
  are part 3's, which were main's: the courtyard, the Town Fair, the escape, Beacon Town, Fred Town and Sky City.
  `fix-ecsc3-alloc` gives part 3's in Beacon Town and the escape.
- Plans by digest from frame sources over a runtime of their own (`route_plan` without `--replica`), which pose through
  `JointPoser` and read the posed table, are part 3's in the courtyard and the escape, 20 times each.
- Captures of the player on Vulkan are part 3's byte for byte, with the same events and audio: D1 24 frames, Beacon
  Town 8 and the courtyard 4.
- `JointInfoMath` against vector_math's `w · posed · bind`, mirrored, bit for bit in a unit test, with joints by index
  after another agent's run, a joint the skeleton lacks, fewer binds than joints and no table.

#### Allocation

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

#### Checks

The tests of mcsm_runtime, mcsm_game (peak 9,354 MB), mcsm_look and the player's sim tests pass. The lints code_shape,
alloc and game_names pass. `flutter analyze` of the player gives main's 7 infos. `dart analyze` of mcsm_look and
mcsm_game on the Mac gives main's one info each. `privacy_check` needs the private repository, which the workstation
lacks, and the analyze lint's Flutter, clippy and format parts do not run in the container.

#### Timing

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

### Steps 2 and 3

Measured on the workstation, the branch at f1fafde35 against main 0d6e888c7, which has step 1, at loads of 25 to 75
beside a full gate and three other agents. The pass stopped when the coordinator took the full checks into one queue.
The fix of the allocation below, c90fbf773, gives main's plans in the escape and passes mcsm_look's tests and the
lints. The owner then stopped every run on the workstation.

#### Exactness

- Plans by digest over a replica (`route_plan --replica --rows --codec --native --digests`), 30 times in each window,
  are main's: the courtyard, the Town Fair, the escape, Beacon Town, Fred Town and Sky City. During the work, step 2
  alone gave main's in the courtyard, the escape and Beacon Town, and the caster boxes in the courtyard and the escape.
- Captures were not compared. D1's 24 frames of both trees were taken before the pass stopped and deleted with
  them.
- `CasterBoxMath` against vector_math's `paletteBoxInto` over `posed × bind`, `exeCornersInto` and the determinant
  test of the scaled world, bit for bit in a unit test, with spheres of bones out of order, a sphere without a bone, a
  bone that the skeleton lacks and a zero radius. `PoseBounds` over two agents gives `AgentBoxes.boxOf`'s boxes, keeps
  an agent whose pose holds and drops the corners of a world of zeros. A store that is nearly full is made again at
  twice the size.

#### Allocation

`alloc_check` over the gate's data mirror, KB a frame of the sim, the build and the UI:

| Window | Main | f1fafde35 |
|---|---|---|
| The courtyard | 79.4, 241.7, 51.9 | 79.4, 379.8 over 345, 51.9 |
| The escape | 122.9, 590.7, 178.8 | 122.9, 907.9 over 898, 178.8 |
| Beacon Town | 89.8, 106.8, 11.5 | 89.8, 106.9, 11.5 |
| Fred Town | 159.4, 187.7, 25.3 | 159.4, 187.6, 25.3 |

S1's build allocated more. JointInfoMath wrote through views of the joint table's bytes and of the palettes' own
blocks, and the caster box read the agent's world float by float. AOT stores and reads a float of a view, and of a list
that can be of several kinds, through a call that boxes it. c90fbf773 writes JointInfo into lists of floats of their
own at an offset and scales a copy of the world. That fix held for JointInfo, but the gate's `alloc_check` of the
branch up to a0396eb3b still gave S1's build 372.3 KB a frame in the courtyard and 892.3 in the escape.

`alloc_run --parts` of the courtyard put the bytes in the build's plan making, and a bisection of the commits put them
in the caster boxes, 19b0d0641: step 2 alone gives main's 241.9 KB. Variants of the branch's head over the same
window narrowed them down to the posed box's skins. Without the store the build still allocated 371.0 KB, without the
posed box 227.8, with the skins made into a list that no one read 365.5, and with the joint table copied into a list
of the kernel's own 233.4. The joint table reached the kernel from a list of tables by entity beside the store. AOT
knows no kind of a list taken from a list, and it read each of its floats through a call that boxed it, about 15
floats a bone. 8f54961af keeps each entity's caster skin, table and joint indices in an object of one class, whose
fields AOT knows the kinds of.

| Window | Main | 8f54961af |
|---|---|---|
| The courtyard | 79.4, 241.7, 51.9 | 79.4, 233.1, 51.9 |
| The escape | 122.9, 590.7, 178.8 | 123.8, 575.1, 178.8 |
| Beacon Town | 89.8, 106.8, 11.5 | 89.8, 106.8, 11.5 |
| Fred Town | 159.4, 187.7, 25.3 | 119.9, 188.0, 25.2 |

`alloc_check` passes in every window. The sim's numbers of Fred Town are not this part's code. The alloc lint passes,
and its baseline is lowered.

#### Checks

The lints alloc, code_shape and game_names pass on c90fbf773. The tests of mcsm_look pass on c90fbf773, 296 of them
and 14 skipped. `dart analyze` of mcsm_look gives main's one info. `same_code` proves the comment commit except
build.yaml, whose generated tables are the same. The tests of mcsm_runtime, mcsm_game and the player's sim, the analyze
lint and `flutter analyze` did not run.

#### Build CPU, headless

`route_plan --replica --rows --codec --native` without digests, every frame built after 3 s untimed, JIT, main and the
branch side by side in two containers, in ms a frame:

| Window | Main | f1fafde35 | Load at the start and end |
|---|---|---|---|
| The escape, 757 to 787 s, 840 frames | 13.84, p50 12.33, p90 18.59 | 13.53, p50 12.04, p90 17.29 | 31.9, 29.2 |
| Beacon Town, 441 to 471 s, 2,176 frames | 7.16 | 7.22 | 26.6, 38.0 |

These are rough. The escape's build falls by about 2 % and Beacon Town's is the same within the spread.

### The rest of steps 3 and 4

The walk in passes, `SetBounds`, `Lit` and `LitHeld`, S1's light bits and S2's faces by entity, 0b4a17627 to
e167b6165, were checked with `dart analyze` of mcsm_look, which gives main's one info, and mcsm_look's tests on the
Mac, 298 of them and 14 skipped. The store's test covers the lit objects' rows from frame to frame and a frame that
asks for more room than the store has. Nothing ran on the workstation, by the owner's order: the plans by digest, the
captures, `alloc_check`, the other packages' tests and the lints run in the coordinator's queue.

### The walks of every agent of S2's build

Measured in an agent slot of 4 cores on the workstation against main 525bc3e2e: the first form at cafe05912 in
every check, the head at a93b8ecf4 in the digests of Beacon Town and Fred Town, `alloc_check`, the lints alloc and
code_shape and the build's CPU.

- Plans by digest over a replica, 30 times in each window, are main's: Beacon Town and Fred Town, and on cafe05912 the courtyard, the Town Fair, the escape and Sky City too.
- `alloc_check` over the gate's data mirror passes, KB a frame of the sim, the build and the UI: the courtyard 73.7,
  236.5, 50.9; the escape 117.5, 578.4, 177.9; Beacon Town 82.7, 107.5, 11.0; Fred Town 153.6, 185.1, 25.2.
- The tests of mcsm_look, 312, and of mcsm_game, 650 with 12 skipped, pass, and so do the player's test/sim. The
  saved-state mirror (`x2-snapmirror.sh`) finds no difference in 1,489 checks of Beacon Town and 1,058 of Fred Town.
- The lints code_shape, alloc and game_names pass. `analyze --only=dart,format` fails on main and on the branch alike,
  with one skip, the format of mcsm_enlighten's native crate in the container.
- The headless build over a replica (`route_plan --replica --rows --codec --native`, JIT, without digests), main and
  the branch side by side in one slot, in ms a frame, Beacon Town from 441 to 471 s (2,176 frames) and Fred Town from
  1,603 to 1,623 s (1,070 frames), with the loads at the start of each pair:

| Branch | Beacon Town, main and branch | Fred Town, main and branch | Loads |
|---|---|---|---|
| cafe05912 | 3.90, 3.70; 3.72, 2.49 | 4.10, 4.24 | 2 to 5 |
| abac1ccb5 | 3.37, 3.59; 3.26, 3.54 | 4.05, 4.20; 3.78, 4.19 | 1 to 5 |
| a93b8ecf4 | 4.75, 4.74 | 5.19, 5.07 | 5 to 11 |

  The pairs spread by more than the change, and the build in the slot shares 4 cores with the sim's isolate of each
  run and with the other slot. abac1ccb5 was slower in every pair. Its fallback walked every agent in Beacon Town,
  where more changes came than agents, and in Fred Town it kept the rows in every frame. Fred Town's source walks
  about 100 times a frame for 43 agents each, past the 4 walks that it keeps, so the changes are not known there.
  a93b8ecf4 takes the changes in Beacon Town and walks as main does in Fred Town for 16 frames after each miss. Its
  one pair is level with main. The real-time build on the RTX decides.

### The roles, the gather and draw making's rest

Measured in an agent slot of 4 cores on the workstation on a46a1775a and the branch's commits. The profiles are JIT
CPU profiles of `alloc_run --plain` under the profiler's `observe`, Beacon Town from 443 to 449 s and the escape from
760 to 766 s, in % of the build (`FrameBuilder.build`). Those that split a function by its callees came from a copy of
the profiler's tool that keeps 6,000 edges in place of 400.

- **The roles.** In Beacon Town the plan writer is 4.4 % of the build: the changed roles' bytes 1.6 % and the passes'
  kept rows 1.0 %. The walk of every role for the delta (`FrameSlots.publish`) is 1.4 % and the registering of the
  roles 0.6 %. The kept draws' `again` is 9.4 %. Most of it makes the blocks of the roles, which change in the frame:
  the agent's BufferObject 2.6 %, the light roles 1.5 %, the cinematic lights 1.3 %, the animated materials 1.3 % and
  the scene 1.2 %. A role map kept from frame to frame spares the walk and the registering, under 2 % of the build, so
  the prismarine branch `rolemap-keep` was not made. In the escape, S1's kept draws gave their roles through the role
  map's `[]=`, which looks the role up by its block in an identity map, 4.0 % of the build. They give them by the
  role's row since b1711f64a (`giveRole`, S2's `FrameContext.role` too). The lookup's share fell from 4.2 to 1.2 % and
  the kept draws' from 18.8 to 14.9 %.
- **The gather.** In Beacon Town the visits of the changed agents are 11.3 % of the build: posing 2.1 %, placing the
  draws' spheres again 1.8 %, the agent's keys 1.8 %, its place version 1.1 %, the mesh list's check 0.8 %, the
  world's bits 0.5 % and the view world 0.5 %. The held check is 0.2 %. The frame source's walk of the changed agents
  is 7.9 %, of it the deep versions of the agents' property sets 3.8 %. A gather from `Placement` and `Visibility`
  visits the same agents, as the walk takes its changes from the same store. It replaces only the checks, under 2 % of
  the build, by reads that cost about three times a Dart field's. It was not built: no pair could show a gain of that
  size.
- **`DrawSet` and the held draws of S2.** `meshDrawPlan` is 18.5 % of Beacon Town's build: `again` 5.1 %, the agent's
  frame 4.5 % (3.2 % of it the frame's lights, made at their first use), the kept list 2.0 %, the skinning's place
  1.9 %, the pass's inputs 1.3 % and the material's textures 1.3 %. A `DrawSet` held by the agent's versions spares
  the per-draw checks of an agent whose versions held, at most 5 % of the build. It waits for integer versions of the
  key set, the mesh list and the texture swaps. Not built.
- **S1's maps kept by the changed rows.** The shadow passes are 13.4 % of the escape's build: the caster draws 2.7 %,
  the pass 2.4 % (its skinned-once forms 2.1 %), the occlusion draws 1.5 % and the fits 1.1 %. Over 360 frames, 3,753
  of 14,424 maps (26 %) had their slot's light matrix and caster corners of the frame before, with 18 % of the caster
  draws. That bounds what keeping the held maps spares at about 1 % of the build. Not built.
- **S1's looks whose texture keys moved.** The escape read the whole looks of its fading clouds (`tile_cloudsA07 -
  Alpha`) and the redstone lamps (`- Light Intensity`) in every frame and made their sets again: `_makeSets` 2.9 % of
  the build and the constants of the draws made again (`ttDrawConstants`) 3.8 %. The player's look reads kept such a
  look before the renderer merge. The merge's `LookKeyReads` read all of it again. Since 50f4b1c00 a look whose
  texture keys alone moved stays and reads those keys again. Its sets stay while their draw modes hold. Its draws are
  made again while its texture epoch moves. `_makeSets` fell to 1.1 % and the constants to 2.3 %. The water's
  `fx_waterStill01 - Texture` still reads its look again.

Plans by digest over a replica, 30 times in each window, are main's. They were taken in Beacon Town and the escape on
b1711f64a, in the escape, the courtyard, the Town Fair and Sky City on 50f4b1c00 and in Beacon Town and Fred Town on
3e44466e2. `alloc_check` over the gate's data mirror passes on 3e44466e2, KB a frame of the sim, the build and the UI:
the courtyard 73.7, 236.3, 50.9; the escape 116.6, 491.8, 177.9; Beacon Town 82.7, 107.5, 11.0; Fred Town 153.6,
185.1, 25.2. The escape's build allocated 578.4 KB a frame before. The 313 tests of mcsm_look and the player's
test/sim pass, as do the lints code_shape and game_names. 27b86134c finds a texture key's stem without a closure,
after which the lint alloc passes. `analyze --only=dart,format` fails on main and on the branch alike, with one skip,
the format of mcsm_enlighten's native crate in the container. The tests of mcsm_game, 650 with 12 skipped, pass on
27b86134c two files at a time. Three at a time, a run was killed (exit 137) in the snapshot tests in the container of
12 GB.

The headless build over a replica (`route_plan --replica --rows --codec --native`, JIT, without digests), the commit
before and the commit side by side in one slot, in ms a frame, the escape from 757 to 787 s (840 frames) and Beacon
Town from 441 to 471 s (2,176 frames), with the loads at the start of each pair:

| Commit | Before | Escape, before and after | Beacon Town, before and after | Loads |
|---|---|---|---|---|
| b1711f64a | a46a1775a | 6.47, 6.22; 6.74, 5.96 | 4.37, 5.97; 5.37, 5.41 | 7 to 16 |
| 50f4b1c00 | b1711f64a | 6.42, 5.71; 5.97, 5.72; 5.81, 5.76 | | 3 to 5 |
| 50f4b1c00 | a46a1775a | | 4.28, 4.08; 3.19, 3.52; 3.63, 3.26 | 2 to 4 |

The first Beacon Town pair of b1711f64a started at a load of 12, which fell to 5 by the end of the commit before's run
and to 9 by the end of the commit's. Beacon Town's pairs spread both ways by more than the change, which in S2 touches
only the registering of the roles (0.6 % of the build). The escape's five pairs are all faster.

### Open items

- `DrawSet` and the held check of an agent's sets wait for integer versions of the frame source's key set, mesh list
  and texture swaps. They spare at most the draws' checks. `WriteParams` into the plan's native blocks waits for the
  plan writer. An S1 map's fit and caster draws kept by the changed rows, and a light's casters list edited by the
  changed rows, are not built: a quarter of the escape's maps hold.
- The frame source's walk of the changed agents spends 3.8 % of Beacon Town's build in the deep versions of their
  property sets (`PropSet.deepVersion`).
- An S1 look whose `<stem> - Texture` key moves is read again whole, as the escape's water is in every frame.
- S1's kept draws whose look's texture keys moved are made again whole. Putting only their constants again would keep
  them.
- `PlaceBounds` and `SolveLights` run on the build isolate over Dart objects of the frame: the solve's lights, probes
  and objects.
- The look store gives entities per view and does not let them go. It is made again at twice its size when it is
  three quarters full or when a view's room for 8 entities a drawn agent is short, and every row is written again.
- `PoseBounds` runs on the build isolate. Its joint tables and caster skins are Dart lists beside the store, and on
  workers it needs the build's joint rows and the skins as native tables. A caster skin keeps the posed box of the
  last joints for the view test, a cache by the joint table's version.
- A frame whose skin once places changed lays out the joint table again and copies every range, as before.
- The frame source copies each changed entity's joints and skin rows once per pose into lists of the agent's own.
  Native lists in every reader, `_identityRows` and the posed tables included, would let the readers read the rows in
  place.
- 8f54961af needs the plans by digest in the six windows, the captures, the tests and the gate, which the
  coordinator's queue runs. Its `alloc_check` and the lints alloc, code_shape and game_names passed in an agent slot. No capture of this part was compared. The player with `MCSM_ECS=off` was not
  run.
- The build's time on the RTX: the coordinator times merged parts. Beacon Town's pair at a steady load of step 1 is
  still open.

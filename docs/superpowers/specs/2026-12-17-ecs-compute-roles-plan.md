# Computation on the ECS store: the frame roles plan

A step of part 5 of the [design](2026-12-16-ecs-compute-design.md): the plan writer works from rows of the build's
frame roles with a version per role. Only the roles that changed cross to the reader. Quick unit tests and
`dart analyze` run on the Mac. Builds, digests, captures, `alloc_check` and timings run on the workstation.

## The frame roles before this step

A draw binds a frame role (`FrameRole`) in place of its bytes, such as the camera, an agent's object block or a set's
MaterialParams. The plan gives each role's bytes for the frame (`FramePlan.frameBlocks`). S1's escape has about 1,100
roles a frame.

- **The builder.** `FrameSlots.begin` gives a map from role to bytes, one of three in turn, cleared each frame. The
  builder puts every role of the frame into it. A role's bytes that hold last frame's are marked steady
  (`markSteady`). Bytes written since the last frame are marked rewritten.
- **The writer.** `PlanWriter` walks every entry of the map: the role's slot by a hash lookup, the role's id, the id of
  its bytes and the steady check by a set lookup and four integers on the tape. Bytes that changed are copied into the
  plan's native blocks (`NativePlanBlocks`).
- **The reader.** `PlanReader` reads every entry back into one of three maps in turn, cleared each plan.

## The design

- **Role rows.** Each `FrameRole` has a dense id on its isolate. `FrameSlots` keeps the roles as rows by id: the bytes
  that each frame gives, the frame that gave them and the role's version, the frame of its last change. The frame's
  map (`RoleMap`) reads and writes the rows. It is not cleared. A row belongs to the frame that last gave it.
- **Versions.** A role's version moves in a frame when the role is new or came back, its bytes are another object than
  last frame's, or its bytes are not marked steady. These are the cases in which the writer read the bytes before. A
  role that the last frame gave and this frame does not has left. `FrameSlots.publish` lists the moved roles and the
  roles that left as the frame's change log (`RoleDelta`). The steady roles are not on the list.
- **The writer** visits the change log only. It sends the roles as a delta when the plan is the frame after the last
  plan that it wrote and the roles' bytes go through the native blocks. Otherwise it sends every role, as before, as a
  whole list. A role that left goes with no bytes. The ids of the roles and of the bytes that the reader holds are kept
  from the writer's sweeps while the reader holds them.
- **The reader** keeps the roles of the last message as rows by role id and applies the delta to them. Each of its
  three maps in turn is a `RoleMap` that it keeps from plan to plan. A map takes the roles of the deltas of the three
  plans since it was last filled, by role id. A whole list fills the maps again.
- **The store.** The rows are typed columns by role id with a version per row and a change log per frame, the model of
  the ECS store. They are not a `FrameWriter` of prismarine_ecs. A role's bytes are Dart blocks and blocks of the plan's
  native block store, which the codec frees by message. A `FrameWriter` column holds numbers. Part 4's build store
  is not on this step's base.
- **Exactness.** The reader's map of a plan holds the same roles and bytes as the builder's map of that frame. Plans by
  digest through the codec stay main's.

## What goes

- The writer's walk over every role of the frame, its slot lookup by role and its steady check per role.
- The reader's read of every role and its refill of the role map in each plan.
- The builder's clear of the role map in each frame.

## Not in this step

- The builder still gives each role of the frame through the map. The steady marks are made where they are made now.
  Systems over the build store that write the roles' bytes and versions set by those systems in place of the steady
  marks follow once the draw state is in the build store (part 5's step 3).
- `FrameSlots.publish` walks the roles of the frame once to list the changes, with a lookup in the steady set for each
  role whose bytes are last frame's object. Steady marks by role id would remove the lookup.

## Steps

1. prismarine: role ids, the rows and the change log in `FrameSlots`, the delta on both sides of the codec, tests of
   the codec over frames with steady, changed, new and leaving roles.
2. mcsm: the builder against the rows, with the pin linked.
3. Checks once at the end: plans by digest through the codec in the escape, the courtyard, the Town Fair, Beacon Town,
   Fred Town and Sky City; captures byte for byte on Vulkan (D1, Beacon Town, the courtyard, the escape);
   `alloc_check` over the gate's data mirror; prismarine's tests and lints; mcsm's tests, lints and
   `flutter analyze`. The build's one-plan CPU, `render.encode` and `render.decode` in the escape, Beacon Town and
   Sky City against the base and main on the RTX.

## Results

Measured on the workstation, the branch at fda114a54 with prismarine a6b122e against its base `fix-ecsc3-alloc`
b702093fa (part 3 and its allocation fix, prismarine b38d792) and main 50ea5ac9b.

### The roles that cross

Counted over a replica through the codec with native blocks (`route_plan`), on the frames of the timed stretch:

| Window | Roles a plan | Roles that cross | Roles that leave | Whole plans |
|---|---|---|---|---|
| The escape, 756 s on | 943 | 254 | 2.1 | 1 |
| Beacon Town, 440 s on | 341 | 178 | 0.15 | 1 |

A role crosses when it is new or came back, its bytes are another object or its bytes are not marked steady. A role
that crosses is written as before, its bytes hashed and sent by id when they hold. The roles that cross were not
listed by kind.

### Exactness

- Plans by digest over a replica (`route_plan --replica --rows --codec --native --digests`), 30 times in each window,
  are the base's: the courtyard, the Town Fair, the escape, Beacon Town, Sky City and Fred Town.
- Captures of the player on Vulkan are the base's byte for byte, with the same events and audio: D1 24 frames, Beacon
  Town 8, the courtyard 4 and the escape 5. The escape's sim poses on the sim isolate, as part 2's pose workers fail
  there on this base.
- Unit tests of the codec over `FrameSlots`: steady, rewritten, unmarked, new, leaving and returning roles, two roles
  with one bytes object, a frame that the writer does not get, the sweeps of many messages and the reader's maps of
  the last three plans checked against the builder's bytes, over a store that poisons released blocks.

### The codec headless

`route_plan` over a replica through the codec with native blocks, the mean and the median in ms of the timed stretch.
The pair ran side by side at a load of about 15 to 20.

| The escape, 756 to 777 s | Build, median | Encode, mean and median | Decode, mean |
|---|---|---|---|
| Base | 6.77 | 0.93, 0.71 | 0.36 |
| Branch | 7.05 | 0.72, 0.48 | 0.41 |

The digests' runs of all six windows side by side, at a load of about 40, gave the branch a lower encode in every
window: the median of the escape 1.35 to 0.93 ms, of Beacon Town 0.62 to 0.53 ms as a mean and of Sky City 0.76 to
0.58 ms. The decode is higher in the escape (0.94 to 1.20 ms), Beacon Town (0.13 to 0.15) and Sky City (0.41 to 0.43)
and lower in the courtyard and the Town Fair. A role that crosses goes into each of the reader's three maps in turn,
three writes where the map of one plan took one insert.

### Allocation

`alloc_check` over the gate's data mirror, KB a frame of the sim, the build and the UI. Every window is within its
budget on both trees.

| Window | Base | Branch |
|---|---|---|
| The courtyard | 79.4, 243.2, 51.7 | 79.4, 243.3, 51.9 |
| The escape | 123.8, 592.7, 179.1 | 123.8, 592.4, 178.8 |
| Beacon Town | 89.8, 106.8, 11.5 | 89.8, 107.0, 11.5 |
| Fred Town | 156.0, 187.2, 25.3 | 159.2, 187.2, 25.3 |

The base's Fred Town sim left out one burst frame over the new space from its mean. The alloc lints of mcsm and
prismarine count no new places.

### Checks

The tests of prismarine_frame (76) and prismarine_ecs (53) pass. prismarine's code_shape, alloc, check_links and the
Dart part of analyze pass against their baselines. The tests of mcsm_runtime (104), mcsm_game (646, peak 9,295 MB),
mcsm_look (302) and the player's sim tests (20) pass. The lints code_shape, alloc and game_names pass, and
`privacy_check` of both repositories on the Mac. `flutter analyze` of the player gives main's 7 infos. The analyze
lints' Flutter, clippy, format and `cargo fmt` parts do not run in the container.

### Timing

The player on the RTX under the timing lock, release builds, each route from its start without snapshots, in ms at
p50, p90 and p99 on the frames of one plan: the build's CPU, `render.encode` on the build isolate and `render.decode`
on the UI isolate. Load is the machine's load average at the run's start and end. The escape poses the sim on its
isolate, Beacon Town on 4 workers. Main has part 4 and the control plan and lacks part 3.

| Window | Run | Load | One-plan build | Encode | Decode |
|---|---|---|---|---|---|
| The escape, 752 to 800 s | base r1 | 4.9, 5.3 | 6.22 / 8.30 / 13.36 | 1.03 / 1.52 / 3.56 | 0.39 / 0.72 / 1.85 |
| | branch r1 | 5.5, 4.5 | 5.89 / 8.02 / 11.56 | 0.69 / 1.19 / 4.35 | 0.32 / 0.69 / 1.58 |
| | main r1 | 4.2, 4.2 | 5.69 / 7.88 / 10.34 | 0.86 / 1.43 / 3.43 | 0.35 / 0.70 / 1.92 |
| | branch r2 | 1.5, 1.8 | 4.13 / 5.94 / 8.33 | 0.40 / 0.82 / 1.29 | 0.22 / 0.45 / 0.77 |
| | base r2 | 5.4, 3.6 | 4.80 / 6.92 / 9.56 | 0.63 / 1.18 / 2.79 | 0.25 / 0.55 / 1.00 |
| Beacon Town, 435 to 490 s | base r1 | 3.8, 2.3 | 2.79 / 3.88 / 4.75 | 0.18 / 0.25 / 0.42 | 0.06 / 0.08 / 0.11 |
| | branch r1 | 2.0, 2.0 | 2.89 / 3.98 / 4.73 | 0.16 / 0.24 / 0.41 | 0.07 / 0.10 / 0.14 |
| | branch r2 | 3.5, 4.0 | 3.81 / 6.33 / 8.55 | 0.20 / 0.37 / 0.71 | 0.09 / 0.14 / 0.24 |
| | base r2 | 4.4, 2.8 | 2.80 / 3.88 / 4.64 | 0.19 / 0.26 / 0.42 | 0.06 / 0.08 / 0.12 |
| | base r3 | 1.6, 1.5 | 2.80 / 3.90 / 4.78 | 0.19 / 0.27 / 0.44 | 0.07 / 0.08 / 0.12 |
| | branch r3 | 1.2, 5.8 | 3.77 / 4.68 / 5.78 | 0.19 / 0.28 / 0.55 | 0.08 / 0.12 / 0.19 |
| Sky City, 2375 to 2416 s | branch r1 | 1.6, 1.7 | 3.33 / 4.60 / 7.58 | 0.16 / 0.36 / 0.55 | 0.10 / 0.29 / 0.40 |
| | base r1 | 1.4, 1.3 | 3.24 / 4.52 / 7.16 | 0.22 / 0.44 / 0.60 | 0.12 / 0.32 / 0.42 |

In the escape the encode's median falls from 1.03 to 0.69 ms and from 0.63 to 0.40 ms against the base. Main's is
0.86. The decode's median falls by 0.03 and 0.07 ms. In Sky City the encode's median falls from 0.22 to
0.16 ms and the decode's from 0.12 to 0.10. In Beacon Town about half of the roles cross. Its encode and decode hold
within 0.03 ms. The build's CPU, which leaves out the encode, is within the spread of one tree's runs in the escape and
Sky City. In Beacon Town the first pair differs by 0.10 ms at the median and by 0.06 to 0.19 ms over each 15 s of the
window. The branch's second and third runs there ran while the load rose, with the sim's tick, which this step does
not touch, up by 0.9 to 1.2 ms at the median. Their build is not a measure of the step.

### The sim isolate's crash in the gate's integration test

The gate's `realtime_isolate_test.dart` of part 3 on main (9d0a82606) ended with a segmentation fault about a second
after the debug save, at the test's debug crash of the sim. The same tree failed so on the workstation. Part 3 on its
own base passes. A FrameWriter's memory is freed when its isolate dies: on Linux a reader on another isolate faults
at its first read after the writer's isolate ended with an uncaught error. The build and UI isolates read the sim
store's slots in place. Commit fda114a54 spawns the sim isolate with `errorsAreFatal: false` and keeps it alive with a
port after a crash until the session kills it, after the renderer and the view's store reader have closed. The
crash still reaches the player through the error port. Part 3 on main with the fix passes the test, both tests of the
file. The read of the store after the crash that part 3 on main makes and main alone does not make was not found.

### Open items

- About half of Beacon Town's roles and a quarter of the escape's cross each frame. A role whose bytes the builder
  writes each frame without a steady or rewritten mark, such as S1's object block of a moving agent, crosses in every
  frame. Marks on such roles, or versions set where their bytes are written, would keep more roles off the message.
- The reader puts a role that crosses into each of its three maps in turn. A role that crosses in each of three
  plans in a row could go into a map once.
- `FrameSlots.publish` walks the roles of the frame with a lookup of the steady set per role.
- Systems over the build store that write the roles' bytes need the draw state in the build store (part 5).
- Beacon Town's build needs a pair at a steady load. Sky City has one pair.

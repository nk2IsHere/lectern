# Computation on the ECS store: the frame roles plan

A step of part 5 of the [design](2026-12-16-ecs-compute-design.md): the plan writer works from rows of the build's
frame roles with a version per role, and only the roles that changed cross to the reader. Quick unit tests and
`dart analyze` run on the Mac. Builds, digests, captures, `alloc_check` and timings run on the workstation.

## The frame roles before this step

A draw binds a frame role (`FrameRole`) in place of its bytes, such as the camera, an agent's object block or a set's
MaterialParams. The plan gives each role's bytes for the frame (`FramePlan.frameBlocks`). S1's escape has about 1,100
roles a frame.

- **The builder.** `FrameSlots.begin` gives a map from role to bytes, one of three in turn, cleared each frame. The
  builder puts every role of the frame into it. A role's bytes that hold last frame's are marked steady
  (`markSteady`), and bytes written since the last frame are marked rewritten.
- **The writer.** `PlanWriter` walks every entry of the map: the role's slot by a hash lookup, the role's id, the id of
  its bytes and the steady check by a set lookup, and four integers on the tape. Bytes that changed are copied into the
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
- **The reader** keeps the roles of the last message and applies the delta to them. Each of its three maps in turn
  takes the deltas of the three plans since it was last filled. A whole list fills the maps again.
- **The store.** The rows are typed columns by role id with a version per row and a change log per frame, the model of
  the ECS store. They are not a `FrameWriter` of prismarine_ecs. A role's bytes are Dart blocks and blocks of the plan's
  native block store, which the codec frees by message, and a `FrameWriter` column holds numbers. Part 4's build store
  is not on this step's base.
- **Exactness.** The reader's map of a plan holds the same roles and bytes as the builder's map of that frame. Plans by
  digest through the codec stay main's.

## What goes

- The writer's walk over every role of the frame, its slot lookup by role and its steady check per role.
- The reader's read of every role and its refill of the role map in each plan.
- The builder's clear of the role map in each frame.

## Not in this step

- The builder still gives each role of the frame through the map, and the steady marks are made where they are made
  now. Systems over the build store that write the roles' bytes, and versions set by those systems in place of the
  steady marks, follow once the draw state is in the build store (part 5's step 3).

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

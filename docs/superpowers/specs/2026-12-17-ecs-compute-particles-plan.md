# Computation on the ECS store: particles plan

Part 5 of the [design](2026-12-16-ecs-compute-design.md) for the particles of both seasons. The owner on 2026-12-17: no
game data is changed outside the ECS store. The particles' data of record moves into a store of their own, their steps
run as systems over it and the object paths go. Quick unit tests and `dart analyze` run on the Mac. Builds, digests,
captures, `alloc_check` and timings run on the workstation.

## The cost

| Window | Particles in the build |
|---|---|
| Fred Town, S2 | the vertex fill about 0.9 ms, particles 12 to 14 % of the build |
| The escape, S1 | 8.7 % of the build |
| The courtyard, S1 | 12 to 14 % of the build |

S2's buckets hold one `Particle` object per live particle, with three vectors and a quaternion each, in a Dart list.
The simulation, the box, the fill and the Particle spawn shapes walk that list and the emitter's keys behind each
particle. S1's emitters keep their particles in typed lists of their own (`_ParticleStore`).

## The particle store

Each season has a store of its own in `mcsm_particles`, a `FrameWriter` that only its isolate writes and that no reader
attaches to. It begins one frame when it is made and keeps that slot bound for its life, so a frame copies nothing
forward. A store whose entities or pools are full is made again at twice the size with the same ids.

S2's `ParticleStore` (`minecraft2/particles.yaml`) has one entity for each bucket and each emitter.

| Component | Fields | Written by |
|---|---|---|
| `Particles` | `count`, `f: pool f32[10]`, `d: pool f64[18]` | the spawn, AddParticles, the simulation and the fill |
| `Bucket` | `local`, `dt`, `deaths`, `dead: pool u32` | the bucket's owner, the store before a step and the step |
| `Bucket` | `want`, `form`, `sprite`, `fill: f64[8]`, `drawn` | the frame's draws before the fill stage and the fill |
| `Emitter` | `kill`, `step: f64[12]`, `planes: pool f64[6]` | the store before each step |
| `Emitter` | `look: f64[20]` | the store before the frame's boxes and fills |

`step` holds the time scale, Global Life Update, Speed Weight, Drag, Drag by Speed and Bounce, the acceleration and the
frame's teleport. `planes` holds the Particle Group's collision planes. `look` holds the values that the box and the
fill read: the visibility, Sort Mode, the four fade ends, Global Alpha and Intensity, Geometry Camera Bias, Scale and
Rotation, Geometry Rotation PP, Color Correction, Lighting Contribution, the tint, Render Radius Bias and the reach of
the emitter's curves. A step lists the emitter of each particle that died in its bucket's `dead`. The store takes the
deaths from the emitters' live counts after the step. The fill's request in `fill` holds the view's place and
forward axis in the bucket's space, the gain and the address of the native block that takes the vertices.

The frame runs of the sprites are an asset table of the store (`SpriteRuns`), one row per sprite with a pool of runs.
A sprite takes a row on its first use. A table that is full is made again at twice the size. The store's pool then
starts again over it. The curves of an emitter reach the CPU as one value, the farthest that they move a vertex, which
is in `look`. Their rows go to the GPU as textures and the spawn reads only their count on the store's isolate.

A record of `f` holds the place and the velocity, as the vectors' float32 storage held them, then the 3D rotation's
quaternion. A record of `d` holds the sizes, life, age, rotation, rotation speed, colour, animation row, bounce, frame
rate, the fill's last rotation with its cosine and sine, the sprite frame index and the emitter's entity. Integers are
exact in a float64. A pool's range has room for twice the records it held when it last grew, and `count` gives the
live ones.

A bucket's records are its particles in the order of the exe's bucket: AddParticles appends, the simulation's deaths
swap the last record in and an emitter that leaves the frame takes its records out in order. An emitter's records are
the particles that its update spawned in this frame. AddParticles copies them to its bucket's end in the slots' order.
The Particle spawn shapes read their source bucket's records, which hold none of this frame's spawns yet.

S1's `EmitterStore` (`gameapp/particles.yaml`) has one entity for each emitter, as GameApp.exe's port gives each
emitter its own bucket. Its `Particles` component has `count`, `stepped` and one pool per field: place, velocity,
colour and size as float32, the largest size, life, age, rotation, rotation speed and frame rate as float64, the
animation row, the sprite run, the hold and the fresh mark as integers. Every pool of an entity is resized together and
has the same range. Before a step the store writes into `step` the seconds, Time Scale, Global Life Update, Speed
Weight, Drag, the acceleration and the frame's teleport. It writes the emitter's Local Space and its kill into `local`
and `kill`. Before a fill it writes into `look` the fade ends, Global Alpha, the tint, Geometry Rotation, the pivots,
Scale By Speed, Sort Mode, the geometry's bits, the sprite's grid, the emitter's rows of the curve table and its world.
It writes the camera and the address of the block that takes the quads into `fill`. The fill writes the quads drawn
into `drawn`. A session's `RuntimeParticles` has one store.

S1's curves are an asset table of the store (`CurveTable`), one row per curve animation with its 1,024 samples of 12
floats in a pool. The animations of a `.particle` take rows in a run on the first use of its curves. A table that is
full is made again at twice the size. The store's pool then starts again over it. The fill samples them on the CPU
as `CurveAnimation.sample` does.

Both stores start a `WorkerPool` of `ParticleWorkers.workers` isolates, `MCSM_BUILD_WORKERS` and none by default. A
stage runs on the pool from `ParticleWorkers.parallelParticles` particles on, 2,048 or `MCSM_PARTICLES_PARALLEL`. A
smaller stage and every stage before the pool has started run on the store's isolate with the same bytes.

## Systems

- S2's `BucketStep`, a `ChunkSystem` over the buckets, runs the simulation of each bucket's records. It reads the
  emitters' `step` and `planes` and lists the deaths in the bucket.
- S2's `FillStep`, a `ChunkSystem` over the buckets that want a fill, fills each into its native block for one view.
  It reads the records, the emitters' `look` and the sprite runs, writes the records' `fillRotation`, cosine and sine
  back and writes the particles drawn into `drawn`.
- S1's bucket step is a `ChunkSystem` over the emitters whose update ran in the frame (`stepped`). It reads the
  emitter's `step`, `local` and `kill`. The emitters' updates of a frame all run before it.
- S1's fill stage is a `ChunkSystem` over the emitters that want a fill. It reads the emitter's records, `look`, `fill`
  and the curve table and writes its quads into the block at the address in `fill`.
- S2's bucket box reads the bucket's records and the emitters' `look`.
- S1's emitter world is the `Placement` world of its agent's entity in the sim's store, and for an agent that hangs
  from a bone also its parent's, as the sim made them with `AgentWorld.worldInto`. The entity is found by the agent's
  key once per serial of the store. A replica without a store walks its world by name as before.

The emitters' keys and spawn state stay Dart objects. The spawn draws its randoms in the emitter's order on the store's
isolate. The store copies the values that its systems read into the columns before each stage.

The frame's draws ask each S2 bucket in view for a fill into a block that they reserve from the plan writer's store
(`NativePlanBlocks.reserve`), with room for all of the bucket's particles. After the stage each block is trimmed to the
particles drawn and given to the bucket's frame role. The store's `put` takes a reserved block in place, without a
copy. The frame's particles let go of the blocks of the last frame that no plan took. A replica whose plans carry
their bytes, without a native store, fills each bucket on the isolate into its own buffers.

S1's buckets of a view fill the same way (`RuntimeParticles.buckets`), each emitter that shows into a block with room
for all its particles, in one stage of the emitter store. The look's particle draws give each block to its role without
a copy. Each build begins with `RuntimeParticles.beginBuild`, which lets go of the blocks that the last plan did not
take. A build without it, or without a native store, fills each emitter on the isolate into its own quads through the
same columns.

## Exactness

The systems do the float32 and float64 steps of the code that they replace in the same order per particle. A value
that a `Vector3` held is stored in an `f32` element and each step on it rounds there, as the vector's storage rounded
it. The spawn keeps its random draws in their order. Plans by digest and captures stay byte for byte.

A column holds the bits that the object's field held. A double and a vector's float32 element are exact in an `f64`
element. The S2 box adds its terms in their order before. S1's step rounds the acceleration's and each velocity's
step through a float32 scratch, as the vectors did. The fills of a stage write the same bytes on any isolate.

## Steps

1. S2's schema, `ParticleStore`, the bucket and emitter handles over it and `BucketStep`. The spawn writes its
   particle into the emitter's records. The fill and the box read the bucket's records. The `Particle` objects and the
   buckets' lists go. The tests of `mcsm_particles` read and write records. Done.
2. S1's emitters over a store of their own: each emitter's typed lists (`_ParticleStore`) go. Done.
3. S1's emitter worlds from the sim store's entities in place of the walk by name. Done.
4. Checks: digests and captures of the brief, `alloc_check`, tests and lints. The build's timing against main on the
   RTX. Done.
5. S2's bucket step over the emitters' `step` and `planes` columns, then on a `WorkerPool`. Done.
6. S2's fill and box over the emitters' `look` column and the sprite runs table. Done.
7. S2's fills into native blocks that the plan writer's store takes in place, then as a stage on the pool. Done.
8. S1's bucket step over its `step`, `local` and `kill` columns, on a pool. Done.
9. S1's fill over its emitter's columns and the curve table, as a stage on the pool into reserved native blocks. The
   fill over the emitter's objects goes. Done.

## Results of step 9

The branch fix-particles3 against main 525bc3e2e, in the agent boxes of the workstation (2026-12-19,
`worst/dig/pt-p3*`, `worst/pt3-check-*.log`). The boxes run no player.

**Plans.** The plans by digest at 30 times of the courtyard (3 s on), the escape (757 s on) and Sky City (2,381 s on),
over a replica through the codec and the native blocks, are main's. The S1 fills then run in the stage into reserved
blocks. With `MCSM_BUILD_WORKERS=2` and `MCSM_PARTICLES_PARALLEL=0` every particle stage ran on two workers: 3,750
stages in the courtyard, 26,869 in the escape and 76,693 in Sky City. Their plans are main's too.

**Allocation.** `alloc_check` over the gate's data mirror passes. KB a frame of the build on main and on the branch:
the courtyard 236.6 and 213.0, the escape 578.5 and 554.5, Beacon Town 107.5 and 107.5, Fred Town 185.1 and 185.1.
The look's copy of each S1 bucket's quads goes. The sims and the UIs are main's.

**Tests and lints.** The tests of `mcsm_particles` (41) pass, among them a store of S1 stepped and filled with and
without workers, the staged fills equal to the fills on the isolate. The alloc, code_shape and analyze lints pass on the
head, with the analyze lint's format check of `packages/mcsm_enlighten/native` skipped in the box as on main.

**Not checked.** Captures, the player and its real-time build, which the agent boxes do not run.

## Results of steps 5 to 8

The branch fix-particles2 against main a69ee8b7a, in the agent boxes of the workstation (2026-12-18,
`worst/dig/pt-p2*`, `worst/pt2-check-*.log`). The boxes run no player. Captures and timings are not part of these
results.

**Plans.** The plans by digest at 30 times of Fred Town (1,603 s on) and the escape (757 s on), over a replica through
the codec and the native blocks, are main's. The S2 fills then write into reserved blocks in the fill stage. With
`MCSM_BUILD_WORKERS=2` and `MCSM_PARTICLES_PARALLEL=0` every particle stage of the two windows ran on two workers:
107,624 stages in Fred Town and 23,432 in the escape. Their plans are main's too. The route tools yield to the event
loop each frame while workers are set. The pools start there. The tree of the first step alone also had main's
Fred Town digests.

**Allocation.** `alloc_check` over the gate's data mirror passes. KB a frame of the build on main and on the branch:
the courtyard 234.7 and 234.7, the escape 576.5 and 576.5, Beacon Town 107.5 and 107.5, Fred Town 186.2 and 185.1.
The sims and the UIs are main's.

**Tests and lints.** The tests of `mcsm_particles` (41, among them a store of each game stepped and filled with and
without workers while the store is made again) and the plan blocks test of `mcsm_game` pass. The alloc and code_shape
lints pass. `dart analyze` of the changed files is clean.

**Not checked.** Captures, the player and the build's timing, which the agent boxes do not run. The workers in the
player, where the build isolate's pools start between frames. The digests of the courtyard, the Town Fair and Beacon
Town. The full tests of `mcsm_look` and `mcsm_game`. S1's fill still reads its emitter's objects on the isolate.

## Results of steps 1 to 4

The branch against main 33d283b90 on the workstation (2026-12-17, `worst/dig/pt-*`, `worst/caps/pt-*`,
`worst/runs/pt-*`). The digests of S1's windows and the first checks ran on the tree 2541fd9a5. The final tree is
02ab525a3. It adds S2's fill over a copy of its bucket's records, the vertex writer inlined into the fill, the copies of
records element by element, the rename of `S1ParticleStore` to `EmitterStore` and comments. The rename and the
comments change no behaviour of S1.

**Plans.** The plans by digest at 30 times of the escape (757 s on), the courtyard (3 s on), the Town Fair (685 s on),
Beacon Town (441 s on) and Fred Town (1,603 s on), over a replica through the codec and the native blocks, are main's.
The escape's replica reads the sim's store, which takes S1's emitter worlds from the `Placement` of their entities.
A first tree differed in the escape from 771.7 s on: a store made again during the frame's updates lost the emitters'
marks of an update, and those emitters' particles stayed a step behind. The store now keeps the marks, and a test of
`mcsm_particles` makes a store again during the updates.

**Captures.** The captures of the final tree's player on the RTX under Vulkan are main's byte for byte with their events
and audio: D1 24 frames, Beacon Town 8, Fred Town 5, the courtyard 4 and the escape 5, the sim in its isolate.

**Allocation.** `alloc_check` over the gate's data mirror passes on both trees. KB a frame of the build on main and on
2541fd9a5: the courtyard 241.5 and 241.6, the escape 590.0 and 590.0, Beacon Town 106.8 and 105.8, Fred Town 187.5
and 211.3. The sims and the UIs are main's. `alloc_run --parts` of Fred Town's window put the excess in the build's plan
making, and trees that ran S2's vertex loop twice put all of it in that loop: main's loop allocates nothing, the
branch's 27.6 KB a frame. The reads of the store's native lists in the vertex writer boxed their doubles, while the
bucket step's reads of the same lists do not. With the fill over a copy of the records in lists of its own, Fred Town's
plan making allocates 160.5 KB a frame against main's 164.6 KB. `alloc_check` of the final tree: the courtyard 241.5,
the escape 590.0, Beacon Town 105.5 and Fred Town 183.7 KB a frame of the build, the sims and the UIs main's.

**Tests and lints.** On the final tree the tests of mcsm_particles (38), mcsm_look (290) and mcsm_game (520) pass. The alloc and code_shape lints
pass, and the alloc baseline goes down. The analyze lint and `flutter analyze` of the player report what they report on
main, in the container's packages that it does not resolve and in the hdr mod.

**Timing.** Release runs of the final tree and of main on the RTX under Vulkan, back to back, each from the route's
start with `--snapshots=off` (`worst/runs/pt-t-*`, `worst/pt-rounds.txt`). The workstation was busy with other agents'
tests, builds and a gate, and the loads differ between the two trees of a pair. The build's one-plan CPU in ms at p50,
p90 and p99, with the load before and after each run:

| Window | Round | Main | Load | Branch | Load |
|---|---|---|---|---|---|
| Courtyard | 1 | 2.04 / 3.11 / 4.12 | 4.7–3.5 | 1.83 / 2.34 / 3.38 | 1.9–2.5 |
| Escape | 1 | 4.02 / 5.30 / 7.75 | 2.3–2.0 | 4.23 / 6.35 / 8.60 | 3.4–4.2 |
| Fred Town | 1 | 4.86 / 7.38 / 10.28 | 2.9–7.4 | 7.04 / 9.15 / 11.51 | 25.8–12.4 |
| Escape | 2 | 9.31 / 11.46 / 15.05 | 9.8–20.0 | 7.64 / 9.85 / 13.55 | 11.4–10.7 |

The pairs follow their loads in both directions, and none of them settles the build's cost. The branch's Fred Town run
had a load of 12 to 26 against main's 3 to 7. Round 2 with perf recorded no samples: the player writes its profile's
frames at exit, the script waited for them and attached perf to a finished player. The particle groups of the build's
profile are not measured. Next is a pair in each window on a quiet RTX, with perf attached at a fixed time after start.

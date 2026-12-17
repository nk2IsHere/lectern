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
| `Bucket` | `local` | the bucket's owner |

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
has the same range. A session's `RuntimeParticles` has one store.

## Systems

- S2's `BucketStep`, a `ChunkSystem` over the buckets, runs the simulation of each bucket's records. It reads the
  emitters' keys through the store's emitter list and runs on the store's isolate.
- S1's bucket step is a `ChunkSystem` over the emitters whose update ran in the frame (`stepped`). The emitters'
  updates of a frame now all run before it. Each emitter has a bucket of its own, so the order of the two steps across
  emitters changes no value.
- The fills read a bucket's records for one view. S2's fill writes the records' `fillRotation`, cosine and sine back.
- The boxes of the buckets read their records.
- S1's emitter world is the `Placement` world of its agent's entity in the sim's store, and for an agent that hangs
  from a bone also its parent's, as the sim made them with `AgentWorld.worldInto`. The entity is found by the agent's
  key once per serial of the store. A replica without a store walks its world by name as before.

The emitters' keys, curves, sprites and spawn state stay Dart objects in this part. A system that reads them runs on its
store's isolate. The bucket step goes to a `WorkerPool` once the keys that it reads are columns of the emitters'
entities, and only where a frame has many rows: part 4 found that a stage dispatched to workers for a few hundred rows
made the build slower.

## Exactness

The systems do the float32 and float64 steps of the code that they replace in the same order per particle. A value
that a `Vector3` held is stored in an `f32` element and each step on it rounds there, as the vector's storage rounded
it. The spawn keeps its random draws in their order. Plans by digest and captures stay byte for byte.

## Steps

1. S2's schema, `ParticleStore`, the bucket and emitter handles over it and `BucketStep`. The spawn writes its
   particle into the emitter's records. The fill and the box read the bucket's records. The `Particle` objects and the
   buckets' lists go. The tests of `mcsm_particles` read and write records. Done.
2. S1's emitters over a store of their own: each emitter's typed lists (`_ParticleStore`) go. Done.
3. S1's emitter worlds from the sim store's entities in place of the walk by name. Done.
4. Checks once at the end: digests and captures of the brief, `alloc_check`, tests and lints, and the build's timing
   against main on the RTX.
5. Later: the emitter keys as columns of the emitters' entities and the curves and sprites as asset tables, then the
   bucket steps and the fills on a `WorkerPool` where a frame has many rows.
6. Later: the fills into the plan's native blocks, which needs a block that the plan writer reserves in place of the
   copy of `PlanBlockStore.put`.

## Results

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

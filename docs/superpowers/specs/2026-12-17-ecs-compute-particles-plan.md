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

S1's `S1ParticleStore` (`gameapp/particles.yaml`) has one entity for each emitter, as GameApp.exe's port gives each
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

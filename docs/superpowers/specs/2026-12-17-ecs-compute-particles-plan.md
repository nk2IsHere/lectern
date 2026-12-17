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

`ParticleStore` holds a `FrameWriter` over `particles.yaml` in `mcsm_particles`. Only its isolate writes it and no
reader attaches. It begins one frame when it is made and keeps that slot bound for its life, so a frame copies nothing
forward. Each S2 bucket and each S2 emitter has one entity.

| Component | Fields | Written by |
|---|---|---|
| `Particles` | `count`, `f: pool f32[10]`, `d: pool f64[18]` | the spawn, AddParticles, the simulation and the fill |
| `Bucket` | `local` | the bucket's owner |

A record of `f` holds the place and the velocity, as the vectors' float32 storage held them, then the 3D rotation's
quaternion. A record of `d` holds the sizes, life, age, rotation, rotation speed, colour, animation row, bounce, frame
rate, the fill's last rotation with its cosine and sine, the sprite frame index and the emitter's entity. Integers are
exact in a float64. A pool's range has room for twice the records it held when it last grew, and `count` gives the
live ones. A store whose pools are full is made again at twice the size with the same ids.

A bucket's records are its particles in the order of the exe's bucket: AddParticles appends, the simulation's deaths
swap the last record in and an emitter that leaves the frame takes its records out in order. An emitter's records are
the particles that its update spawned in this frame. AddParticles copies them to its bucket's end in the slots' order.
The Particle spawn shapes read their source bucket's records, which hold none of this frame's spawns yet.

## Systems

- `BucketStep`, a `ChunkSystem` over the buckets, runs the simulation of each bucket's records. It reads the emitters'
  keys through the store's emitter list and runs on the store's isolate.
- The fill reads a bucket's records for one view and writes their `fillRotation`, cosine and sine back.
- The box of a bucket reads its records.

The emitters' keys, worlds and spawn state stay Dart objects in this step. A system that reads them runs on its
store's isolate. The bucket step goes to a `WorkerPool` once the keys that it reads are columns of the emitters'
entities, and only where a frame has many rows: part 4 found that a stage dispatched to workers for a few hundred rows
made the build slower.

## Exactness

The systems do the float32 and float64 steps of the code that they replace in the same order per particle. A value
that a `Vector3` held is stored in an `f32` element and each step on it rounds there, as the vector's storage rounded
it. The spawn keeps its random draws in their order. Plans by digest and captures stay byte for byte.

## Steps

1. The schema, `ParticleStore`, the bucket and emitter handles over it and `BucketStep`. The spawn writes its
   particle into the emitter's records. The fill and the box read the bucket's records. The `Particle` objects and the
   buckets' lists go. The tests of `mcsm_particles` read and write records.
2. S1's emitters over the same store: `_ParticleStore` goes.
3. Emitter keys as columns of the emitters' entities and the curves and sprites as asset tables, then the bucket step
   and the fill on a `WorkerPool` where a frame has many rows.
4. The fill into the plan's native blocks, which needs a block that the plan writer reserves in place of the copy of
   `PlanBlockStore.put`.
5. Emitter worlds from the sim store's entities in place of S1's walk by name.
6. Checks once at the end: digests and captures of the brief, `alloc_check`, tests and lints, and the build's timing
   against main on the RTX.

## Results

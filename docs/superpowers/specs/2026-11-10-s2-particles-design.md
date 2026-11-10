# S2 particles: Minecraft2.exe's emitters in S2's frame

Status: implemented (steps 1–6); what is left is in [s2](../../areas/s2.md) "Open items" (Particles, open).

## Goal

S2 draws no particles: BeaconTown's smoke and sparkles, the caves' dust, drips and torches (45 emitters in the tunnels), the recap's portal sparkles and torches.
The port draws them as Minecraft2.exe does: the same emitter keys, spawn and simulation rules, the same vertex fill, program, state and place in the main pass.

## What S2 shares with S1, and what differs

Traced statically from the exe and checked on oracle captures; the facts go into `docs/formats/s2/particles.md`.

- Files: `.particle` and `.sprite` keep S1's classes; the slicer already writes S2's (`particles/<name>.particle.json`, `json/sprite/`), and every embedded map texel is the baked float as R8G8B8A8 (round(f·255)) or RGBA16F, so the maps can be rebuilt from the floats once the slice says each map's format.
- Keys: `module_particleemitter.prop` has 181 keys (S1: 79); Ep201's emitters set about 50 of them, mostly S1's, plus Velocity Turbulence, Global Drag by Speed, Time Scale, LOD Platform Low, Inherit Agent Rotation, Lighting Enable and Contribution, Particle Group, Fade Far, Sprite Animation Type.
- Random numbers: every emitter has its own xorshift128, seeded on each enable from `Emitter - Random Seed` or, when 0 (every Ep201 emitter), the clock; S1 drew from the engine's shared generator. Where a particle lands is chance in both games; the port seeds from the agent's name, so its frames repeat.
- Simulation: velocity first, then position (S1: position first); Drag by Speed without dt; Velocity Turbulence a per-emitter random walk added at spawn; dt is the frame step times Scene Time Scale (the bucket's clamped to 1 s); the age pre-advance uses the Particle Group's force, not Global Acceleration; box extents span half of S1's.
- Drawing: S1 instanced quads with a fixed program; S2 fills four vertices per particle on the CPU (POSITION, TANGENT, COLOR1, COLOR0, optional NORMAL0/NORMAL1/TEXCOORD2, TEXCOORD0), one indexed draw per bucket and view, with the Particle effect's program (PARTICLE_VERTEX_TEXTURE on PC: the vertex shader samples the `.particle` maps; FACING_3D for streaks; ENV_LIGHTING with Lighting Enable; ALPHA_TEST for the alpha-test modes).
- Where: the main pass's blended list, after the blended meshes of the same Render Layer (the bucket's key has depth field 0x3ff), blended by its Alpha Mode (or the sprite's), depth tested GreaterEqual without writing, no culling, the glow target masked off.
- Unlit buckets bind a fixed BufferLightEnv (fog off), BufferObject identity (world-space) or the emitter's world (Local Space), BufferParticle (atlas columns and rows, pivot, linear-depth alpha scale and bias), BufferInstance (Alpha Ref).

## Design

- `packages/mcsm_particles/lib/src/s2/`: the S2 emitter as the exe has it, pure Dart beside S1's: `S2EmitterKeys` (the keys the exe reads, with the setters' conversions), `S2Xorshift` (the exe's generator, seeding and float conversions), `S2Emitter` (enable, the per-frame update and spawn loop, turbulence), `S2Bucket` (AddParticles, the simulation step, the bucket box), `S2ParticleFill` (sort, fade, the vertex fill into the exe's layout). S1's code is untouched.
- `packages/mcsm_look/lib/src/s2/frame/particle_draws.dart` (and a small state file): the frame's emitters live in `S2FrameMemory`, found each frame among the source's agents (an agent with `module_particleemitter.prop` keys, and each entry of a VFX group's `VFX Properties`, whose keys come from its prop file through `S2FrameSource.propKeys`); `S2FrameBuilder.build` steps them by the source's step before the passes, and `S2FrameBuilder.advance` steps them on frames that are not built (tools that build only at chosen times). The main pass merges the particle draws into its blended list by the exe's key.
- Buckets: world-space emitters of one setup share a bucket (the exe's key: sort, geometry, pivot, layer, alpha, files, group, flags); Local Space and the unique-bucket conditions get their own.
- Textures: the sprite's atlas as a slice texture with its d3dtx sampler; the property maps as a new plan texture made from bytes (`S2DataTexture`), kept per particle file so the plan codec and runner make each once.
- Lighting: a lit bucket binds what the lit meshes of its EnvLight Group bind (light grid, depth parameters, BufferLightEnv, BufferLightAmbient, BufferLightEnvData_High) and its Lighting Contribution per vertex.
- Slicer: each particle file's map formats and count (`maps`), read by the renderer; without them it takes three R8G8B8A8 maps (the live slice until a reslice).
- Seeds: a stable hash of the agent name and entry index, as S1's port does; the exe's clock seeds make the exe's own particles differ from launch to launch.

## Checks

- Unit tests: the generator against the exe's formulas, the spawn draw order, the simulation step, the fill of one particle against the oracle's vertex bytes (pt-mine: the tunnels' dust, eid 3201) and the maps' bytes against the capture's texture hashes.
- Plan check: the dust draw's program, state, blocks, layout and place in the main pass against the pt-mine capture; streak and lit draws against the recap's (disclaimer) and BeaconTown's (walk2-struggle) captures.
- Frames: player captures at the exe's frames of `evidence/walk` (BeaconTown, the tunnels around 887 s, the recap), exe | before | after.
- Regression: plans and captures without a visible emitter stay byte-identical (the treasure room has none), S1's tests and particles untouched.

## Plan

1. Research scripts and facts: `research/2026-11-10/particles/` (program list, shader effects, map check), `docs/formats/s2/particles.md`.
2. `mcsm_particles` S2 emitter, bucket and fill with tests.
3. The plan's data texture (plan, JSON, codec, runner).
4. Frame integration: emitter memory, particle draws, the main pass merge, `propKeys` in the runtime source, `advance` in the route tools.
5. Slicer `maps`; a small reslice into the work directory to check it.
6. Checks against the captures and the exe's frames; docs (s2.md, look.md, formats).

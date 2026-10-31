---
name: status-particles
description: S1 particles done for the treehouse torches — .particle tail codec, slice particle JSON, pure-Dart mcsm_particles (emitter/simulation/fill), TtParticle rendering in the player; open items listed
type: project
---

As of 2026-10-13 (branch `sp4`). Research: `research/2026-10-13/REPORT-particles.md`. Facts: `docs/formats/visual.md` "Particles (S1)".

- **telltale:** `ParticleProperties` tail codec: every S1 `.particle` (102) and `.sprite` (101) round-trips.
- **slice:** `json/particle`, `json/sprite`, and `particles/<name>.json` holding each animation's 1024×12 float samples.
- **mcsm_particles** (pure Dart): `EmitterParams` (module defaults), the emitter update, bucket simulation and streak/sprite fill. Tests cover births every 0.5 s, still flames, smoke acceleration, sorting and fades.
- **player:** `ParticleBinding` drives every `module_particleemitter.prop` agent of an open scene on the frame dt.
  - `ParticleDraw` in mcsm_look_scene draws through `tt_particle(.fmat|_add.fmat)` and stays out of the glow mask.
- **Accepted:** capture at 184–185 s shows the torch flame upright and point-sampled, with grey smoke rising behind it, as footage shot A. The footage smoke reads slightly bluer: open.
- **Open:**
  - cross-bucket draw order (ruled: smoke before flame);
  - smoke count (Max ignored);
  - the quad/rotation-3D geometry, sphere/cylinder spawn, affectors, smooth frames;
  - the other slice emitters (block break, flower run, water bubbles) are enabled only by Lua/chores and are unverified.

- **VFX groups (2026-10-31, fix-vfx1):** `module_vfx_group.prop` traced (0x817c30–0x8185c0) and ported: each `VFX Properties` file becomes an emitter owned by the agent, Enabled/Effect Scale from the agent's `Emitters - …` keys, hidden with the agent; the enchanted weapons' sparkles (Ep105–108), the endermite sparkles and blaze smoke, the Ep101 town-hall dust and Ep104 command-block hits now draw. Emitters on bones use last frame's bone place (the exe's one-frame lag, gdb on 0x7f1bd0). Facts: visual.md "VFX groups".

- **fix-vfx2 (2026-10-31):** `Emitter - Soft Depth Test` draws with the exe's soft-depth program (alpha × sat((sceneDepth − z)·2000/far), `tt_particle(_add)_soft.fmat` on flutter_scene's opaque linear depth; apitrace-checked on the endermite sparkles); a new particle draws from the frame after its spawn (gdb + frames, Ep104 camera flash); the swamp sword trail and pose match the exe at 30 fps once harness frames are lined up by controller time (GetTotalTime − t(chore_start) − the next frame's dt); the trail's length follows the frame rate in the exe too (mods row 61). VFX groups frame-checked in Ep104 (command block hit), Ep105 (Jungle Fortress Night sword, Skyland Town Destroyed blaze), Ep108 (Arena Walls axe). Open: the point-sampled atlas mips (loose1). `MCSM_CAPTURE_DT=1/30` captures at the harness's rate.
- **Spawn randoms and sparkle size (2026-10-31, fx3p):** the exe's spawns draw from the shared never-seeded generator 0xda3f94, so streak positions are chance (Wine runs A/A2/A3; mods row 63); the endermite sparkles match the exe at the exe's 1024×576 render size with the shipped mips. Facts: visual.md "Spawn randoms", "Endermite sparkles at the exe's render size".

**Why:** the user reported no torch fire or smoke; the torches lacked their particles.

**How to apply:** new emitters go through `mcsm_particles` with an exe-sourced test; captures without `--until` now end at their last `--at` frame, in a transparent window.

Related: [[status-sp4e]], [[status-sp3g]].

- **Spawn-frame draw (2026-10-31, fx3b):** a rate-spawned particle (stream, automatic rate, pre-roll) draws in its spawn frame; only instant-burst particles wait a frame (Wine oracle + gdb, Ep105 `fx_actorBurn_fire`; visual.md "A particle draws from the frame after its spawn", correction). Fixes the Ep105 blaze-fight burn flame showing one frame late.

- **Spawn-frame simulation, burst hold, bytes, no fog (2026-10-31, fx4):** new particles are simulated in their spawn frame (drawn one step older than AddParticles left them: the burn flame's flipbook frame); an instant burst's particle shows two frames after its spawn, three steps old (the Ep104 camera flash); the instance colour is a truncated UBYTE4N (× 0.5); particles draw without fog. Exe evidence: gdb on the update, AddParticles and the fills, an apitrace of the flash's instance and program, continuous Wine frames (visual.md "Particles (S1)", Correction 2). The Ep104 command-block flash now matches the exe within 1–2 levels per band with After Effects on and off; the Ep105 burn flame matches once the Blaze's random idle phase is set to the port's (mods row 64).

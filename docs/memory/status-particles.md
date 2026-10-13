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

**Why:** the user reported no torch fire or smoke; the torches lacked their particles.

**How to apply:** new emitters go through `mcsm_particles` with an exe-sourced test; captures without `--until` now end at their last `--at` frame, in a transparent window.

Related: [[status-sp4e]], [[status-sp3g]].

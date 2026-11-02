---
id: Q-vfx-particle-spawn-generator
title: Particle spawn positions come from one never-seeded engine generator; the port seeds per emitter
where: Every emitter; e.g. Ep105 adv_jungleFortressNight amb_hideBehindTree_2 7.8–7.93 s (the enchanted sword's streaks)
kind: deviation
added: 2026-10-31
evidence: [EXE 0x7f003b–0x7f2ce9 → 0x640aa0]
---

**Shipped behaviour.**
Where a particle spawns is a draw from the never-seeded engine generator 0xda3f94, shared with every other emitter's spawns and the WalkAnimator idle starts.
A streak in front of the blade at a given moment is chance: it depends on every draw since launch.
The port draws from a seeded generator per emitter (same distribution, deterministic per route), so its spawn positions differ from any exe run by design.

**Evidence.**
Wine oracle, "Jungle Fortress Night" debug start: two fresh launches draw the streak in front of the blade at 7.90 s.
The same run with the sword's sparkles switched on for 6 frames 2 s earlier has no streak in front and one at the hilt, and its sword glow and Jesse's idles at other phases.
docs/formats/telltale/visual/particles.md "Spawn randoms come from the engine's shared generator" and docs/formats/telltale/lua-runtime.md "The engine's second generator".

**Patch idea.**
One engine generator for particle spawns and idle starts, drawn in the exe's order from launch (with every other draw site modelled), would make harness comparisons line up; or a debug control to set an emitter's stream position.
Real-time play differs run to run in the exe itself.

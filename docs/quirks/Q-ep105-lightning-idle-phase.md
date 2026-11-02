---
id: Q-ep105-lightning-idle-phase
title: Lightning flashes come at random moments from never-seeded idle starts
where: Ep105 adv_skylandTownDestroyed, the throne-room blaze fight (cs_aidenThroneRoom_4, amb_timerSurviveFirstBlaze_1)
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep105 adv_skylandTownDestroyed lightning]
---

**Shipped behaviour.**
`fx_lightningStrikeSkylandTownDestroyed_idle` (30 s, four WalkAnimator idle controllers) keys `light_lightningAll` (to 3), `light_env_skydome_amb` (0.75 → 6), the lightningStrike interior/exterior lights and the characters' lightning lights for ~0.5 s at a time.
The idles' random start and time scale come from the engine's never-seeded generator 0xda3f94 (WalkAnimator 0x6dd513), so the flash moments depend on everything drawn since launch.
They are the same in every fresh launch on the same path; the port draws its own, so a bright gold throne room with a light-blue sky in one exe frame is a lightning flash, not a lighting difference.

**Evidence.**
Wine oracle: with the port's four controller times set into the exe (light intensities then equal to the third decimal) the frames match, flash and no flash, the timed choice and the QTE shots.
Ep105 Skyland Town, Speakeasy, Throne Room and Throne Room Night also match.
The generator is described in docs/formats/telltale/lua-runtime.md "The engine's second generator".

**Patch idea.**
A deterministic seed for idle phases (as [Q-ep105-free-fall-run-variation](Q-ep105-free-fall-run-variation.md)), or emulating 0xda3f94's every draw so the lightning flashes on the exe's schedule.

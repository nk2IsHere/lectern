---
id: Q-ep105-blaze-fireball-flipbook
title: Blaze fireballs are flat flipbooked flame quads that pile up instead of reading as balls
where: Ep105 adv_skylandTownDestroyed, the blazes' fireballs
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 cs_failSurviveFirstBlazeThree]
---

**Shipped behaviour.**
A blaze fireball (`fx_fireballBlaze`) is a camera-facing quad showing one frame of the 32-frame flame strip `fx_mcFireballBlaze`, alpha tested (mode 3).
`fx_fireballBlaze_idle.chore` flipbooks it (Move V in 1/32 steps).
Several overlap as they fly, so they read as a pile of flat flames, not a ball.

**Evidence.**
Exe harness frames of `cs_failSurviveFirstBlazeThree`: the exe draws the same flames.

**Patch idea.**
A round fireball sprite or mesh with a glow, which needs a new texture or mesh. The texture of the ghast's ball,
`fx_mcFireballGhast`, does not help. It has the same 32 frames of the flame in front of a round charge, and the dark
charge gives black patches around the flame, in the shipped look and in Vibrant Visuals.

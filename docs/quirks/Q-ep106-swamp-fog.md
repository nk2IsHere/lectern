---
id: Q-ep106-swamp-fog
title: The swamp's plain linear distance fog washes the distance flat teal
where: Ep106 adv_creepyMansionSwampTile, the whole swamp tile (cs_Enter_1 8.4 s)
kind: enhancement
added: 2026-10-30
evidence: [ORACLE ep106 env_creepyMansionSwampTile_cs_Enter_1]
---

**Shipped behaviour.**
The scene's own linear distance fog: Fog Enabled, Fog Near Plane 70, Fog Far Plane 400, Fog Color (0.365, 0.518, 0.510) on the scene agent, plus the `group_fx_fog` ground-fog sprites.
The skydome and moon override it; the low-res mansion and the clouds have their own Fog Mesh values (400/800 and 40/100).
The scene's filmic tonemap (FX Tonemap Type 2) applies on top.

**Evidence.**
Wine oracle, held camera, 20 frames: the port matches the exe's frame of the same shot.

**Patch idea.**
A better-looking swamp fog: exponential or height fog with a darker, less saturated colour and a nearer start, so the distance fades into murk instead of a flat teal wash; keep the per-mesh overrides.

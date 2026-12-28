---
id: Q-ep203-diamond-tower-step
title: Jesse, Petra and Xara step half a metre in one frame at the diamond tower's foot
where: Ep203 adv_prisonMaze (the tower), env_prisonMaze_tower_cs_diamondTower_1's (edit pass) cut at 12.83 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze - Return, cs_diamondTower_1]
---

**Shipped behaviour.**
In the wide shot of the tower, as Xara says "That's because we're not going up", the `(edit pass)` cut's data puts Xara 0.56 m, Petra 0.47 m and Jesse 0.55 m from where they stood, between two frames (12.800 → 12.833 s), and they walk on from there.
Minecraft2.exe places them there on the same frame, to the millimetre: Xara (39.800, −239.538) → (39.302, −239.803), Petra (36.941, −236.046) → (37.387, −235.897), Jesse (36.838, −237.501) → (37.368, −237.646).

**Evidence.**
The exe's places every frame over 11–15 s of the cut and its frames there (`$MCSM_DATA/evidence/anim2/oracle/mzW`), the port's headless track of the same drive (`mz_port_track.txt`); the owner's Ep203 dump 60 (`sbs/r3_60_tower_exe_owner.png`).

**Patch idea.**
Blend the three agents' movers into their 12.833 s places over a few frames.
The mod Original Game Fixes leaves it. The scene leaves out six seconds of the walk at that cut. The places before and after it belong to two walks.

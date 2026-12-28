---
id: Q-ep203-ghasts-snap-to-walk-boxes
title: The maze's small ghasts jump onto the arena's floor height when their fly-in chores end
where: Ep203 adv_prisonMaze (the return's ghast fight), after env_prisonMaze_return_bg_ghastCallsForHelp_1 and _2
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep203 Prison Maze - Return, the ghast fight]
---

**Shipped behaviour.**
The fly-in chores `bg_ghastCallsForHelp_1` and `_2` carry the small ghasts to their places in the air; once a chore ends, CombatCharacter_UpdateMovement moves each one (Movement Enabled, the default) to `WalkBoxesPosOnWalkBoxes` of its place at height 0 on its walk boxes, the arena's floor at y 13, metres away: they vanish from the shot or jump within a frame or two.
Minecraft2.exe moves them to the same places on the same frames: 8 frames after `_1` ends Ghast01 goes from (−12.7, 14.8, −1.3) to (−31.1, 13.0, −1.3) and Ghast05 from (11.4, 24.5, 1.7) to (29.6, 13.0, 9.4); on the frame after `_2` ends Ghast02, 04 and 06 go to (29.6, 13.0, −12.1), (20.6, 13.0, −23.8) and (−22.3, 13.0, 20.1) — the port's places to the decimetre on the owner's route.

**Evidence.**
The exe's places every frame from 3 s into each chore to 45 frames after it (`$MCSM_DATA/evidence/anim8/oracle/mz2_gw.txt`, `research/2026-11-22/anim8/pos_after.lua`) and the port's on the owner's route (`$MCSM_DATA/evidence/anim8/port/ghast.txt`); the owner's Ep203 dumps 55 and 56 (run 20261121-184732, 5861.6 and 5883.0 s) and the port's capture of them (`$MCSM_DATA/evidence/anim8/cap/c55_*`, `c56_*`).

**Patch idea.**
Skip the walk-box clamp for an agent whose combat AI flies (CombatGhastAI), or keep its height.
The mod Original Game Fixes leaves it. The ghasts fight on from those places. Other ones would change the fight.

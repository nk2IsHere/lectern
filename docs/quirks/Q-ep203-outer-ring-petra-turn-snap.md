---
id: Q-ep203-outer-ring-petra-turn-snap
title: Petra's arm jumps in one frame as she turns to run after knocking the warden over
where: Ep203 adv_prisonMaze, env_prisonMaze_cs_outerRing_12 at 4.78 s ("I know, let's get out of here!")
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Previously On, cs_outerRing_12]
---

**Shipped behaviour.**
Petra's `skM1_minecraftGMStandActionTurn90L_toRun` (resource 11, priority 254) starts at 4.781 s with its contribution keyed from 0 to 1 at that instant, and its targeted mover puts her 0.68 m from where she stood.
In the close shot her arm, in front of the camera, jumps between two frames.
Minecraft2.exe does the same: Petra stands at (32.277, −27.740) through 4.767 s and at (31.995, −27.125) from 4.800 s, and its frames show the arm's jump as the port's do.

**Evidence.**
The exe's places every frame and its frames over 3.5–6.5 s of the chore (`$MCSM_DATA/evidence/anim2/oracle/poW`), side by side with the owner's Ep203 dump 8 (`sbs/r3_8_petra_exe_owner.png`).

**Patch idea.**
Fade the turn's contribution in over a few frames, with its mover.
The mod Original Game Fixes corrects it.

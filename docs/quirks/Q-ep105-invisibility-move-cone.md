---
id: Q-ep105-invisibility-move-cone
title: The invisibility chored movement stops when the turning camera takes the stick out of its 55° cone
where: Ep105 adv_skylandTownDestroyed, bg_choredMovementInvisible
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 use_maya_2]
---

**Shipped behaviour.**
ChoredMovement.lua moves Jesse along the path chore only while the stick, taken relative to the camera, is within 55° ("Chored Movement - Move Tolerance Angle") of Jesse's forward.
The path turns about 70° and the camera turns with it, so a held direction drops out of the cone (up-right at 60.7° stops him), and the controls feel clunky.

**Evidence.**
The script is pure Lua; the exe's camera and agent vectors it reads equal the port's.
Exe harness at `use_maya_2` 4.19 s: camera forward (−0.367, 0.929), right (−0.930, −0.367), Jesse forward (−0.078, −0.997).

**Patch idea.**
Measure the stick against the path's on-screen direction, or widen the tolerance, so a held direction keeps Jesse moving through the turns.
The mod Original Game Fixes corrects it.

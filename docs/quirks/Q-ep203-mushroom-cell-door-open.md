---
id: Q-ep203-mushroom-cell-door-open
title: The MushRoom's cell door stands open as Jesse walks off after the plan
where: Ep203 adv_prisonMushRoom, env_prisonMushRoom_cs_plan_45 from its start
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep203 Prison MushRoom, cs_plan_45]
---

**Shipped behaviour.**
The shot that ends the plan's talk follows Jesse's legs past the cell's doorway, and the door stands open beside him, though no shot before showed it opened.
Minecraft2.exe draws the same open door at the same chore times (0.2 s and on), reached through the MushRoom's dialog node `cs_plan` after the debug start.

**Evidence.**
The exe's frames of `cs_plan_45` every 1/30 s over its first 2 s (`$MCSM_DATA/evidence/anim8/oracle/d27.zip`, `research/2026-11-22/anim8/seek.sh`) beside the owner's Ep203 dump 27 (run 20261121-184732, 2960.29 s): `$MCSM_DATA/evidence/anim8/sbs/d27_door_exe_owner.png`.

**Patch idea.**
None in the engine: the door's state is the scene's data; a patch would key it shut until the shot that opens it.
The mod Original Game Fixes leaves it. Jesse walks through the doorway. An earlier shot would have to show how the door opens.

---
id: Q-ep201-great-hall-helmet-vanish
title: Nurm's diving helmet vanishes from his hand in the shot as he lowers it, entering the great hall
where: Ep201 adv_seaTempleInterior, env_seaTempleInterior_cs_enterGreatHall_1 at 3.30 s (Nurm's nested skM1_action_jesseRemovesDivingHelmet.chore)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior debug start, cs_enterGreatHall_1 played from 3.0 s]
---

**Shipped behaviour.**
Nurm's helmet-removal chore shows `obj_helmetDiving_Nurm` at 1.26 s and its clip hides it again about 2.04 s in, at 3.30 s of `cs_enterGreatHall_1`, while he is still lowering it and the shot still frames it at its bottom right edge.
So the helmet is in the picture for a few frames and then is gone in the middle of the motion.

**Evidence.**
Minecraft2.exe: `AgentIsHidden("obj_helmetDiving_Nurm")` false through 3.267 s, true from 3.300 s (`data/evidence/origin/oracle/d3/d3/frames.jsonl`, 1/30 s steps); the port's same play: false through 3.267 s, true from 3.300 s (`data/evidence/origin/routes/d3_helmet.port.txt`).
On the reporter's route (run 20261118-093908) the event log hides it at 353.886 s, chore time 3.317, the reporter's marked frame 21368; the port's capture shows it at the right edge in the frames before (`data/evidence/origin/cap/d5_main/frame_353.84.png`–`353.87`).

**Patch idea.**
Move the clip's hide key to the camera cut at 3.94 s (354.50 s on the route), or let the helmet leave the frame first.
The mod Original Game Fixes corrects it.

---
id: Q-ep106-parlor-winslow-jump
title: Winslow jumps on screen at a nested chore's edit point the parlor camera hides
where: Ep106 adv_creepyMansionGraveyard, parlor cs_Enter_19 at 3.748 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 adv_creepyMansionGraveyard cs_Enter_19]
---

**Shipped behaviour.**
The nested `cs_Enter_20` resumes its second block at 3.7477 s exactly on its own edit point (nested time 1.895): a camera cut in cam_cutsceneChore and Winslow's switch from one walk clip to the next, 0.48 m apart.
`cs_Enter_19` keeps `cam_lDShadowLady_OTS` as the active camera (its scene key outranks the nested one), so the cut is not seen and the cat jumps on screen.

**Evidence.**
Wine oracle, the chore forced from the "Graveyard - Parlor" debug start: Winslow at (0.757, 154.830) at 3.733 s and (1.010, 154.408) at 3.767 s, the port's values.

**Patch idea.**
Key the parlor chore's camera to cam_cutsceneChore over the nested block, or smooth Winslow's walk switch.
The mod Original Game Fixes leaves it. The two walks are half a metre apart in one shot. Only a new walk would join them.

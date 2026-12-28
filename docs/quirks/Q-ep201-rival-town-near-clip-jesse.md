---
id: Q-ep201-rival-town-near-clip-jesse
title: Arriving in Rival Town, the over-the-shoulder shot cuts into the back of Jesse's head
where: Ep201 adv_rivalTown, env_rivalTown_cs_Enter_20 (Petra's "Wow, this is super impressive"), from about 2 s
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Rival Town debug start, cs_Enter_20 2.87 s: data/evidence/rest/oracle/rt f001350] [LOCAL data/evidence/flicker/keep/sbs_dump1_zoom.png]
---

**Shipped behaviour.**
The chore's camera sits about a metre behind Jesse's head with Rival Town's 0.8 m near clip plane, so the plane slices the back of his head and shoulder at the right edge of the frame: a thin sliver of his inside shows where the hair is cut.

**Evidence.**
The exe's frame of the same shot (the rest drive's Rival Town run) shows the same cut at the same place; the port's camera, near plane and Jesse's pose there are the chore's (exe | port | the owner's frame in `sbs_dump1_zoom.png`).

**Patch idea.**
Lower the camera's near clip for this shot (0.2 m keeps the head whole).
The mod Original Game Fixes corrects it.

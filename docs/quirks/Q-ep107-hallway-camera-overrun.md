---
id: Q-ep107-hallway-camera-overrun
title: A chore's camera keys run past its end, so the next chore's camera jumps back
where: Ep107 adv_portalHallway, env_portalHallway_cs_somethingsUp_7 to _12
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 env_portalHallway_cs_somethingsUp_7]
---

**Shipped behaviour.**
Chore 7 is 18.727 s long, but its camera keys run on to a key at 20.227 s, so its last 0.74 s drift the camera from x 1.992 to 1.740.
Chore 12 starts from the 17.983 s key again (x 1.992): a 0.25 m camera jump.

**Evidence.**
Wine harness, a frame per 1/30 s: the exe's camera reads 1.7398 at chore 7's end and 1.9916 at chore 12's start, as the port's 1.740 → 1.992.

**Patch idea.**
End chore 7's camera at its 17.983 s key, or start chore 12 where 7 ends.
The mod Original Game Fixes corrects it.

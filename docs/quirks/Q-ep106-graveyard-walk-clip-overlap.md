---
id: Q-ep106-graveyard-walk-clip-overlap
title: Jesse and Petra jump into place after a cut because their walk clips outlast it
where: Ep106 adv_creepyMansionGraveyard, cs_Enter_19 at 5.21 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 adv_creepyMansionGraveyard cs_Enter_19]
---

**Shipped behaviour.**
Jesse's and Petra's blocking come back at 4.8587 s, at a cut, but their walk-to-stand clips' transient movers lie on top of it until they end at 5.21 s.
The shot after the cut shows them at the walk's end, and they jump 3.7 m and 2.3 m into place (Jesse appears in front of Ivor).
The NPC that seems to float stands on top of the block in the exe too.

**Evidence.**
Wine oracle, the chore forced from the "Graveyard" debug start with the dialog stopped: Jesse at (−18.433, 102.386) through 5.200 s and (−15.005, 103.694) from 5.233 s, Petra likewise; the exe frames match the reported moment.

**Patch idea.**
End the walk clips at the cut (4.8587 s).
The mod Original Game Fixes corrects it.

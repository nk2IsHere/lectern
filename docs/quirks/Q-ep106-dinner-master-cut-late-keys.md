---
id: Q-ep106-dinner-master-cut-late-keys
title: Jesse and Petra jump into place 0.29 s after a camera cut at dinner
where: Ep106 adv_creepyMansionInterior, dinner cs_Enter_13 master cut "(line trim may 24)", master 13.771–14.059 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_Enter_13]
---

**Shipped behaviour.**
The camera cuts at master 13.7709, but the master cut's own blocking keys for Jesse and Petra (stepped `absoluteNode` keys on their agent resources) step to the new shot's places only at 14.0586.
The shot opens with both still in the previous shot's places, and they jump 1.3 and 1.7 m 0.29 s into it.

**Evidence.**
Wine oracle, the chore forced from the "Mansion Int - Dinner" debug start: Jesse at (−28.267, −14.608) until 14.0334, (−29.483, −14.197) from 14.0667, Petra likewise; the port's values to the mm.

**Patch idea.**
Move the two blocking keys back to the cut (13.7709) in the master cut.
The mod Original Game Fixes corrects it.

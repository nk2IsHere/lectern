---
id: Q-ep106-diamondminecart-anchor-gap
title: DiamondMinecart stands at his sitting spot for 0.2 s between a walk clip and his blocking
where: Ep106 adv_creepyMansionInterior, branches cs_branchCDan_1 18.784–18.982 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_branchCDan_1]
---

**Shipped behaviour.**
DiamondMinecart's walk-to-stand clip (transient) ends at 18.7841, but his blocking contribution only returns at 18.9817.
For 0.2 s he stands at his anchor, the sitting spot 2.6 m away, then jumps back.

**Evidence.**
Wine oracle, the chore forced from "Interior - Branches": (31.513, −9.338) at 18.767, (34.149, −9.354) 18.800–18.967, (31.513, −9.338) from 19.000, as the port.

**Patch idea.**
Start the blocking at the clip's end (18.7841).
The mod Original Game Fixes corrects it.

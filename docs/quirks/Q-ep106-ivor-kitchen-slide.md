---
id: Q-ep106-ivor-kitchen-slide
title: Ivor slides 2.6 m toward an earlier walk start and snaps back
where: Ep106 adv_creepyMansionInterior, cluesOutro cs_transitionToTheKitchen_7 6.86–6.98 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_transitionToTheKitchen_7]
---

**Shipped behaviour.**
Ivor's `turn90RtoWalk` clip (transient mover) fades in from 6.8646 s while its targeted-blocking T still holds the first block's stepped key (5.989, −16.312).
He slides and turns 2.6 m toward the start of his earlier walk, then snaps back to (3.912, −18.340) when T's next key arrives at 6.9745.

**Evidence.**
Wine oracle, the chore forced from "Interior - Clues Outro": (3.948, −18.305) at 6.867, (5.876, −16.423) at 6.967, (3.919, −18.334) at 7.000, as the port.

**Patch idea.**
Key T at the second block's start (6.7928) with the 6.9745 value.
The mod Original Game Fixes corrects it.

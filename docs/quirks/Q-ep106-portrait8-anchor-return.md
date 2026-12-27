---
id: Q-ep106-portrait8-anchor-return
title: Jesse snaps back 1.7 m to his anchor when use_portrait_8 ends
where: Ep106 adv_creepyMansionInterior, clues free walk use_portrait_8 end (4.07 s)
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 use_portrait_8]
---

**Shipped behaviour.**
Jesse turns and walks 1.7 m away from the portrait on the chore's transient turn and walk clips.
When the chore ends the transient mix goes, and he is back at his anchor (−32.660, 10.800) in the free-walk camera.

**Evidence.**
Wine oracle, the chore forced with the anchor placed as in play: (−32.446, 9.064) through 4.07 s, (−32.660, 10.800) after, the port's values.
Transient movers: docs/formats/telltale/chore-values.md "Transient movers".

**Patch idea.**
Write the walk's end into the anchor at the chore's end (e.g. a persistent blocking key at the end).
The mod Original Game Fixes corrects it.

---
id: Q-ep106-white-pumpkin-turn-snap
title: Jesse turns 153° in one frame when a lower-priority transient clip ends
where: Ep106 adv_creepyMansionInterior, branches cs_whitePumpkinRevealed_1 6.10–6.91 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_whitePumpkinRevealed_1]
---

**Shipped behaviour.**
Jesse's `turnL180` clip (persistent mover, priority 45) turns the anchor from 6.10 s, but the peephole clip's transient mover (priority 35) stays on top of it until its block ends at 6.9079.
The transient mix is laid over the anchor whatever the priorities (Mover 0x7daf10), so he keeps facing the peephole and then turns 153° in one frame.

**Evidence.**
Wine oracle, the chore forced: q (0, 0, 0, 1) through 6.900, (0, 0.972, 0, 0.235) from 6.933, as the port.
docs/formats/telltale/chore-values.md "Transient movers".

**Patch idea.**
End the peephole clip's block at the turn's start (6.0983).
The mod Original Game Fixes corrects it.

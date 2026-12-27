---
id: Q-ep106-portrait1-anchor-jump
title: Jesse jumps 0.82 m back to his free-walk anchor when a transient walk clip ends mid-shot
where: Ep106 adv_creepyMansionInterior, clues free walk use_portrait_1 at 1.655 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 use_portrait_1]
---

**Shipped behaviour.**
The use chore's walk-to-stand clip carries a transient (0x100000) `absoluteNode` wrapped by its targeted-blocking T, and Jesse's blocking contribution is 0 from 0 to 4.64 s.
When the clip ends at 1.655 s the Mover drops its transient mix and Jesse returns to his anchor, the spot where the free-walk path ended (−33.275, 10.569).
That is a 0.82 m jump in the middle of the shot, until the blocking returns at 4.64 s.

**Evidence.**
Wine oracle, the chore forced with Jesse placed where the walk ended: (−32.704, 11.159) at 1.633 s, (−33.275, 10.569) from 1.667 s, the port's values.
Transient movers: docs/formats/telltale/chore-values.md "Transient movers".

**Patch idea.**
Key Jesse's blocking from the clip's end (or make the walk clip persistent) in the use chores.
The mod Original Game Fixes corrects it.

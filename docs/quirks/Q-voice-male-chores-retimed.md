---
id: Q-voice-male-chores-retimed
title: Male Jesse's sets replace chores with copies squeezed to the male recordings
where: Male Jesse, every episode (worst in Ep104/105), JesseMaleChores10x / JesseMale10x sets
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 cs_saveIsa_1]
---

**Shipped behaviour.**
The male sets replace base chores with copies retimed to the male recordings, and the animations are squeezed with the blocks (`cs_saveIsa_1`: 2.65 s → 1.023 s, the run in 0.86 s), so scenes play visibly sped up.
61 of the Ep105 chores that play are shorter than 0.8 of the female timing (73 in Ep104).
See docs/formats/lua-and-resdesc.md "What male Jesse's sets change in Ep105".

**Evidence.**
Exe harness with male Jesse: `ChoreGetLength` agrees, and Jesse's transforms at the same chore times equal the port's in `cs_keepMoving_1` and `cs_saveIsa_1`.

**Patch idea.**
Where the male copy is much shorter, play the base (female-timed) chore with the male lines (keeping its line blocks), or stretch only the line blocks, so animations keep their speed.

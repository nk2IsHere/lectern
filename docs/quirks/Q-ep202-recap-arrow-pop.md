---
id: Q-ep202-recap-arrow-pop
title: A soldier's arrow shows beside him for a few frames as his bow chore starts
where: Ep202 recap, adv_previouslyOnSeaTempleInteriorCenter201, env_previouslyOn_cs_seaTemple_1 at about 14.43–14.47 s (obj_arrowPrismarineSoldier06)
kind: faithful
added: 2026-11-19
evidence: [ORACLE2 ep202 Previously On debug start, env_previouslyOn_cs_seaTemple_1 14.333–15.3 s] [LOCAL]
---

**Shipped behaviour.**
At 14.43 s of the recap's temple chore, `bg_seaTempleInterior_escape_cs_Enter_1` (played from about 25.9 s of its own time) starts `skM1_prismarineSoldierHoldBow_fireArrow.chore` on `Prismarine Soldiers06`, his bow and his arrow.
The arrow jumps from where it waited, 10 m away, into the soldier's hand at his right side, where it shows for about 70 ms before the clip draws it back behind him; at 14.97 s it flies off.

**Evidence.**
In Minecraft2.exe from the recap's debug start at 1/30 s, `obj_arrowPrismarineSoldier06` is at (0.008, 5.707, −285.880) until 14.400 s, at (0.367, 5.054, −275.393) at 14.433 s and (0.344, 4.816, −275.598) at 14.467 s, and those two frames show it beside the soldier; from 14.500 s it is hidden behind him (`data/evidence/look202/oracle/r1/look202_r1/sea/`).
The port moves it through the same places (frames 2172–2177 of run 20261119-010750) and shows it for the same time (`data/evidence/look202/sbs_item2_exe_main.png`).

**Patch idea.**
Hide the arrow until its fire clip has blended in (its contribution rises over the first 0.25 s).
The mod Original Game Fixes corrects it.

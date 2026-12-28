---
id: Q-ep202-spire-clouds-over-shaft
title: The sky's clouds show through the ice pillars of the spire's shaft
where: Ep202 adv_wonderlandSpire, env_wonderlandSpire_escape_cs_destroyShit_2 at 1.7 s (the shot up the shaft to the clock)
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Wonderland Spire debug start on Lukas's path with the playtest's choices, the clouds' controllers set to the port's time] [LOCAL]
---

**Shipped behaviour.**
The sky's cloud groups (`obj_skydomeCloudGroupA`–`H`, alpha-blended, depth-tested without writing depth) move across the scene on `obj_skydomeCloudGroup_idleClouds.chore`.
The shot looks up the shaft from 130 metres, and the clouds are at 254 metres, above the clock and the pillars.
The pillars are ice (`tile_iceWonderlandVariedA` in `adv_wonderlandSpire_meshesCCage`) with an opacity of 0.5. The blue
blocks of the clouds behind them show through, which looks as if they were in front.

**Evidence.**
The exe runs the debug start with the playtest's choices to `cs_destroyShit_2` at 1.7 s, with the cloud groups' controllers set to the port's cloud time there (`research/2026-11-20/spire/moment.txt`).
Minecraft2.exe then draws the same blue blocks over the same pillars as the port (`$MCSM_DATA/evidence/spire/d6_m6.png`, `d6_m6zoom.png`; exe frames in `oracle/m6`).
Left at the exe's own cloud time (about 265 s into the loop at that point of the debug start, against the playtest's 178 s), the blocks stand elsewhere and the pillars show clear (`ex_overview.png`, first row).
So where the clouds stand in a given shot depends on how long the scene has been open.

**Patch idea.**
None needed. The order of the draws is right, as the frame without the pillars has the same clouds and the frame without
the clouds has the whole pillars [LOCAL].

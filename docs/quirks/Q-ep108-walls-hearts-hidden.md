---
id: Q-ep108-walls-hearts-hidden
title: The health hearts disappear for the rest of the walls battle after the respawn
where: Ep108 adv_arenaWalls battle, from env_arenaWalls_battle_cs_respawnPit_1
kind: enhancement
added: 2026-11-02
evidence: [LOCAL]
---

**Shipped behaviour.**
ArenaSpleef.lua and ArenaWalls.lua call `Health_ShowDuringCutscenes(true)`; ArenaLavaRace.lua has no health at all.
On the walls day env_arenaWalls_battle turns `Health - Enabled` on at `amb_surviveHadrianAttack` (logic `2dd1caaef9cfd940`, Health 10) and off at `cs_respawnPit` (logic `4daa86fb03b61233`) after the scripted loss in `amb_cornerHadrian`.
Only `amb_dodgeTNTTrap` turns it on again (logic `e1b3f61d002f2a32`, played when Slab didn't join, before cornerHadrian).
The hearts stay hidden for the rest of the battle (`cs_cavalryRescues` through `amb_eliminateHadrian`).

**Evidence.**
The scripts and the battle dialog's logic nodes; on a played path the hearts showed only between `ui_health_show` and `ui_health_hide` before the respawn.

**Patch idea.**
Keep the hearts up for the rest of the walls battle after the respawn, and optionally for the lava race (day one's second game).

---
id: Q-ep108-walls-hearts-hidden
title: The walls battle hides the health hearts from the respawn to the next fight, and the lava race has none
where: Ep108 adv_arenaWalls battle, from env_arenaWalls_battle_cs_respawnPit_1 to amb_attackOldBuilders_2
kind: enhancement
added: 2026-11-02
evidence: [LOCAL]
---

**Shipped behaviour.**
ArenaSpleef.lua and ArenaWalls.lua call `Health_ShowDuringCutscenes(true)`; ArenaLavaRace.lua has no health at all.
On the walls day env_arenaWalls_battle turns `Health - Enabled` on at `amb_surviveHadrianAttack` (logic `2dd1caaef9cfd940`, Health 10) and off at `cs_respawnPit` (logic `4daa86fb03b61233`) after the scripted loss in `amb_cornerHadrian`.
The hearts are back, full, as Jesse attacks the Old Builders (logic `b9eba6432555817e`) and stay until `cs_oldBuildersRespawn`.
Without them are the respawn, the arrival of the friends and the choice of the weapon, about two minutes without a fight.

**Evidence.**
The scripts and the battle dialog's logic nodes. On a played path the hearts showed from 8467.0 to 8533.6 s and again from 8653.9 to 8800.0 s.
A Continue from the last checkpoint of the battle shows them too.

**Patch idea.**
Story Mode Extras has an option for each of the two. Hearts After the Respawn keeps them in view until the next fight.
Lava Race Hearts gives the race ten hearts and takes one for each missed prompt.

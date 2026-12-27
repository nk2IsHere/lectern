---
id: Q-ep108-lava-race-camera-gap
title: A 20 ms gap between nested chore copies shows the next camera's lava shot
where: Ep108 adv_arenaLavaRace, the grabOnForLife master cut (env_arenaLavaRace_action.dlog)
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep108 adv_arenaLavaRace grabOnForLife]
---

**Shipped behaviour.**
The master cut nests copies of the original chore with Time remaps.
Resource 23 (priority 3, Time remap, until 12.2744) crosses its camera key at 10.1235 at master 12.2484, and resource 21 (priority 4) only starts at 12.26832.
For about 20 ms the lava shot of the next camera key shows.

**Evidence.**
Wine harness: the exe draws the same in-between shot at master 12.25–12.265.

**Patch idea.**
Close the gap: start resource 21 at 12.2484, or hold resource 23's camera to 12.26832.
The mod Original Game Fixes corrects it.

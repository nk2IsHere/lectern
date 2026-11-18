---
id: Q-ep202-fail-station3-jesse-far
title: Jesse ends 320 m from the Colossus in the third station's failure
where: Ep202 adv_beaconTownDamaged, env_beaconTownDamaged_fight_cs_failStation3_1 from about 6 s (the death beat)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Beacon Town Damaged debug start, Dialog_Run of cs_failStation3]
---

**Shipped behaviour.**
The failure chore hangs Jesse on a Colossus hand joint (the skeleton scales its animation translations by 24) and its last keys throw him to (−280.07, 119.35, 247.04), 320 m from the Colossus's root, out of the shot, where he stays until the death screen.
The placement sweep flags it as a prop held more than 5 m from its parent.

**Evidence.**
In Minecraft2.exe, from the debug start with `cs_failStation3` run by `Dialog_Run`, Jesse is at (−280.07, 119.35, 247.04) and 320.01 m from the Colossus from 200 frames into the node, as in the port (`data/evidence/ep202/oracle/fail_station3.txt`, `oracle/fs3`, `fs3/log.txt`).

**Patch idea.**
None needed: Jesse is out of the camera's view.

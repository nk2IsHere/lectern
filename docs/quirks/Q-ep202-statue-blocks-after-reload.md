---
id: Q-ep202-statue-blocks-after-reload
title: The town statue's free-build blocks show under the hidden statue after a checkpoint reload
where: Ep202 adv_beaconTownDamaged, any checkpoint reload (the colossus's stations' deaths) to the scene's end
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Beacon Town Damaged debug start, SaveLoad_AutoLoad 600 frames after the blocks exist]
---

**Shipped behaviour.**
`obj_freebuild_statue` is a group (`group.prop`) that a chore hides as the scene opens; Group.lua hides its descendants by their `Runtime: Visible` and keeps their names in the statue's hidden-children list.
After a checkpoint reload Build.lua's Load makes the blocks again, shown, and the group's hide finds its list already filled from before the save (`if savedChildren then return`), so it leaves them shown under the hidden statue to the scene's end.

**Evidence.**
In Minecraft2.exe, the debug start's statue is hidden with its 35 blocks hidden; after `SaveLoad_AutoLoad` the statue is hidden and all 35 blocks are shown (`data/evidence/ep202/oracle/statue_reload.txt`, `oracle/st1`).
The port does the same on the same steps with 142 blocks (`st1/log.txt`); the counts differ by the slot's saved build (the oracle's slot holds an earlier run's user build, the port's debug start none: "loaded completed designer build data").

**Patch idea.**
Hide the reloaded blocks with their group (clear the group's hidden-children list on a load before Build.lua's Load runs).
The mod Original Game Fixes corrects it.

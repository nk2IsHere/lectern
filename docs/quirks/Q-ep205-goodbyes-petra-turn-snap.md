---
id: Q-ep205-goodbyes-petra-turn-snap
title: Petra turns 17° in one frame as the goodbyes start
where: Ep205 adv_beaconTownTwisted (the return), env_beaconTownTwisted_return_cs_goodbyesSuck_4 as its (manning) master cut, 2.675 s
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep205 Beacon Town Twisted - Return, cs_goodbyesSuck_4]
---

**Shipped behaviour.**
Petra's `skM1_minecraftGM_turnR90` block ends at the cut's 2.675 s, and her blocking's contribution steps on there at a yaw 17° short of the turn's end, so her body turns that far in one frame and then eases on.
Minecraft2.exe does the same: stepped through the cut, her world yaw is −266.63° at 2.6667, 2.6749 and 2.6751 s and −282.45° at 2.70 s, then −280.56° and −278.66° at 2.7333 and 2.7666 s; the port's replay of the owner's run has −266.63° to 2.6667 s, −283.39° at 2.6833 s, −282.45° at 2.70 s and −280.55° at 2.7333 s.

**Evidence.**
The exe's frames and Petra's place per frame (`$MCSM_DATA/evidence/anim9/oracle/gc`, "JQ" lines; `research/2026-11-23/anim9/gen/ep205c.txt` with `ep205_cut.lua`, which finds the cut's controller, nameless to ControllerFind, by its priority and 17.3 s length) beside the owner's Ep205 dump 40 (run 20261122-122038, 3586.28 and 3586.33 s): `$MCSM_DATA/evidence/anim9/sbs/d40_turn_exe_owner.png`.
The port's: `$MCSM_DATA/evidence/anim8/port/e40.txt`.

**Patch idea.**
Blend Petra's blocking in over a few frames where the turn block ends.
The mod Original Game Fixes corrects it.

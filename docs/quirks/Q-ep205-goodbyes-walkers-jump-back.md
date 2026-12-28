---
id: Q-ep205-goodbyes-walkers-jump-back
title: Two far walkers jump back 1.3 m behind Jesse in the goodbyes
where: Ep205 adv_beaconTownTwisted (the return), env_beaconTownTwisted_return_cs_goodbyesSuck_4 as its (manning) master cut, 16.6705 s
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep205 Beacon Town Twisted - Return, cs_goodbyesSuck_4]
---

**Shipped behaviour.**
BeaconPerson8 and BeaconPerson10 walk through the back of the shot on walk clips whose absolute movers are keyed back to the same start at each 0.8 s cycle, so at 16.6705 s both jump 1.3 m back along their path and walk on.
Minecraft2.exe does the same: stepped to 16.6704 and 16.6706 s, BeaconPerson8 moves from x −79.917 to −81.223 and BeaconPerson10 from −79.987 to −81.293, and its frames draw both walkers further left at the frame's left edge, as the owner's do.

**Evidence.**
The exe's frames and places (`$MCSM_DATA/evidence/anim9/oracle/gc`, "JQ" lines; `research/2026-11-23/anim9/gen/ep205c.txt`) beside the owner's Ep205 dump 41 (run 20261122-122038, 3600.26 and 3600.33 s): `$MCSM_DATA/evidence/anim9/sbs/d41_walkers_exe_owner.png`, `d41_walkers_exe_owner_crop.png`.
The port's: `$MCSM_DATA/evidence/anim8/port/e41all.txt`.

**Patch idea.**
Hold a walker's absolute mover across its cycle's re-key.
The mod Original Game Fixes corrects it.

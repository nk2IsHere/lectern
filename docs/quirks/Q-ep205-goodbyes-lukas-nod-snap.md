---
id: Q-ep205-goodbyes-lukas-nod-snap
title: Lukas's head snaps forward as his nod starts in the goodbyes
where: Ep205 adv_beaconTownTwisted (the return), env_beaconTownTwisted_return_cs_goodbyesSuck_10 7.6333 s
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep205 Beacon Town Twisted - Return, cs_goodbyesSuck_10]
---

**Shipped behaviour.**
Lukas's `minecraftGM_headGesture_nodYes_add.anm` (resource 24) starts at 7.6332 s at half its clip (0.80 s of 0.8), its contribution rising from 0 to 1 over 0.3 ms.
Its additive head turn is there at once: Lukas's Head turns about 5.7° forward between two frames and then eases back with the nod.
Minecraft2.exe does the same: stepped to 7.63330, 7.63345 and 7.6500 s, his Head's world rotation turns 0°, 2.3° and 3.5° more, and its frames draw the head tipped forward at 7.65 s where it was level at 7.6333 s.
The port's Head equals the exe's at the same chore times within 0.2° (q (0.0266, −0.8820, −0.0114, 0.4704) at 7.625 s against the exe's (0.0268, −0.8805, −0.0110, 0.4733) at 7.6333 s; (0.0689, −0.8796, 0.0181, 0.4704) at 7.642 s against (0.0676, −0.8792, 0.0173, 0.4713) at 7.65 s).

**Evidence.**
The exe's frames and Lukas's Head per frame (`$MCSM_DATA/evidence/anim9/oracle/gb`, "JQ" lines; `research/2026-11-23/anim9/gen/ep205w.txt` with `joints_q.lua`, the goodbyes' answer "This makes her happy." taken by the drive's third button) beside the owner's Ep205 dump 42 (run 20261122-122038, 3617.78 and 3617.85 s): `$MCSM_DATA/evidence/anim9/sbs/d42_nod_exe_owner.png`.
The port's Head replayed from the owner's run: `$MCSM_DATA/evidence/anim9/port/e42.txt` (`research/2026-11-22/anim8/res_probe.dart`).

**Patch idea.**
Start the nod's contribution over a few frames when a resource starts inside its clip.
The mod Original Game Fixes corrects it.

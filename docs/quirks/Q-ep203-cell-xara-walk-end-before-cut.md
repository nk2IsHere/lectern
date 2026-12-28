---
id: Q-ep203-cell-xara-walk-end-before-cut
title: Petra, Jack and Radar stop walking a fraction of a millisecond before Cell Xara's tunnel shot cuts
where: Ep203 adv_prisonCellXara, env_prisonCellXara_cs_separated_1 16.8995–16.8998 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Cell Xara, cs_separated_1]
---

**Shipped behaviour.**
In the tunnel close-up on Jesse, the walks of Petra, Jack and Radar behind him end at 16.8997 s of `cs_separated_1`, and their blocking takes them over from 16.8995 s at other places (Radar 3 m to the side), while the camera's stepped key holds the close-up until 16.8998 s, where the shot cuts.
A frame whose chore time falls in those 0.3 ms draws the three at their new places under the old camera, and the cut's RenderDelay then holds that picture for the next frames, so they seem to jump.
Minecraft2.exe draws the same when its frame lands there: stepped to 16.8996, 16.89975 and 16.8999 s, its frames show them moved under the close-up, and its frame at 16.9332 s still shows it; at 1/30 s from the chore's start its frames fall at 16.8667 and 16.9000 s and miss the window.

**Evidence.**
The exe's frames stepped into the window (`$MCSM_DATA/evidence/anim8/oracle/x41.zip`, `research/2026-11-22/anim8/seek.sh`) beside the owner's Ep203 dump 41 (run 20261121-184732, 4456.422 and 4456.464 s; at its 1/120 s steps one of the port's frames fell inside the window, and its picture shows until 4456.47 s): `$MCSM_DATA/evidence/anim8/sbs/d41_snap_exe_owner.png`.

**Patch idea.**
Take the camera's cut a step earlier, at the first agent mover key within a millisecond before it.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.

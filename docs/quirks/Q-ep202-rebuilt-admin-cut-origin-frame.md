---
id: Q-ep202-rebuilt-admin-cut-origin-frame
title: At a cut in the Admin's arrival the camera shows the view from the world origin for three frames
where: Ep202 adv_beaconTownRebuilt, env_beaconTownRebuilt_cs_comesTheAdmin_10 at chore time 2.0 (its master cut's hand-over from the lead-in shot)
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Beacon Town Rebuilt debug start, Dialog_StopAll, the chore played and cam_cutsceneChore read every frame at dt 1/30]
---

**Shipped behaviour.**
The chore's master cut is its embedded "(trim)" chore. On `cam_cutsceneChore` its lead-in cut fades out between 1.9999 and 2.0 s (flat 1, then 0) and the full chore comes in stepped from 0 to 1 at 2.0 s.
The frame whose float32 chore time is 1.9999994 lies in that gap: no camera value covers it, so the Mover gives the identity plus the drift additive (`cam_cutscene_driftMocap_add.anm`), about (−0.55, 0.02, −0.04).
The picture is the view from the origin (dark ground level), held for three frames by the cut's render delay, then the next shot (Jesse) follows.
When another chore drives the camera underneath (the scene's own opening shot in a debug start), its camera shows instead.

**Evidence.**
Minecraft2.exe at that frame: ControllerGetTime 1.9999994, camera (−0.5532, 0.0169, −0.0370), the port's to four decimals; its frames 759–761 the origin view, 762 the next shot (`data/evidence/ep202p/oracle/cam3`, `oracle/exe3_758_759_762.png`).
The port on a new game's route (`data/evidence/ep202p/c_rebuilt`, 551.83 s) draws the same view for the same three frames (`data/evidence/ep202p/sbs_admin10_exe_top_port_bottom.png`, exe above, port below; the world's state differs between the two runs).

**Patch idea.**
Hold the camera's last covered value while a Mover's main coverage is under a hundredth at a chore's cut hand-over.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.

---
id: Q-ep201-stalk-beast-lens-cut-frame
title: At the cut to Jesse's over-the-shoulder shot the new place can show through the old wide lens for a held frame, then the 70 mm lens zooms in
where: Ep201 adv_caveWonders, env_caveWonders_cs_stalkTheBeast_1 at 1.685–1.689 s (before "Here I come, mystery monster...")
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Cave Wonders debug start, stalkTheBeast_1 stepped at 1/120 s: data/evidence/playfix/oracle/lens1] [LOCAL env_caveWonders_cs_stalkTheBeast_1.chore, CameraLens.lua]
---

**Shipped behaviour.**
The chore keys `cam_cutsceneChore`'s place to the new shot at 1.6852 s but its `Lens - Current Lens` (35–120 mm to `lens_70mmHiBlur`) only at 1.6883 s.
A frame whose chore time falls in those 3 ms draws the new place with the old lens's field of view (39.3° against 25.8°); the lens change then runs CameraLens.lua's `OnCameraActivate` (`RenderDelay(1)`, a thread that waits for `RenderIsRendering`, and `InitFocalLength`'s own `RenderDelay(1)`), so that wide frame stays on screen through the hold before the zoomed one replaces it.
At 60 frames a second about one run in five lands a frame there; at 120 about one in three.

**Evidence.**
The exe stepped to chore time 1.6865 draws the new place at Field of View 52.35 (39.26°), keeps that picture for two more frames, and draws the 70 mm view (34.35, 25.76°) from 1.7115 [ORACLE2 `$MCSM_DATA/evidence/playfix/oracle/lens1` frames 651–654, `research/2026-11-17/playfix/lens_cut.txt`].
The owner's run and its replay draw the same two pictures (`$MCSM_DATA/evidence/playfix/sbs/lens_cut_exe_vs_port.png`: exe | port, wide above, zoomed below); the hold there is longer because the frame after the cut took 50 ms.

**Patch idea.**
Hold the frame (`RenderDelay`) from the place's key until the lens key, or move the lens key onto the cut.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.

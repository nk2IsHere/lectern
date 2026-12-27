---
id: Q-ep203-giant-enderman-dark
title: The giant enderman's reveal at the maze's exit is almost black, and the pillar in front of it a dark blur
where: Ep203 adv_prisonMaze (the return), env_prisonMaze_return_cs_EXIT_11 from about 21 s to its end
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze - Return debug start, driven to the exit, cs_EXIT_11 20.5–25.6 s]
---

**Shipped behaviour.**
The exit shot looks past a dark cobblestone pillar onto the lava-lit horizon where the giant enderman rises; the scene is lit only by the horizon's glow, so the floor, the pillar and the figures are near black, the enderman's eyes the brightest thing in the frame.
The pillar is out of focus: its cobblestone reads as a soft, stretched blur.

**Evidence.**
The exe's frames of the same moment, driven there on Ep202's drive with the ghast fight won, are as dark as the port's, the pillar as blurred: `$MCSM_DATA/evidence/look2/sbs/d64_dark_exe_owner_port.png` (cs_EXIT_11 24.48 s, the owner's dump 64) and `d63_cobble_exe_owner_port.png` (21.68 s, dump 63); the run is `$MCSM_DATA/evidence/look2/oracle/mzG` (`research/2026-11-22/look2/run_window.sh`).

**Patch idea.**
A brightness lift for this shot (the scene's exposure or the horizon light) as a mod.
The mod Original Game Fixes leaves it. The dark is the mood of the shot.

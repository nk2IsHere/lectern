---
id: Q-ep203-obsidian-floor-band
title: A flat brown band with a straight edge over the near floor as the camera closes in on the obsidian wall
where: Ep203 adv_prisonMaze, env_prisonMaze_use_obsidianWall_1 from about 0.7 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze debug start, use_obsidianWall_1 played from 0.5 s at 1/30 s steps]
---

**Shipped behaviour.**
The near floor at the bottom right of the shot is a strip of netherrack beside the cobblestone, its edge a straight line across the frame.
It lies inside the camera's near depth-of-field range (near 4.12 m, near blur 0.246 at 1.133 s), so its texture blurs into a nearly flat brown wedge as the camera moves in.

**Evidence.**
The exe's frames from 0.733 s to 1.433 s against the port's at the same chore times on the owner's route (run 20261121-184732, dump 3): the same band, edge and blur in every pair (`$MCSM_DATA/evidence/look3/sbs/d03_floor_exe_port_seq.png`); at the owner's frame (1.133 s) the exe, the owner's frame and the port side by side, and their bottom right corners cropped (`d03_floor_exe_owner_port.png`, `d03_floor_exe_owner_port_crop.png`).
The exe's frames are `$MCSM_DATA/evidence/look2/oracle/obsidian`.

**Patch idea.**
None needed; a mod could narrow the shot's near depth of field.

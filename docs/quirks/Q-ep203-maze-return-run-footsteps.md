---
id: Q-ep203-maze-return-run-footsteps
title: Jesse's running steps are loud in the maze's return
where: Ep203 adv_prisonMaze (the return), env_prisonMaze_return_cs_trustXara_3 and the runs after the first visit
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze - Return debug start, cs_trustXara] [ORACLE2 ep203 Prison Maze debug start, slideUnderGolems then the reload as the return]
---

**Shipped behaviour.**
Jesse steps at Footsteps2 volume 1.0 in the maze, the others at 0.5.
The first visit's `cs_outerRing_12`/`13` and `amb_slideUnderGolems_1` key his footstep bank to Run persistently (0x80000), and the maze's Jesse keeps it when the scene comes back as the return, so his running steps there are `FS_run_concrete_tight_distance` at full volume.

**Evidence.**
On the same start and node the exe and the port play the same footsteps: `FS_Stone_Walk_multi_03` at 1.0 26 times on both sides, `FS_Dirt_Walk_multi_02` and `_03` at 0.5 43/41 and 34/30 times (`$MCSM_DATA/evidence/audio2/maze/trustXara_footsteps.txt`); the exe keeps Jesse's Run bank after the maze's reload (`maze/persist_exe.txt`).
The port's footsteps of that scene render through FMOD 1.09.04 and through the port's mixer within 0–3 dB per octave band over the scene, the multi-instruments' random picks apart (`$MCSM_DATA/evidence/audio2/trust/trust_fs_levels.png`).

**Patch idea.**
Jesse's Footsteps2 volume 0.5 like the others'.
The mod Original Game Fixes corrects it, in the return alone.

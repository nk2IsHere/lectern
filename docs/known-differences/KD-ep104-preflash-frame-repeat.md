---
id: KD-ep104-preflash-frame-repeat
title: The exe repeats one picture before the command-block flash; the port draws one frame ahead there
where: Ep104 adv_witherstormInterior, env_witherstormInterior_cs_jesseKillsWitherStorm_1 (ChorePlay, fixed 1/30 s), controller 1.000–1.067 s
size: one frame of timing over three frames
added: 2026-10-31
evidence: [ORACLE ep104 cs_jesseKillsWitherStorm_1]
---

**Difference.**
The exe's frame at 1.000 s repeats the 0.967 s picture, and its 1.033 and 1.067 s frames show the pictures the port draws at 1.000 and 1.033 s.
From 1.100 s (the flash) they line up again.
Every other frame from 0.167 s (after the 5-frame RenderDelay hold, which the port has too) matches the port's frame of the same controller time (mean absolute difference about 1 level).

**Evidence.**
The camera agent's place and FOV read by Lua agree at the same times, and the same repeat is in all six exe runs.
Not traced: either a held render in the exe or the harness's capture timing.

**Status.**
Not chased.

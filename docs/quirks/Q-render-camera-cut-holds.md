---
id: Q-render-camera-cut-holds
title: The picture is held for a few frames at every camera cut
where: S2, every camera cut of a cutscene or dialog exchange (CameraCutDetector.lua); S1 holds frames the same way
kind: faithful
added: 2026-11-16
evidence: [EXE2 0x1404e0df0] [ORACLE2 ep201 Beacon Town Alley, the map shop] [LOCAL run 20261116-233829]
---

**Shipped behaviour.**
A camera cut's change callback runs CameraCutDetector.lua's `RenderDelay(4)`, then its cache thread and the light composer's cut; `RenderDelay(n)` raises the render-skip counter to at least n, and the exe draws nothing while it counts down.
The screen keeps the last picture of the old shot for those frames, then shows the new shot.
The holds count frames, not time: 4 frames are 33 ms at 120 Hz and 67 ms at 60 Hz.
They hide what changes in one frame at a cut: placements between a chore's end and the next one's first values ([Q-ep101-montage-held-frame-pop](Q-ep101-montage-held-frame-pop.md)), and the lighting's switch to the new shot.

**Evidence.**
The exe's frames repeat the picture before the cut for 4–7 frames after the chore's camera key; the port holds the same frames, frame for frame (the map shop's `cs_theSeaTemple_4` and `_6`: 21 held frames of 220) ([s2](../areas/s2.md), [frame](../formats/s2/frame.md) "Held frames").
In a play session at 120 Hz (ep201, 237 s, 55 holds): 3–4 held frames at most cuts (25–33 ms), 7–10 where the scripts' holds stack (58–83 ms); the new shot's first picture comes within a frame of the hold's end, and its build and record cost a few ms.

**Patch idea.**
A setting that caps a cut's hold (to one frame, or to a time).
It needs the held frames to be drawable: keep a chore's last placement until the next chore's first apply, and switch the lights with the camera, or the pops the hold hides show.

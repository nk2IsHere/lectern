---
id: Q-vfx-bone-emitter-frame-lag
title: Bone-attached emitters draw one frame behind the bone, so trails depend on the frame rate
where: Every enchanted weapon and other bone-attached emitter; e.g. Ep106 adv_creepyMansionSwampTile freerun_tilingStageFour_1 4.9–5.4 s
kind: faithful
added: 2026-10-31
evidence: [EXE 0x7f1bd0]
---

**Shipped behaviour.**
A Local Space emitter on a bone draws with the bone's place of the frame before: the emitter update 0x7f1bd0 runs before the frame's poses reach the bone nodes.
In a fast swing the streaks hang where the blade was for one frame.
The trail is one frame long whatever the frame rate: 33 ms at 30 fps, about 14 ms at 70 fps, where most of the column of streaks is gone.

**Evidence.**
docs/formats/telltale/visual/particles.md "The emitter's world lags the bones by one frame".
Wine oracle: the port at 30 fps matches the exe frame for frame at tilingStageFour 4.880–5.247 s.

**Patch idea.**
Lag the emitter by a fixed 1/30 s of bone motion (or draw local-space particles with this frame's place), so the trail looks the same at any frame rate.
The mod Original Game Fixes corrects it: an emitter on a bone draws with the place of 1/30 s ago at every frame rate.

---
id: KD-ep107-cutscene-camera-frame
title: Whether the exe draws the one frame with cam_cutsceneChore active at each switch is unchecked
where: Ep107 adv_badlandsOutskirts, cs_withoutPetra_2 → _32 and _32 → _6
size: 1 frame
added: 2026-11-01
evidence: [ORACLE ep107 cs_withoutPetra_32]
---

**Difference.**
Both the exe and the port make `cam_cutsceneChore` the active camera for one frame at each switch (harness `SceneGetCamera`).
No exe capture showed that frame, and the port held (did not present) about 8 frames there, so whether the exe ever draws it is unchecked.

**Evidence.**
The harness's per-frame active camera at both switches.

**Status.**
Not chased.

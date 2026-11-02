---
id: KD-ep107-pama-screen-glow-rotate
title: PAMA's screen transition rotates the colour pass only; its glow mask and shadows read unrotated UVs
where: Ep107/108, PAMA's screen during obj_screenBadlandsTown_transition
size: the glow of a 0.25 s flicker
added: 2026-11-01
evidence: [ORACLE ep107 obj_screenBadlandsTown_transition]
---

**Difference.**
The port applies the diffuse Rotate to the colour pass only.
The screen's glow mask and the shadow passes still read the unrotated UVs, so the glow of the 0.25 s flicker can differ from the exe.

**Evidence.**
Exe and port frames of the transition.

**Status.**
Not chased.

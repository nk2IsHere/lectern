---
id: KD-ep106-peephole-character-light
title: The peephole close-up is half as bright in a played path as in the exe's debug start (path-dependent light state)
where: Ep106 adv_creepyMansionInterior, use_peephole_8 5.33 s
size: about 2× brightness, path-dependent state
added: 2026-11-01
evidence: [ORACLE ep106 use_peephole_8]
---

**Difference.**
The painting and Jesse's eyes are half as bright in the port's played path as in the exe's debug start.

**Evidence.**
With the port's character-light state set in the exe (`light_CHAR_fireplace` and `02` off, `fireplace03` 0.5, `secretHallwayTorch03` off, the rig's fill 0.35 in (1, 0.741, 0.620), all left by the earlier dinner and blackout chores), the exe frame matches the port's within 3 levels, so the renderer agrees.
Whether the shipped game leaves those lights the same way after the same path is not checked.

**Status.**
Not chased.

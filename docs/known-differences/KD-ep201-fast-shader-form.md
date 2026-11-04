---
id: KD-ep201-fast-shader-form
title: S2's shaders run in the fast form, a level off the exact translation on a few pixels
where: S2, every scene (measured in Ep201 adv_orderHallTreasureRoom201, set A1 and the first choice)
size: under 0.25 % of a frame's pixels, almost all by 1–2 levels
added: 2026-11-04
evidence: [LOCAL Metal System Trace and A1 captures, data/evidence/s2r/gpuq_*, acc4q]
---

**Difference.**
The player's slices translate the exe's shaders without `precise` temporaries and without D3D's NaN rules for min and max (a saturate still sends NaN to 0), so Metal may contract or reorder float operations the exact form keeps in the shader's order.

**Evidence.**
GPU time per S2 frame 18.4 to 5.9 ms (p50), presented S2 frames 51 to 76 a second.
Against the exact form: on set A1 at most 0.23 % of a frame's pixels differ and under 0.01 % by more than 2 levels; the first-choice back buffer differs on 0.009 % (max 15 levels on 5 pixels).
No black, white or NaN pixels appear (formats/s2/shaders.md "Backend settings").

**Status.**
Kept, by the owner's ruling (the D1 standard, not bit-exactness). The exact form stays for oracle comparisons.

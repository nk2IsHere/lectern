---
id: Q-ep101-montage-held-frame-pop
title: Jesse sits under the forest floor for one held, undrawn frame between montage chores
where: Ep101 adv_forestTreehouse montage, cs_punchIt_2 → cs_resourceMontage_1
kind: faithful
added: 2026-10-30
evidence: [ORACLE ep101 cs_resourceMontage_1]
---

**Shipped behaviour.**
For one frame Jesse sits at the stone-punching blocks' origin (0.001, −97.295, 0.000), under the forest floor.
The held transient Location Info leaves E when the old chore ends, R holds the buildOrder chore's attach to `obj_montageStonePunchingMineForestTreehouseBlocks`, and the dialog plays the next chore at frame step 19, a frame before its first values.
The same happens when `timerCollectathon2-4` ends.
The frame is a RenderDelay hold in the exe, so it is never drawn.

**Evidence.**
Wine oracle: the exe's frame has the same position as the port's, and the exe frames around it are identical (Reuben's close-up held).
Location Info rules in docs/formats/telltale/engine-api/properties.md "Chore-written values".

**Patch idea.**
Nothing to see today.
If held frames ever get drawn (a mod that drops cut holds), keep a chore's E hold until the next dialog chore's first apply.

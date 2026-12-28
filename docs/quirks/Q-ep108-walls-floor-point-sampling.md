---
id: Q-ep108-walls-floor-point-sampling
title: Point-sampled floor and hay textures shimmer as the camera steps
where: Ep108 adv_arenaWalls, cs_oldBuildersRollOut_18 at about 2.4 s
kind: enhancement
added: 2026-11-02
evidence: [ORACLE ep108 cs_oldBuildersRollOut_18]
---

**Shipped behaviour.**
The floor and hay blocks at the bottom right are point-sampled (POINT/POINT/POINT with the shipped mips).
The camera's small turns step every third frame, so their texels jump at each step.

**Evidence.**
Wine harness from a debug start (darker than a played path): the exe's frames show the same stepped shimmer there (mean |Δ| 2.0 % of the region's luminance per step, the port's 3.3 %).

**Patch idea.**
Done in Original Game Fixes for texels that are smaller than a pixel ([look](../areas/look.md) "Corrections of the
original games"). The ground of wide shots has no line at the change of the mip level and does not shimmer, such as in the
desert of Ep107 and in Beacon Town. The floor and the hay of this shot are nearer. Their texels are larger than a pixel at
1920 by 1080, and they still step with the camera. Edges as wide as a pixel between these texels, which need a longer read
in the main programs, lowered the change from frame to frame by 3 % and are left out.

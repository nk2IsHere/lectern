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
Not in Original Game Fixes. A sampler that gives the mean of texels smaller than a pixel takes the line at the change of
the mip level out of wide shots, such as the desert of Ep107 and Beacon Town, and keeps the hard edges of near texels. But
draws with two samplers do not join, and the render thread then recorded about 130 draws more in the busy fight of Ep102,
0.9 ms of 8 on an RTX 3090 machine under load. It needs one sampler for all textures that join, which is wrong for the
skins, as their parts lie beside each other in one texture. The floor of this shot would not change, as its texels are
larger than a pixel at 1920 by 1080.

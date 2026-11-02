---
id: Q-ep105-throne-room-cloud-slabs
title: Clouds below the castle draw as overlapping translucent block slabs cut off at the platform edge
where: Ep105 adv_skylandThroneRoomNight, clouds below the castle
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 adv_skylandThroneRoomNight clouds]
---

**Shipped behaviour.**
Three skinned `obj_cloudsMovingBig` layers (Constant Alpha 0.7/0.8, their own fog colour, two of them flipped) draw as overlapping translucent block slabs.
The platform's edge cuts them off.

**Evidence.**
Exe harness camera shot from the reported camera: the exe shows the same layered purple slabs.

**Patch idea.**
Softer, sorted cloud slabs (per-block sorting or a fade at the slab edges); see also [Q-ep105-free-fall-clouds](Q-ep105-free-fall-clouds.md) and [Q-ep106-graveyard-cloud-cut](Q-ep106-graveyard-cloud-cut.md).

---
id: Q-ep105-gold-flat-env-map
title: Gold blocks reflect a flat 2D environment map that doesn't follow the room
where: Ep105 adv_orderHallTreasureRoom, gold blocks, cs_meetLukas_1 at 9.0 s
kind: enhancement
added: 2026-10-29
evidence: [ORACLE ep105 adv_orderHallTreasureRoom cs_meetLukas_1]
---

**Shipped behaviour.**
The gold blocks' reflection is the flat 2D environment map `env_environmentMapGoldSorenCourtyardC`, read at R.xy (not a cube map).
The reflection therefore doesn't follow the room.

**Evidence.**
The exe frame at the same chore time looks the same as the port's.

**Patch idea.**
Real reflections for glass and metal blocks (cube or screen-space), as an enhancement.

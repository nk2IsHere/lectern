---
id: Q-ep106-graveyard-cloud-cut
title: The block-slab clouds over Winslow end in a straight diagonal cut
where: Ep106 adv_creepyMansionGraveyard, env_creepyMansionGraveyard_cs_theresThePortal_2 at 9.97 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_theresThePortal_2]
---

**Shipped behaviour.**
The `obj_cloudsSkylandTown` block-slab clouds end in a straight diagonal cut at the top left of the shot.
Same family as [Q-ep105-throne-room-cloud-slabs](Q-ep105-throne-room-cloud-slabs.md) and [Q-ep105-free-fall-clouds](Q-ep105-free-fall-clouds.md).

**Evidence.**
Wine oracle with the three cloud idle chores set to the port's times (`obj_cloudsMovingBig_idleMove` 598.96 s, `fx_cloudsMoving_idle` 74.32 s): the exe draws the same cut at the same moment.

**Patch idea.**
Done in Original Game Fixes with the soft clouds of [Q-ep105-free-fall-clouds](Q-ep105-free-fall-clouds.md).
The clouds of this scene are wide slabs, which are soft from below too.

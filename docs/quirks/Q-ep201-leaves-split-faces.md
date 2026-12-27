---
id: Q-ep201-leaves-split-faces
title: The leaf blocks' faces stand apart at their corners
where: Ep201 adv_beaconTown, the opening credits (env_beaconTown_cs_radarTalk_1 about 24.7 s) and every leaf block
kind: faithful
added: 2026-11-11
evidence: [ORACLE2 ep201 BeaconTown opening credits, cs_radarTalk_1 24.6–24.7 s]
---

**Shipped behaviour.**
A leaf block is drawn as separate cut-out planes, so at a block's corner the top and side faces stand apart and the sky shows between them, which reads as a broken or torn sway.

**Evidence.**
The exe's frames of the credits shot at 24.60, 24.67 and 24.73 s show the same separated faces at the same places as the port's at the same chore times, plane for plane.

**Patch idea.**
Done in Original Game Fixes with a weaker sway of the leaf blocks ([look](../areas/look.md) "Corrections of the original
games"). The faces share their corners in the mesh. The vertex function pushes each one along its own normal, by 0.16
metres at the strength 4 of most trees, which parts them. A push whose direction comes from the place would keep the
full sway. It needs a second form of the vertex function from the cook.

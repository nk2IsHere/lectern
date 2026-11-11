---
id: KD-ep201-enlighten-queue-unseen-mesh
title: Cave Wonders' tunnel mesh queues its Enlighten materials in the exe but not in the port at the scene's start
where: Ep201 adv_caveWonders, the debug start's opening shot
size: 18 of system 0's 379 clusters keep the default albedo; the drawn picture does not sample Enlighten's output yet
added: 2026-11-11
evidence: [ORACLE2 Cave Wonders debug start: sched201 enl/oracle_mat, s2h4 sweep-oracle adv_caveWonders]
---

**Difference.**
At its first drawn frame the exe queues the material changes of `adv_caveWonders_meshesMTunnel` with the opening shot's other meshes; the port's view test, through the shown camera only, never takes that mesh within the first 98 frames, so its clusters keep the default albedo, emissive and transparency.
Every other mesh the exe queues there the port queues too, and nothing more: systems 1 and 2 match the exe's dump byte for byte, system 0 in 200 of its 218 changed clusters.

**Evidence.**
`$MCSM_DATA/evidence/sched201/enl/`: `oracle_mat/mat.log` (the exe's queue from the debug start, research/2026-11-03/s2h4/mat.gdb), `fix/` (the port's buffers 90 frames after the scene opens and the agents its view test drew), `clusters.py` (the clusters changed on each side).

**Status.**
Open: which of the frame's other views (the shadow cascades, a local light's shadow camera) draws the tunnel mesh is not traced; the port's view test takes the shown camera alone ([frame](../formats/s2/frame.md) "Skeletons mix only for drawn agents").

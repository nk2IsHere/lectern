---
id: Q-ep202-sculpture-room-verbs-off-screen
title: Ride A's statue opens its verbs past the screen's right edge from beside its platform
where: Ep202 adv_wonderlandRideA, the sculpture room's free walk (cam_nav_sculptureRoom) with Jesse beside the statue's platform, about (5.75, 0, -0.86)
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, Jesse put at the port's spot, the pointer pushed right]
---

**Shipped behaviour.**
The sculpture room's nav camera follows Jesse along the room and pans only 5° either way with the reticle, so from beside the statue's platform it looks away from the statue, whose dot stays at x 1.46.
The reticle stops at 96 % of the screen; pushed there it still selects the statue (the agent under it is the statue's own mesh), and Reticle.lua opens the verbs at the dot (Look At and Use at x 1.49), off the screen, so neither can be pointed at or clicked from there.
A player walks back into the room, where the camera shows the statue and its verbs, as the episode probe's `--person` does.

**Evidence.**
In Minecraft2.exe, with Jesse put at the spot (5.75, 0, -0.864, facing -94°) and the pointer pushed right: the camera at (7.602, 2.659, -4.536) turned (10, -4.00), the dot at (1.462, 0.542), the verbs at x 1.486; the port's run `raA2` there has the camera at (7.602, 2.658, -4.562) turned (10, -4.00), the dot at (1.458, 0.540), the verbs at x 1.48 (`data/evidence/ep202i/oracle/ra2/s12_settled.json`–`s15_aimed.json`, `runs/raA3/watch.txt`, `sbs/rideA_stallspot_exe_port.png`).

**Patch idea.**
Clamp the verbs' anchor into the screen (Reticle.lua's `reticleExpandedParent`), or let the pan camera turn far enough to bring a selected dot inside.
The mod Original Game Fixes corrects it.

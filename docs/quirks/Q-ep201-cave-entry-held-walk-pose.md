---
id: Q-ep201-cave-entry-held-walk-pose
title: Entering the Cave of Wonders, Jesse holds a mid-stride pose until the player walks
where: Ep201 adv_caveWonders, env_caveWonders_cs_Enter_1 from about 1 s on
kind: faithful
added: 2026-11-11
evidence: [ORACLE2 ep201 new game, CaveWonders cs_Enter_1]
---

**Shipped behaviour.**
After Jesse walks up into the cave, the camera waits behind him with the walk keys' hint, and he stands frozen mid-stride (left arm forward) until the player takes control and walks.

**Evidence.**
The S2 oracle's new-game run, idle at that moment, draws the same held pose and camera at `cs_Enter_1` 1.17, 2.67, 4.17 and on to 11.7 s, frame for frame as the port does at the same chore times.

**Patch idea.**
Blend the walk-up clip's last frame into Jesse's idle while the game waits for input.
The mod Original Game Fixes leaves it. The scene waits in the middle of the step. It has no pose of Jesse to wait in.

---
id: Q-ep101-nether-train-across-elevator
title: The minecart train stands across the piston elevator that lowers it
where: Ep101 adv_theNetherTrainTile, env_theNetherTrainTile_cs_trackSwitch_1 at 1.55–8.33 s
kind: faithful
added: 2026-12-27
evidence: [ORACLE ep101 cs_trackSwitch_1 at 3.6667 s] [EXE 0x9e5110, 0x675a00] [LOCAL]
---

**Shipped behaviour.**
The carts turn from the line of the track into a line across the elevator as it starts to go down, and hang in the air on both sides of it.
They are back on the track with the next shot.

**Evidence.**
The resource `obj_trackPistonElevatorTheNetherTrainTile_lowersCarts.chore` places the carts at the elevator's position with the rotation (0, 0, 0, 0), while the elevator has its own key with a turn of −90° [LOCAL].
A zero rotation leaves the clip's positions as they are [EXE 0x9e5110, 0x675a00].
GameApp.exe with the chore at priority 20000 has `obj_mineCartJesse` at (1.765, 16.824, 200.163) without a turn and the elevator at (−0.017, 12.322, 200.163) turned by −90°, as the port has them.
The carts' keys before 1.55 s are at x −0.017 along z, at the distances that the clip has along x [LOCAL].

**Patch idea.**
Give the resource's target placement the elevator's rotation, (0, −0.7071, 0, 0.7071). The carts then stay on the line of the track.
The mod Original Game Fixes corrects it.

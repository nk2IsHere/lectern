---
id: Q-ep202-ridec-shadow-atlas-full
title: In Ride C's entrance a lamp's shadow pops in when another lamp leaves the view
where: Ep202 adv_wonderlandRideC, the entrance chamber's lamps, e.g. env_wonderlandRideC_cs_enterChamber_7 at 8.2 s and 9.1 s
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Wonderland Ride C debug start on Lukas's path, frames 257–330] [EXE2 0x1403d71d0, 0x1401dfd30, 0x1404667a0] [LOCAL]
---

**Shipped behaviour.**
The view of the entrance lists about 24 local lights, and 18 of them want a shadow of their own (Shadow Type 2, with casters).
Each takes a whole layer of the 16-layer moment atlas, because each one asks for more than a quarter cell's 504 texels ([s2/lighting](../formats/s2/lighting.md) "The shadow atlas").
The cells are handed out in the frame's list order, and every shadow asked for in the same frame stays.
So the lights past the sixteenth get no cell.
They stay in the light list and light their surroundings with no shadow at all (a shadow layer of 0xff reads as fully lit).
When one of the first sixteen leaves the view, its layer goes to the next light in the list, and that light's shadow appears on the next frame.
That frame shows as a snap: a block that was lit by the lamp turns dark on one side.

**Evidence.**
The exe's atlas holds 16 layers of 1024 in the High light mode (0x1404667a0).
When the allocation fails (0x1401dfd30 returns 0), the light-list walk (0x1403d71d0, at 0x1403d7816) skips the layer list and keeps the light.
From the debug start with `LogicSet( "2 - Chose Lukas", true )`, Minecraft2.exe pops the same shadow between frames 306 and 307.
That is the frame on which the port's list hands `light_ENV_P_BackRoomCeiling01`'s and `02`'s layers to `light_ENV_P_entranceDoor04` and `light_ENV_P_entranceTunnel03_dyn` (chore time 9.08 s).
The side-by-side is `$MCSM_DATA/evidence/spire/rc_snap307.png`, with the exe frames in `oracle/rc1` and the port's in `cap/rcm2`.
The port pops it whether or not local shadows are kept across frames (`rt/d1off_run`, every pass recorded).

**Patch idea.**
Done in Original Game Fixes ([look](../areas/look.md) "Corrections of the original games"). Every light has a shadow, and
where the atlas is full the smallest ones take a quarter of a layer. More layers would take 8 MB of memory each.

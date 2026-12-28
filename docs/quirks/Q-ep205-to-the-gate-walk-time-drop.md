---
id: Q-ep205-to-the-gate-walk-time-drop
title: Petra's legs jump for one frame on the walk to the gate
where: Ep205 adv_beaconTownTwisted (the return), env_beaconTownTwisted_return_cs_toTheGate_21 (its trim cut), original time 19.7914–19.7915 s
kind: faithful
added: 2026-11-23
evidence: [ORACLE2 ep205 Beacon Town Twisted - Return, cs_toTheGate_21]
---

**Shipped behaviour.**
Petra's walk (`skM1_minecraftGM_walk.anm`, resource 164) has a `Time` curve that runs a cycle from 0 to 1 and drops back to 0 over 0.1 ms at each cycle's end (19.7914 → 19.7915 s of the original chore).
A frame whose time falls inside a drop interpolates between the cycle's end and its start, and draws the walk's pose of that fraction (0.357 s at 19.79144 s): her legs cross and her arm swings across her body for that frame.
Minecraft2.exe interpolates the same keys: stepped to 19.79144 s, its frame draws the same crossed legs and arm; at 1/30 s from the chore's start its frames fall at 19.7583 and 19.7910 s and miss the drop.

**Evidence.**
The exe's frames at 19.7910, 19.79144 and 19.8164 s (`$MCSM_DATA/evidence/anim8/oracle/br.zip`, `research/2026-11-22/anim8/seek.sh`) beside the owner's Ep205 dump 39 (run 20261122-122038, 3569.925–3569.975 s; the frame shown at 3569.95 s was built at 19.79144 s): `$MCSM_DATA/evidence/anim8/sbs/d39_legs_exe_owner.png`.
The port's resources per frame: `$MCSM_DATA/evidence/anim8/port/e39.txt` (`research/2026-11-22/anim8/res_probe.dart`).

**Patch idea.**
Evaluate a `Time` curve's sub-millisecond drop as a step at its second key.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.

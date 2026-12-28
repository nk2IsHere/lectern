---
id: Q-ep201-pan-camera-first-entry-pitch
title: The first walk into a pan camera's area looks up or down by the launch's string-hash seed
where: Ep201 adv_beaconTown free walk, cam_nav_180 (from cam_nav_approachingGate), and any pan camera entered while another is active
kind: faithful
added: 2026-11-11
evidence: [EXE2 0x140961390, 0x140960e23] [LOCAL Minecraft2ReticleCameraControl.lua, Minecraft2Trigger.lua] [ORACLE2 ep201 new game to BeaconTown's walk to the mine: sched201 nav/oracle_s0 (Lua seed pinned to 0) against cull201 nav/port2 and nav/oracle3, nav/oracle4 (unpinned)]
---

**Shipped behaviour.**
The first time Jesse walks from `cam_nav_approachingGate`'s area into `cam_nav_180`'s, the camera either settles level on him (pitch −5.5°, its vertical NavCam at time 0.5, then drifting up with the reticle) or stays pitched down at +4.5° (the vertical NavCam left at time 0); which one depends on the launch.
The port, hashing Lua strings with seed 0, shows the first; the playtest's re-entry pitch (dump 22) follows from it.

**Evidence.**
The trigger's `Trigger_OnEnterCamera` calls `ReticleCameraControl_ActivateCamera`, whose first initialisation of the camera yields a frame and then calls `ReticleCameraControl_Reset`; that starts `ResetThreaded`, which walks `mActiveCameras` with `pairs` and yields inside the loop on the first camera it resets (`cam_nav_approachingGate`).
Only after the reset returns does `ActivateCamera` add `cam_nav_180` to `mActiveCameras`, so whether the suspended walk still reaches it depends on where its key lands in the table's hash part.
When it is visited, the reset sets the desired percentages to −1 and settles the vertical NavCam at 0.5; when not, the thread ends a frame after it starts and `ReticleCameraControl_Update` applies the camera's default `Pan Cam - Percentage Desired Horizontal`/`Vertical` (0), pinning both NavCams at time 0.
Lua 5.2.3 seeds each new state's string hashes from `time()` and three addresses (`makeseed`, [s2/lua](../formats/s2/lua.md) "Build"), so the order changes from launch to launch.
With the seed pinned to 0 (the harness's `luaseed`), the unprobed exe walks `mActiveCameras` as `cam_nav_approachingGate;cam_nav_180;`, resets `cam_nav_180` and matches the port frame for frame: same reset frames, pitch −5.539° on both, yaw within 0.08° and the reticle within 0.002 over the 40 frames (`$MCSM_DATA/evidence/sched201/nav/cmp_s0_port2_oracle3.txt`).
Two unpinned launches (`cull201/nav/oracle3`, `oracle4`) walked it as `cam_nav_180;cam_nav_approachingGate;` and left the camera at +4.461°.
Over the Ep201 slice's scripts, the only other `pairs` walks that wait inside the loop are CombatMagmaGolemBossAI.lua's pools (agent keys) and LightComposerCharacter.lua's template lights (no key added while it waits) (`$MCSM_DATA/evidence/sched201/nav/sweep_pairs_yield.txt`).

**Patch idea.**
Add the camera to `mActiveCameras` before its first reset (or reset it again from `ReticleCameraControl_ActivateCamera` when the running reset began without it), so every launch settles it.
The mod Original Game Fixes corrects it.

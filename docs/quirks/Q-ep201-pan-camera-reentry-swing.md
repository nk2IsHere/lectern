---
id: Q-ep201-pan-camera-reentry-swing
title: Walking back into a pan camera's area shows its old aim and swings round to Jesse
where: Ep201 adv_beaconTown free walk, cam_nav_180 (from cam_nav_approachingGate)
kind: faithful
added: 2026-11-11
evidence: [LOCAL Minecraft2ReticleCameraControl.lua, BlendCamera.lua, Reticle.lua] [ORACLE2 ep201 BeaconTown free walk, the walk to the mine: cull201 nav/oracle1 against nav/port1]
---

**Shipped behaviour.**
The second time Jesse walks into `cam_nav_180`'s area, the camera cuts in with the aim it had when he last left, facing where he stood then, and swings some 110° to him over the next second.

**Evidence.**
Minecraft2ReticleCameraControl.lua resets a pan camera's rig (`ReticleCameraControl_Reset`: both NavCams settled on the player and the reticle centred) only when the camera is first initialised, when its `Pan Cam - Enabled` changes, when BlendCamera.lua blends to it and when the player changes; a camera change to an initialised camera runs `SetCamera`, which resets nothing.
The player proxy the horizontal NavCam tracks is placed only while its camera is active (`ReticleCameraControl_Update`), so on re-entry that NavCam faces the proxy where Jesse last left the area until the update re-places it at him, then turns at its dampening; the vertical one keeps the time it drifted to.
In the playtest (route at 1039.74 s, dump 22) the rig re-entered with its vertical NavCam at time 0.812 (−11.8°) and its horizontal one facing −9.4°; the player proxy jumped from (−74.9, 1.5, 5.1) to (−75.0, 1.5, −4.0) and the camera turned from −10° to −119° by 1040.5 s.
On a first entry the exe and the port run the same reset on the same frame and stay within 0.07° in yaw, 0.01° in pitch and 0.001 of the reticle over the next 100 frames, and every reset and camera initialisation of the drive lands on the same frame (the port's count one lower) (`$MCSM_DATA/evidence/cull201/nav/cmp_oracle1_port1.txt`, the probe of `research/2026-11-10/navcam/probe_nav.py` on `bt_180.json`).
The re-entry pitch (−11.8°, up) carries the first entry's: the port's settles the vertical NavCam at time 0.5 and lets it drift up, as the exe does with the port's Lua string-hash seed; launches whose seed orders the rig's camera table the other way leave it at time 0 (+4.5°) ([quirk](Q-ep201-pan-camera-first-entry-pitch.md)).

**Patch idea.**
Reset the rig (`ReticleCameraControl_Reset`) from `ReticleCameraControl_OnCameraChange` whenever the shown camera changes to a pan camera.
The mod Original Game Fixes corrects it: the rig is reset each time Jesse walks into the area of a pan camera, which also puts the reticle in the middle.

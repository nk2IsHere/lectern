---
id: Q-ep201-dog-bone-use-end-snap
title: Giving the puppy its bone, Jesse snaps from the petting pose to his idle at the chore's end, on the station camera
where: Ep201 adv_beaconTown free walk, the dog's station (env_beaconTown_use_dog_1, cam_station_dogBone)
kind: faithful
added: 2026-11-11
evidence: [ORACLE2 ep201 BeaconTown free walk, env_beaconTown_use_dog_1] [LOCAL Station.lua]
---

**Shipped behaviour.**
When `env_beaconTown_use_dog_1` ends (3.492 s), Jesse jumps from the petting clip's held last frame to his idle (his head moves 22 cm), and the dog's station camera, which stays until the player leaves the station, shows the jump.

**Evidence.**
The exe, with probe agents on Jesse's head, root, right wrist and pelvis, holds the clip's last pose to the chore's end and then gives his idle pose, the same joint positions as the port's to 0.1 mm on both sides (head (−35.0022, 1.4861, 6.4563) → (−34.9036, 1.5410, 6.6379)); the five frames after the end are RenderDelay holds in both.
Nothing blends the hand-over ([Q-anim-exchange-pose-snap](Q-anim-exchange-pose-snap.md)); Station.lua keeps the station camera pushed until `Station_Exit`.

**Patch idea.**
A short crossfade from a chore's last pose into the walk animator's idle when no cut hides the change.
The mod Original Game Fixes corrects it.

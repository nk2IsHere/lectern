---
id: Q-ep107-portal-network-chore-unloadable
title: The portal-network cutscene chore holds an unnamed class the exe can't load
where: Ep107 adv_labMesaUnderground, env_labMesaUnderground_cs_portalNetwork_16
kind: faithful
added: 2026-10-27
evidence: [ORACLE ep107 cs_portalNetwork_16]
---

**Shipped behaviour.**
The chore holds an Animation value of a type no database or exe string names (`691c7ae3b992f499`, three empty tracks), so the exe can't load it.
`ChoreGetLength` returns 0 (its neighbours: 7 and 16.273 s) and `ChoreGetAgents` nil; its exchange plays an unnamed chore at priority 9900 for two frames.
Harper's two recorded "[pickup1]" lines ("Maybe it's not getting through to you but PAMA is dangerous! …" and "Barren. Dead. Everything walking and talking in perfect unison…") never play.
The port's reader parses the chore and round-trips it byte for byte; the slicer leaves it out as one the exe cannot load.

**Evidence.**
Exe harness: the chore's length, agents and the generated chore's priority and duration.

**Patch idea.**
Restore the shot and play it with its two Harper lines (see also [Q-ep107-portal-network-missing-shot](Q-ep107-portal-network-missing-shot.md)).

The mod Original Game Fixes plays it. The converted game lacks the chore, as the walk drops a file with a class that `MetaFile.exeLoadFailure` finds unknown to the exe and lists it under `unresolved`.
`mods/fixes/ep107/restore.yml` has the names of the chore and of the clips for Harper's lips in the two lines. The main menu restores them from the player's own copy of the game ([pipeline](../areas/pipeline.md) "Restored files"), and `playExchange` plays the chore when the slice then has it.
The chore's three unnamed tracks are empty. Two of its gestures are in no archive that Ep107 loads and stay out: `petra_headGesture_rollEyes_add` and `skM1_minecraftGMStandA_enragedGestureA_add`.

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
Restore the shot: slice the chore and play it with its two Harper lines (see also [Q-ep107-portal-network-missing-shot](Q-ep107-portal-network-missing-shot.md)).

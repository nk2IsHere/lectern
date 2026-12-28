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
The converted game lacks `env_labMesaUnderground_cs_portalNetwork_16.chore`. The rule that leaves it out has two halves:
- `VfsSliceInput.file` (`tools/mcsm/lib/src/slice/slice_input.dart`) throws `ExeCannotLoadError` for a file with a class that `MetaFile.exeLoadFailure` finds unknown to the exe (`s1UnnamedTypes`, `exeKnows: false`). The walk (`mcsm_convert`'s `walk_closure.dart`) then drops the file and lists it under `unresolved`.
- `playExchange` (`mcsm_game`'s `session_flow_host.dart`) asks `SliceIndex.exeCannotLoad` and plays the empty generated chore.

The change: the walk keeps the file, what it refers to and its record under `unresolved`, and `playExchange` plays it when `SliceIndex.fixes` is set and the slice holds it. The three unnamed tracks are empty and need no meaning.
It needs a new number of the game folder's format and a conversion of Ep107 for both halves. Without the mod the game stays as it is.

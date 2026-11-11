---
id: Q-ep201-crafting-sounds
title: Crafting plays only a cloth rustle and a placement click per slot, a press per pick and one sound for the result
where: Ep201 adv_beaconTown crafting (and every crafting table)
kind: enhancement
added: 2026-11-11
evidence: [ORACLE2 ep201 Beacon Town free walk, crafting chores played from Lua] [ORACLE fmod109 cut31]
---

**Shipped behaviour.**
A pick plays `ui_press` (sfx_crafting_press.chore's emitter; its own chore sound resource is disabled), a placement plays `fol_Cloth_Movement_multi` and `sfx_craftTablePlacement_multi` (0.28 s), a removal adds `sfx_craftTable_grab_block_multi` and `sfx_craftTable_block_slide`, and the finished item one `sfx_craft_<kind>` sound; moving between slots plays nothing.

**Evidence.**
The same press, placement, removal, back, increase, down and finish chores played in the exe and in the port start the same events on the same frames, with the same volumes (the cloth ramp to 0.79 and back) [ORACLE2 data/evidence/audio201/oracle/craft against port/craft].
FMOD 1.09 renders the playtest's crafting window from the port's commands within 1 dB of the port's mixer per half second [ORACLE fmod109 data/evidence/audio201/oracle/cut31.wav].

**Patch idea.**
A hover sound on the crafting slots, if a quieter-than-shipped crafting feels empty.

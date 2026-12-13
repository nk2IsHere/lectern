---
id: Q-ep102-olivia-repeater-line-no-lipsync
title: Olivia's line "Guess we'll need to get another repeater" has no lip sync
where: Ep102 adv_ellieCourtyard, env_ellieCourtyard_cs_calvin_19, line 367176410
kind: faithful
added: 2026-12-13
evidence: [LOCAL data/catalog/s1/files.jsonl] [LOCAL episode_probe ep102_male problems.txt]
---

**Shipped behaviour.**
The line plays its voice, `367176410.wav` in `MCSM_pc_Minecraft102_voice.ttarch2`, but the game's archives hold no `367176410.anm`.
The lines around it have theirs, such as `367176402.anm` and `367176403.anm` in `MCSM_pc_Minecraft102_anichore.ttarch2`.
So no lip-sync animation drives Olivia's mouth while she says it, and her mouth stays as the face chores leave it; her eyes still blink.
The port logs `no lipsync 367176410 for skM1_olivia` when the cutscene starts.

**Evidence.**
The catalog of the shipped archives lists the voice file and no animation of that name.
The owner's dump of 0.4.7 (`$MCSM_DATA/evidence/owner-dumps-1213/dump-9`) shows the line with a still mouth.
Not checked against the exe in Wine.

**Patch idea.**
None needed.

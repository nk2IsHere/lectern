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
543 of the 19,767 voiced lines of S1 and 79 of the 9,473 of S2 have no lip sync, most of them of speakers without a face.

**Patch idea.**
The mod Original Game Fixes gives this line and 132 others the shapes of a mouth (`mods/fixes/mouths.yml`), made from the
words and the loudness of the voice (`research/2026-12-29/mouths`).
On lines with lip sync, such a mouth opens and closes with the shipped one at a correlation of 0.59 in S1 and 0.49 in S2.
The mouth of the line of the same season that fits best by loudness reaches 0.30 and 0.29.

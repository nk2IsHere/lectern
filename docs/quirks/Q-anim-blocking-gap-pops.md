---
id: Q-anim-blocking-gap-pops
title: One-frame pops where a character's movers hand over within a few milliseconds
where: Ep103 adv_sorenGrinder move_passageway_1 (Jesse); Ep105 adv_skylandTown cs_skyCity_13 (Lukas), adv_skylandThroneRoomNight use_tree_1 (Milo); Ep201 adv_orderHallTreasureRoomNight201 cs_armorIntro_4 (Radar)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 cs_skyCity_13] [ORACLE2 ep201 Order Hall Treasure Room debug start, cs_armorIntro_4 sought into its hand-over] [LOCAL]
---

**Shipped behaviour.**
Lukas's blocking contribution is 0 for 4.1 ms between its end and his turn clip's start (6.43723–6.44136 s).
In that gap the dialog blocker under the cutscene (priority −500) puts him 56 m away, so a frame landing there shows him gone. Milo's case is the same with a 6 ms gap.
Most clips that follow each other fade over 0.1 ms at the same time, and a frame there mixes both with the pose below them. Radar turns about 14° for that frame.
In Ep103 Jesse holds the amulet through walk clips that change at 1.1, 2.1, 3.1, 4.1 and 5.1 s. The old clip reaches 0 at 5.0999975 s, the next one leaves 0 at 5.0999961 s, and his arm drops between them.

**Evidence.**
Exe harness stepped at 1.5 ms: Lukas is at the blocker's key at 6.4385 and 6.4400 s, and the exe frames at 6.439 and 6.449 s are drawn without him.
Minecraft2.exe with `cs_armorIntro_4` sought to 1.6665, 1.666586, 1.66662, 1.6667, 1.66672 and 1.70 s: Radar's yaw reads −54.18°, −55.68°, −64.76°, −69.87°, −61.59° and −53.85° (`data/evidence/jacknurm/oracle/c.log`).
Mixing rules in docs/formats/telltale/chore-mixing.md.

**Patch idea.**
Gaps of 4 to 6 ms stay as they are, and the authored keys could be fixed.
The port closes the seams under 1 ms (`model/clip_seams.dart`): a clip counts until the next clip of the agent with the same group filter has its whole weight.
The exe's frames have a measured length and seldom meet a seam. The port's frames of 1/60 s meet most of them, since authors set clips on whole frames, so the closed seam is what a player of the exe sees.
1,860 chores of S1 and 1,244 of S2 have such seams.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.

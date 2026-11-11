---
id: KD-ep201-crafting-placement-pose
title: At the crafting table Jesse's placing arm and the result preview's turn are a few frames off the exe's
where: S2 crafting (Ep201 CaveWonders' torch, BeaconTown's cake)
size: the arm's reach a few frames ahead or behind on the same chore frame; the preview's turn about 15 frames apart
added: 2026-11-11
evidence: [ORACLE2 Cave Wonders, look201 cw1, frames 4674 and 4689] [ORACLE2 ep201 BeaconTown free walk, look201 bt2]
---

**Difference.**
On the same frame of a slot's placement chore (`skM1_craftingBottom.chore` + 17 frames, `skM1_craftingMiddle.chore` + 7 frames) the port's arm stands lower in one and reaches further in the other than the exe's; both draw the arm with the item in hand.
The result preview beside the Create button turns at the exe's speed but reaches a face about 15 frames apart.

**Evidence.**
CaveWonders' debug start with the caves drive (`$MCSM_DATA/evidence/cw/drive/cw.json`) on both sides, the chores' starts 25 and 75 frames apart on both: `$MCSM_DATA/evidence/look201/sbs/arm_d44.png` (exe | the owner's dump 44 frame | port); the frames in `$MCSM_DATA/evidence/look201/oracle/cw1` and `port/cw1cap`.
BeaconTown's cake preview: `$MCSM_DATA/evidence/look201/sbs/cake_bt.png`.

**Status.**
Recorded; not chased.

---
id: Q-anim-blocking-gap-pops
title: One-frame pops where a character's movers hand over within a few milliseconds
where: Ep105 adv_skylandTown cs_skyCity_13 (Lukas), adv_skylandThroneRoomNight use_tree_1 (Milo); Ep201 adv_orderHallTreasureRoomNight201 cs_armorIntro_4 (Radar)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 cs_skyCity_13] [ORACLE2 ep201 Order Hall Treasure Room debug start, cs_armorIntro_4 sought into its hand-over]
---

**Shipped behaviour.**
Lukas's blocking contribution is 0 for 4.1 ms between its end and his turn clip's start (6.43723–6.44136 s).
In that gap the dialog blocker under the cutscene (priority −500) puts him 56 m away, so a frame landing there shows him gone.
Milo's case is the same with a 6 ms gap.
In Ep201's `cs_armorIntro_4` Radar's first `turnR90` fades 1 → 0 over 1.6665666–1.6666666 s and his second fades in over 1.6666666–1.6667666 s, gaps of 0.10002 ms, just over the 1e-4 s under which a key holds, so a frame there mixes his turns with the blocker under them and he turns about 14° for that frame (dump 24 of the 2026-11-17 playtest: 1717.67 s, chore time 1.66659).
At 90–120 fps a frame lands in such a gap about twice as often as at 60.

**Evidence.**
Exe harness stepped at 1.5 ms: Lukas is at the blocker's key at 6.4385 and 6.4400 s, and the exe frames at 6.439 and 6.449 s are drawn without him.
Minecraft2.exe with `cs_armorIntro_4` sought to 1.6665, 1.666586, 1.66662, 1.6667, 1.66672 and 1.70 s: Radar's yaw reads −54.18°, −55.68°, −64.76°, −69.87°, −61.59° and −53.85°, so the exe mixes the partial contributions inside the window too (`data/evidence/jacknurm/oracle/c.log`).
Mixing rules in docs/formats/telltale/chore-mixing.md.

**Patch idea.**
Bridge sub-frame contribution gaps between a blocking and the clip that follows it (hold the blocking's last value until the clip contributes), or fix the authored gaps.

---
id: Q-anim-blocking-gap-pops
title: One-frame pops where a character's blocking contribution is zero for a few milliseconds
where: Ep105 adv_skylandTown cs_skyCity_13 (Lukas) and adv_skylandThroneRoomNight use_tree_1 (Milo)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 cs_skyCity_13]
---

**Shipped behaviour.**
Lukas's blocking contribution is 0 for 4.1 ms between its end and his turn clip's start (6.43723–6.44136 s).
In that gap the dialog blocker under the cutscene (priority −500) puts him 56 m away, so a frame landing there shows him gone.
Milo's case is the same with a 6 ms gap.
At 90–120 fps a frame lands in such a gap about twice as often as at 60.

**Evidence.**
Exe harness stepped at 1.5 ms: Lukas is at the blocker's key at 6.4385 and 6.4400 s, and the exe frames at 6.439 and 6.449 s are drawn without him.
Mixing rules in docs/formats/telltale/chore-mixing.md.

**Patch idea.**
Bridge sub-frame contribution gaps between a blocking and the clip that follows it (hold the blocking's last value until the clip contributes), or fix the authored gaps.

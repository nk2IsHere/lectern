---
id: Q-ep201-prismarine-taunt-line-cut
title: Jesse's "Proud of how tall you are?" taunt is cut a second before its end
where: Ep201 adv_seaTempleInteriorCenter, env_seaTempleInterior_escape_cs_prismarineCombat_1 at 29.51–33.69 s (line 386064407)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape debug start, prismarineCombat_1: data/evidence/mix201/oracle/escape] [LOCAL env_seaTempleInterior_escape_cs_prismarineCombat_1.chore]
---

**Shipped behaviour.**
The line's chore resource is 4.183 s long and its contribution curve falls to 0 at 33.693 s, but the recording (`386064407.ogg`) runs 5.28 s.
The voice channel follows the curve, so the line goes silent with 1.1 s of it left, on "...how tall you–", and its subtitle closes at the same moment ([sound-runtime](../formats/telltale/sound-runtime.md) "The contribution curve trims a voice").

**Evidence.**
The exe starts the line's `Character 2D` channel at volume 1.0 and sets volume 0.0 125 frames (4.17 s) later, as the line ends (`escape/vm/mix201esc/events.jsonl`, frames 1193–1319); a zero volume with under 0.5 s left would have been dropped, so the exe's sound had more than that to play.
The port's line ends 4.18 s after its start in the owner's run (1543.17–1547.36 s) and its voice goes to 0 there.

**Patch idea.**
Extend the resource's block and curve to the recording's length.
The mod Original Game Fixes corrects it, by the rule for male lines in blocks of the female recordings.

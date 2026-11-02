---
id: Q-dialog-choice-cuts-overlapping-lines
title: A choice made during overlapping lines cuts both lines off
where: Choices during overlapping lines (e.g. Ep105 skylandTown cs_comeWithMe)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 cs_comeWithMe]
---

**Shipped behaviour.**
GameDialog.lua waits only for the subtitle that was current when the choice was made.
The exchange's next line overlaps it and becomes current, and the choice then cuts both lines, so many lines in a panicked scene are cut off.

**Evidence.**
Exe harness: Ivor's 4.75 s line stopped at 2.13 s when Milo's started.

**Patch idea.**
Let a choice wait until no line of the running exchange is playing (or until its current line ends).

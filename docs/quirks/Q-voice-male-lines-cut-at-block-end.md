---
id: Q-voice-male-lines-cut-at-block-end
title: Male Jesse lines longer than their female-timed chore blocks are muted and cut
where: Male Jesse lines in chore blocks timed to the female recordings (e.g. Ep102 templeHubDusk)
kind: faithful
added: 2026-10-23
evidence: [EXE 0x9e234b]
---

**Shipped behaviour.**
Where a male Jesse recording is longer than its chore block (e.g. Ep102 templeHubDusk "Who is that? Oh no… it's…", a 3.76 s recording in a 3.0 s block), the exe mutes the line at the block end and stops it at the chore end.
Only lines with less than 0.5 s left are spared (0x9e234b).

**Evidence.**
Exe harness: the voice's volume and stop at the block and chore ends; the spare rule traced at 0x9e234b.

**Patch idea.**
Let the male line finish: extend the block, or skip the block-end mute for voice.
The mod Original Game Fixes corrects it, by a rule for every line that its chore was timed to play whole (160 lines of both seasons, also of the female Jesse and of the Admin in Ep202).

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
The mod Original Game Fixes corrects it.
A choice waits for the lines that are heard as the player answers, and a line that would begin after that stays silent.
In Season One 107 of the 821 exchanges that play while a choice is open have such lines.
The answer comes at most 5.3 s later there than in the game, in the middle 0.3 s, and never after the end of a line that was heard.
A noise without words, such as a laugh, holds no answer.
The answer "...", a choice that interrupts and a choice whose time is up are as in the game.

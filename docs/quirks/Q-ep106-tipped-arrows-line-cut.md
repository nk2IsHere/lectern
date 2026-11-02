---
id: Q-ep106-tipped-arrows-line-cut
title: A choice made during Ivor's idle line cuts it and Lukas's overlapping line after one frame
where: Ep106 adv_creepyMansionInterior, the tipped-arrows round (env_creepyMansionInterior_cs_tippedArrows_6)
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_tippedArrows_6]
---

**Shipped behaviour.**
The choice "Seen them used like this?" is made during Ivor's "Using potions to make arrows... the possibilities are fascinating." (idle block 2.10–7.82 s).
GameDialog.lua waits only while that subtitle is current, so when Lukas's overlapping "Would you stop pointing that thing all over the place? You're making me nervous." starts at 6.97 s the choice goes through and both lines end the next frame.
Ivor's voice stops 0.49 s before its end (it rings out); Lukas's after 0.021 s, with one typed letter of his subtitle.
Same mechanism as [Q-dialog-choice-cuts-overlapping-lines](Q-dialog-choice-cuts-overlapping-lines.md).

**Evidence.**
Wine harness, the choice picked at idle 4.43 s: the exe's event stream shows the same two stops.

**Patch idea.**
As [Q-dialog-choice-cuts-overlapping-lines](Q-dialog-choice-cuts-overlapping-lines.md): let a choice wait until no line of the running exchange is playing, so an idle line that has started isn't cut after a frame.

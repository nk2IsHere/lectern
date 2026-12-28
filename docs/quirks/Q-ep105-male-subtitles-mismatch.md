---
id: Q-ep105-male-subtitles-mismatch
title: Male Jesse's Ep105 subtitles come from another script revision than the recordings
where: Male Jesse, Ep105 subtitles (JesseMale105_dlog landbs)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 SubtitleGetText]
---

**Shipped behaviour.**
693 Ep105 line texts in the male landbs come from another script revision and don't match the recordings, for every speaker.
Examples: "Bingo. Treasure ho, guys." over a recording of "Bingo"; "Poor dead bush." over "...Barely more than a bundle of sticks.".
Ep102 has 32 such lines.

**Evidence.**
Exe harness `SubtitleGetText`: the exe shows the mismatched texts.

**Patch idea.**
Show the base landb's text where the line's recording is the base one or says the base text.
The mod Original Game Fixes corrects it for the 281 lines with a recording whose words differ. For 11 lines the length of the recording follows the male text, which stays. The texts of choices stay too, as no recording says them.

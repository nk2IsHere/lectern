---
id: Q-input-struggle-prompt-fixed-at-start
title: A struggle's mash prompt is chosen once and ignores a later switch of input device
where: Struggle prompts (e.g. the Ep101 treehouse montage)
kind: faithful
added: 2026-10-24
evidence: [ORACLE ep101 treehouse montage struggle]
---

**Shipped behaviour.**
Struggle.lua picks the mash prompt (keyboard Q or pad A) once, when the struggle starts, from the input mode.
Switching to the pad mid-struggle keeps the Q prompt to the end.

**Evidence.**
Exe harness with a stand-in pad: the prompt stays Q after the switch; the logic is in the shipped Struggle.lua.

**Patch idea.**
Switch the prompt art when the input mode changes during a struggle or QTE.
The mod Original Game Fixes corrects it, for struggles and for the single prompts of quick time events in both seasons.
The finishing button of a struggle and Season Two's sequences of several prompts keep the device they began with.

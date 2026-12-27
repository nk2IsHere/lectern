---
id: Q-ep105-free-fall-clouds
title: Free-fall clouds show as cut-off strips, edge-on wedges and flat rectangles
where: Ep105 adv_newWorld, the free fall (cs_freeFalling_6, cs_freeFalling_8)
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 adv_newWorld cs_freeFalling_6]
---

**Shipped behaviour.**
The cloud layers (`obj_cloudsNewWorld*`) are one 13,156-triangle mesh of 2 m thick white block slabs with vertex alpha, scaled 1.4.
At the horizon they show as thin flat-ended strips.
Seen from just below they are a pale rectangle with an edge-on wedge behind Jesse; from above, big near-opaque flat rectangles over the land.

**Evidence.**
Wine oracle following the reported timeline: `env_newWorld_cs_freeFalling_6` at 9.326 s and `cs_freeFalling_8` at 2.267 s, with `lighting_newWorld_NightToDay` at 30.69/33.46 s against the port's 30.59/33.40.
Same camera eye to 1 mm, same cloud positions, sky and cloud pixels within 1–3 levels.
The exe waits for Isa's line before the choice takes effect; a choice made at once lands 6.4 s earlier in the 106 s night-to-day lighting chore and shows a navy sky instead of mauve.
Harness script: `private/oracle/harness/scripts/newworld-freefall.txt`.

**Patch idea.**
Done in Original Game Fixes: the clouds draw as soft mist with a thickness, from every side of the fall
([look](../areas/look.md) "Corrections of the original games").

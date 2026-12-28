---
id: Q-anim-exchange-pose-snap
title: Consecutive exchanges snap from one end pose to the next start pose with no blend
where: Ep105 adv_jungleFortressNight, use_Olivia_1 → use_Olivia_4 and the end of use_Axel_2
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 use_Olivia_1]
---

**Shipped behaviour.**
Consecutive exchanges snap from the end pose of one to the start pose of the next; nothing blends them.

**Evidence.**
Exe harness at 1/120 s: the exe draws `use_Olivia_1`'s last pose, holds it for the five frames between the chores, then draws `_4`'s different pose (arms down, mouth open).
`use_Axel_2` at its end (15.097 s) shows the same grin in the exe frame as in the port.

**Patch idea.**
A short crossfade between consecutive exchange chores when the poses differ.
The mod Original Game Fixes leaves it. An easing over 0.2 s was tried and showed wrong poses in the player.

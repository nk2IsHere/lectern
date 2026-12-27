---
id: Q-ep106-canyon-qte-offscreen-prompt
title: The canyon run's in-world QTE prompt sits cut off at the screen's right edge
where: Ep106 adv_creepyMansionSwampTile, action_triggerChore_takeOutZombieSingleRightCanyon_3
kind: faithful
added: 2026-10-30
evidence: [ORACLE ep106 freerun_tilingStageFour]
---

**Shipped behaviour.**
The prompt is a 3D key cap in the world (`ui_actionInWorld_b_icon`, Render Axis Scale 1.8, `QTE - UI Enable In-World`).
The trigger chore's Location Info attaches it to `trigger_chore_slashCanyonZombie08` with an absoluteNode offset of (1.48, 1.97, 0.85).
From the freerun camera it sits at the screen's right edge, cut off, so the key it asks for can't be read.

**Evidence.**
Wine oracle, Swamp Tile Action debug start with Jesse moved along the reported path through `tilingStageFour` (stage time 5.21 s).
The exe puts it at the same world position to 0.1 mm (136.1998, 1.9039, −310.9147) and draws the same cut-off white panel.

**Patch idea.**
Keep in-world prompts on screen: clamp the projected icon into the safe area, or fall back to the screen-space prompt when it would be off screen.
The mod Original Game Fixes corrects it.

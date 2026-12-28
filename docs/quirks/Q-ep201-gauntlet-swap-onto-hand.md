---
id: Q-ep201-gauntlet-swap-onto-hand
title: The Prismarine gauntlet hangs in the air as Jesse jerks his hand back, then appears on his raised hand
where: Ep201 adv_caveWonders, env_caveWonders_amb_takeTheGlove_1 at 8.5–8.62 s ("Ah-!")
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Cave Wonders debug start, takeTheGlove_1 frames 8516–8525: data/evidence/glovesnd/d1] [LOCAL env_caveWonders_amb_takeTheGlove_1.chore, skM1_action_jesseHasGauntletAttached.chore]
---

**Shipped behaviour.**
The gauntlet on Jesse's hand is two things: the prop `obj_gauntletPrismarine` and the mesh `skM1_jesse201_gauntletPrismarine` on Jesse.
The nested `skM1_action_jesseHasGauntletAttached.chore` (from 7.548 s, its Time curve 1.12 × faster) moves the prop onto Jesse's outstretched hand at its 1.067 s key, then Jesse's arm jerks back and up while the prop stays where his hand was.
At 8.611 s the chore hides the prop (`Runtime: Visible`) and shows the mesh (`Mesh skM1_jesse201_gauntletPrismarine - Visible`), so the gauntlet appears on the raised hand in one frame.
The prop hangs alone in the air for two frames at 30 fps (about 67 ms, about eight frames at 120 fps).

**Evidence.**
The exe's frames 8521–8524 (hand in the gauntlet, hand pulled back with the gauntlet in the air, hand raised, gauntlet on the hand) match the owner's frames 3423, 3427, 3433 and 3435 of the port (`data/evidence/glovesnd/d1/sbs_exe_main_glove.png`, `exe_strip_8516_8525.png`); the exe's prop positions per frame are in `d1/oracle2/vm/gsnd2/events.jsonl` (`gp` events).

**Patch idea.**
Hide the prop and show the mesh at the nested chore's 1.067 s key, the frame the prop lands on the hand.
The mod Original Game Fixes corrects it.

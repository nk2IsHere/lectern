---
id: Q-ui-reticle-empty-noun-box
title: The reticle's name box can show empty beside an in-world prompt
where: S2, the reticle (ui_reticle_textNoun) after a name was shown, when the pointer flickers across a target; Ep202 adv_beaconTownDamaged, the leap to Lukas's prompt on HorseLukas
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Beacon Town Damaged debug start, the leap's prompt held unanswered and the reticle put on HorseLukas] [LOCAL Reticle.lua, ui_reticle_expandDefaultHide.chore]
---

**Shipped behaviour.**
The reticle's name (`ui_reticle_textNoun`) has a backing mesh, `ui_reticle_nounBacking`, which `ui_reticle_expandDefaultShow` makes visible and `ui_reticle_expandDefaultHide` keys visible at its start and hidden at 0.15 s.
Hiding a name (`ui_reticle_textHide`) fades only its text (Text Alpha Multiply 0); the backing keeps the full Render Constant Alpha its show chore left.
When the pointer runs along a target's edge, Reticle.lua plays the hide and kills it a frame later, again and again, so the backing stays visible and the box shows with no text.
The leap's in-world prompt on HorseLukas names nothing (`Useable - Name` "horse" has no dialog text), so over it the box stays empty: a prompt "without a title".

**Evidence.**
The owner's Ep202 playtest, run 1 dump 4 (465.9 s): the name "Alcove" shown fully at 427 s, then three expandDefaultHide chores each killed after one frame at 465.6–465.9 s; the port draws the empty box beside the mouse icon.
In Minecraft2.exe at the prompt, with that history set (Render Constant Alpha 1, Text Alpha Multiply 0) and the hide played and killed a frame later, the backing is visible and the same empty box draws (`$MCSM_DATA/evidence/ep202t/oracle/d4kill`, `sbs/d4_exe_owner_main.png`); with the hide run out the exe draws the icon alone (`oracle/d4hov`), and a name shown by its chore draws over the box (`oracle/d4mesh`).

**Patch idea.**
Hide the backing with the text in `ui_reticle_textHide`, or key the backing hidden at the hide chore's start.
The mod Original Game Fixes corrects it.

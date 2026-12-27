---
id: Q-ep201-rival-town-peek-labels-stay
title: After the sneak-or-fight choice in Rival Town, the two options' labels stay up in the world
where: Ep201 adv_rivalTown, env_rivalTown.dlog cs_petraChoice, from the choice to the scene's end
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Rival Town debug start, Dialog_Run cs_petraChoice, the fight option: research/2026-11-17/peek/peek_labels.txt, data/evidence/coordinator-1117] [LOCAL flows/env_rivalTown.flow.json nodes 213, 217; env_rivalTown_cs_petraChoice_16.chore]
---

**Shipped behaviour.**
The peek's two options carry labels in the world, "We sneak in" over the left gate and its counterpart over the right (`ui_peek_megaChoiceSneak`, `ui_peek_megaChoiceFight`, each with a legend child).
A Logic node of `cs_petraChoice` shows them when the peek opens.
What should hide them names other agents: the dialog's first Logic node and the cutscene chores after the choice (`env_rivalTown_cs_petraChoice_16` and `_17`, `Runtime: Visible` keyed false at 2.4 s) act on `ui_peek_megaChoiceOne` and `ui_peek_megaChoiceTwo`, which Rival Town does not have.
So the labels stay visible behind the cutscene until the scene closes, small in the distance between the characters.

**Evidence.**
In Minecraft2.exe neither `ui_peek_megaChoiceOne` nor `Two` exists in Rival Town; the Sneak and Fight labels and a legend read `Runtime: Visible` false at the scene's start, true in the peek, and still true 1, 4, 6 and 8 s after the fight option is taken, with the peek's scene closed and the cutscene's dialog running.
The port shows and keeps them the same way (the owner's frame at 563.6 s, five seconds after the choice, run 20261117-224834 dump 9).

**Patch idea.**
Hide the four label agents when the peek closes.
The mod Original Game Fixes corrects it.

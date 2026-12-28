---
id: Q-ep201-nurm-folded-hand
title: Nurm's hand shows through his folded arms in the close shot of the powerful artifact talk
where: Ep201 adv_seaTempleInteriorCenter, env_seaTempleInterior_center_cs_powerfulArtifact_1 about 18.1–18.5 s (Nurm's line before Jack reads the runes)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Center, the cs_powerfulArtifact node run]
---

**Shipped behaviour.**
The chore's camera frames Nurm close from below, and his villager mesh's hand block sits half out of the front of his folded sleeves, a skin-coloured square at the bottom of the arms.

**Evidence.**
Minecraft2.exe from the debug start, the dialog node run with `Dialog_Run("env_seaTempleInterior_center.dlog", "cs_powerfulArtifact")` at 1/30 s: at 18.333 s the scene camera stands at (23.840, 27.368, −304.821), the owner's camera of dump 7, and the hand block shows in the same place (`data/evidence/ui201b/oracle/d7/f000697.png`).
The port's replay of the owner's route draws the same shot and block (`data/evidence/ui201b/sbs/d7_nurm_hand.png`, exe | the owner's dump | the replay).
The chore played on its own from the debug start frames a lamp at that time instead: its camera follows the dialog's blocking, which only the node run sets.

**Patch idea.**
Move the hand block of Nurm's folded-arms mesh back inside the sleeves, or nudge the camera's keys for this shot.
The mod Original Game Fixes leaves it. It is the form of the mesh, not a key of the scene.

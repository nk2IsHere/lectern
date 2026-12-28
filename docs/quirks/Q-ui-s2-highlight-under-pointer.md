---
id: Q-ui-s2-highlight-under-pointer
title: S2's buttons and reticle verbs light up only under the pointer
where: Ep201 BeaconTown, the statue's free build (its Exit button after "No, I want to change it.") and Wink's "Give bone"
kind: faithful
added: 2026-11-11
evidence: [ORACLE2 ep201 BeaconTown statue free build] [LOCAL Reticle.lua, ui_reticle_iconDeselect.chore]
---

**Shipped behaviour.**
After the exit choice's "No, I want to change it." the tutorial asks for the Exit button, which stays plain: nothing highlights it but the pointer over it.
A reticle verb is drawn deselected (grey text on a dark box, `ui_reticle_iconDeselect.chore`) until the reticle itself is over the verb's box (Reticle.lua's UpdateSelectedVerb picks `AgentAtLogicalScreenPos` at the reticle), so a lone "Give bone" next to the target is grey until reached.

**Evidence.**
The exe's frame after "No" (`$MCSM_DATA/evidence/ui201/oracle/build`, f780) shows the plain check button, as the owner's dump 14 does (`evidence/ui201/sbs/item5b_exit_button_exe_main.png`); the verb rule is the game's Lua, run unchanged.

**Patch idea.**
Pulse the Exit button while its tutorial shows; highlight a lone reticle verb.
The mod Original Game Fixes corrects it: the Exit button swells while its tutorial shows, and a single verb of Season Two is lit from the start.

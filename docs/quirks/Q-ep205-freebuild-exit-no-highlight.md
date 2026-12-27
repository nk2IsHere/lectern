---
id: Q-ep205-freebuild-exit-no-highlight
title: The free build's exit button shows no highlight under the mouse or when clicked
where: Ep205 adv_terminalControlCenter, the control grid's free build (ui_freeBuild_backOutButton)
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Terminal Control Center debug start, the first free build: the mouse moved onto the exit button, then pressed there]
---

**Shipped behaviour.**
The free build's exit button (`ui_freeBuild_exitButton.prop`, a `ui_button.prop` with Select and Deselect chores) keeps its look while the cursor is over it and when it is clicked; only the cursor changes.
Build.lua's rollover handlers (`Build_OnRollOn`, `Build_OnRollOff`) play the select and deselect chores only for the inventory scene's buttons, and a click on the exit button calls `Build_OnComplete`, which runs the completion dialog and plays no chore of the button.

**Evidence.**
The exe's frames with the pointer moved onto the button (the harness's `pointer` command; `CursorGetAgent()` answers `ui_freeBuild_backOutButton` from 11404) and pressed at 11441–11445: the button's pixels change only by the cursor, and the click's chores are `ui_inventory_deselect`, `ui_inventory_hide` and `env_terminalControlCenter_cs_exit451_2`, the port's (`$MCSM_DATA/evidence/ep205g/sbs/d17_exitbutton_exe_owner.png`, the exe's frames and events in `$MCSM_DATA/evidence/ep205g/oracle/h17`, `research/2026-11-22/ep205g/keys_hover.txt`).

**Patch idea.**
A mod could add the button to the inventory scene's buttons so the rollover chores play.
The mod Original Game Fixes corrects it: the button grows under the pointer, in every free build of Season Two.

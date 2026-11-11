---
id: KD-ep201-legend-button-frame
title: The settings screens' "Previous Menu" legend button draws without its frame
where: S2 pause menu, Settings and its sub-screens (Ep201)
size: one small mesh missing, the label and icon drawn
added: 2026-11-11
evidence: [ORACLE2 ep201 BeaconTown free walk, the pause menu's Settings]
---

**Difference.**
The exe draws `ui_legendButton`'s grey frame behind "Previous Menu"; the port draws the label and its icon only.
The frame is a skinned mesh that `ui_legendButton_scale.chore` sizes through its bones, and the agent (`LegendButtonBack`, made by `Menu_Add` at run time) gets no skeleton pose in the port (the frame builder warns `no skeleton pose`), so its batch collapses.

**Evidence.**
`$MCSM_DATA/evidence/ui201/sbs/item1_settings_controls_exe_fix.png` (exe | fix); `s2_route_plan.dart` over `evidence/ui201/probe/r10_settings.jsonl` at 483.4 s lists the draw and the warning.

**Status.**
Open: run-time agents made from a prop with a skinned mesh need the mesh's skeleton for their pose.

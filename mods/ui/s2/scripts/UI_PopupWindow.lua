-- S2's popup windows (UI_Confirm, UI_Notify) drawn by the player's widgets in S2's look. The shipped UI_PopupWindow.lua
-- has run before this file and keeps every rule: ui_popupWindow stays loaded and hidden. The screen "menu" mirrors each
-- scene agent by agent (packages/mcsm_ui, menu_screen.dart). The cursor's clicks and the keys reach the hidden buttons
-- as before.
local PrismUI = ...

PrismUI.Replace("ui_popupWindow.scene")
PrismUI.Open("menu")
PrismUI.Bind("menu", "ui_popupWindow", "", "mirror", "ui_popupWindow.scene")

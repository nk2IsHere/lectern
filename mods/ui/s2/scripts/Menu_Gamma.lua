-- S2's brightness popup drawn by the player's widgets in S2's look. The shipped Menu_Gamma.lua has run before this file
-- and keeps every rule: ui_popupGamma stays loaded and hidden. The screen "menu" mirrors each scene agent by agent
-- (packages/mcsm_ui, menu_screen.dart). The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_popupGamma.scene")
PrismUI.Open("menu")
PrismUI.Bind("menu", "ui_popupGamma", "", "mirror", "ui_popupGamma.scene")

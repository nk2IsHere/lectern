-- S1's rewind popup drawn by the player's widgets in S2's look. The shipped Menu_Rewind.lua has run before this file
-- and keeps every rule: ui_popupRewind stays loaded and hidden. The screen "menu" mirrors each scene agent by agent
-- (packages/mcsm_ui, menu_screen.dart). The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_popupRewind.scene")
PrismUI.Open("menu")
PrismUI.Set("menu", "scene", "season", "s1")
PrismUI.Bind("menu", "ui_popupRewind", "", "mirror", "ui_popupRewind.scene")

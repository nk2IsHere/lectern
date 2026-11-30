-- S1's splash popups drawn by the player's widgets in S2's look. The shipped UI_Splash.lua has run before this file and
-- keeps every rule: ui_popupSplash stays loaded and hidden. The screen "menu" mirrors each scene agent by agent
-- (packages/mcsm_ui, menu_screen.dart). The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_popupSplash.scene")
PrismUI.Replace("ui_popupSplashBig.scene")
PrismUI.Open("menu")
PrismUI.Set("menu", "scene", "season", "s1")
PrismUI.Bind("menu", "ui_popupSplash", "", "mirror", "ui_popupSplash.scene")

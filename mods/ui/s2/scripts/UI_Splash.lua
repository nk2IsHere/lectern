-- S2's splash popups drawn by the player's widgets in S2's look. The shipped UI_Splash.lua has run before this file and
-- keeps every rule: its popup clones its buttons from ui_popupSplashButton into ui_popupSplash, which stays loaded and
-- hidden with the template. The screen "menu" mirrors each scene agent by agent (packages/mcsm_ui, menu_screen.dart).
-- The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_popupSplash.scene")
PrismUI.Replace("ui_popupSplashBig.scene")
PrismUI.Replace("ui_popupSplashButton.scene")
PrismUI.Replace("ui_popupSplashButtonBig.scene")
PrismUI.Open("menu")
PrismUI.Bind("menu", "ui_popupSplash", "", "mirror", "ui_popupSplash.scene")

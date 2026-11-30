-- S1's popups (UI_Confirm, UI_Notify) drawn by the player's widgets in S2's look. The shipped UI_Popup.lua has run
-- before this file and keeps every rule: a popup's menu clones its buttons from ui_popupButton into ui_popup, which
-- stays loaded and hidden. The screen "menu" mirrors each scene agent by agent (packages/mcsm_ui, menu_screen.dart).
-- The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_popup.scene")
PrismUI.Replace("ui_popupBig.scene")
PrismUI.Replace("ui_popupButton.scene")
PrismUI.Replace("ui_popupButtonBig.scene")
PrismUI.Open("menu")
PrismUI.Set("menu", "scene", "season", "s1")
PrismUI.Bind("menu", "ui_popup", "", "mirror", "ui_popup.scene")

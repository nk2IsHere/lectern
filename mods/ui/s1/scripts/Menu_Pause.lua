-- S1's pause menu and the settings it opens, drawn by the player's widgets in S2's look. The shipped Menu_Pause.lua and
-- Menu_Options.lua have run before this file and keep every rule: their menus clone the widgets of the template scenes
-- (ui_listButton, ui_listToggle, ui_listSlider, ui_header, ui_tooltipDisplay) into ui_menuPause, and these scenes stay
-- loaded and hidden. The screen "menu" mirrors each scene agent by agent (packages/mcsm_ui, menu_screen.dart). The
-- cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_menuPause.scene")
PrismUI.Replace("ui_listButton.scene")
PrismUI.Replace("ui_listButtonBig.scene")
PrismUI.Replace("ui_listToggle.scene")
PrismUI.Replace("ui_listToggleBig.scene")
PrismUI.Replace("ui_listSlider.scene")
PrismUI.Replace("ui_listSliderBig.scene")
PrismUI.Replace("ui_header.scene")
PrismUI.Replace("ui_headerBig.scene")
PrismUI.Replace("ui_tooltipDisplay.scene")
PrismUI.Replace("ui_bgMusic_menuPause.scene")
PrismUI.Open("menu")
PrismUI.Set("menu", "scene", "season", "s1")
PrismUI.Bind("menu", "ui_menuPause", "", "mirror", "ui_menuPause.scene")

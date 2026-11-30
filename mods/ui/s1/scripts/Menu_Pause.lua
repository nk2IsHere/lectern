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

-- The settings' tabs (the screen's tab bar, Q and E, a pad's shoulder buttons) switch pages by the game's own commands:
-- the value of a "tab" input lists the globals to call in order, the page's way back and then the tab's button command,
-- such as "Options_ExitSettings|Menu_Gameplay". A way back that opens the game's confirm popup ends the switch there.
-- Only the menus' globals run.
local find, sub = string.find, string.sub
local function OnMenuInput(item, action, value)
  if action ~= "tab" or type(value) ~= "string" then
    return
  end
  local at = 1
  while at <= #value do
    local stop = find(value, "|", at, true)
    local name = sub(value, at, (stop or #value + 1) - 1)
    if not (find(name, "^Menu_") or name == "Options_ExitSettings") then
      return
    end
    local f = rawget(_G, name)
    if type(f) ~= "function" then
      return
    end
    f()
    local popup = rawget(_G, "Options_PopupShowing")
    if popup and popup() then
      return
    end
    if not stop then
      return
    end
    at = stop + 1
  end
end
PrismUI.OnInput("menu", OnMenuInput)

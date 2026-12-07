-- S2's pause menu and the settings it opens, drawn by the player's widgets in S2's look. The shipped Menu_Pause.lua and
-- Menu_Options.lua have run before this file and keep every rule: their menus clone the widgets of the template scenes
-- (ui_listButton, ui_listToggle, ui_listSlider) into ui_menuPause, and these scenes stay loaded and hidden. The screen
-- "menu" mirrors each scene agent by agent (packages/mcsm_ui, menu_screen.dart). The cursor's clicks and the keys reach
-- the hidden buttons as before.
local PrismUI = ...

PrismUI.Replace("ui_menuPause.scene")
PrismUI.Replace("ui_listButton.scene")
PrismUI.Replace("ui_listButtonBig.scene")
PrismUI.Replace("ui_listToggle.scene")
PrismUI.Replace("ui_listToggleBig.scene")
PrismUI.Replace("ui_listSlider.scene")
PrismUI.Replace("ui_listSliderBig.scene")
PrismUI.Open("menu")
PrismUI.Bind("menu", "ui_menuPause", "", "mirror", "ui_menuPause.scene")

-- The inputs that the game's active input maps bind to the press of the selected button, to the way back and to the
-- step of a value. The hint line shows only these. S1's maps bind no key to the press and S2's bind Enter and Space
-- [LOCAL WidgetInputHandler.imap, UI.imap, WidgetInputHandler.lua, UI_Legend.lua].
PrismUI.Bind("menu", "inputs", "press", "inputs",
  "WidgetInputHandler_OnEnter|WidgetInputHandler_OnA|WidgetInputHandler_OnMouseLUp")
PrismUI.Bind("menu", "inputs", "back", "inputs", "WidgetInputHandler_OnEscape|WidgetInputHandler_OnB|UI_OnButtonMenu")
PrismUI.Bind("menu", "inputs", "sides", "inputs",
  "WidgetInputHandler_OnKeyLeft|WidgetInputHandler_OnKeyRight|WidgetInputHandler_OnLeft|WidgetInputHandler_OnRight")

-- The settings' tabs (the screen's tab bar, Q and E, a pad's shoulder buttons) switch pages by the game's own commands:
-- the value of a "tab" input lists the globals to call in order, the page's way back and then the tab's button command,
-- such as "Options_ExitSettings|Menu_Gameplay". A way back that opens the game's confirm popup ends the switch there.
-- Only the menus' globals run.
local find, sub = string.find, string.sub

-- A "step" input moves a slider of the page a step, as the game's left and right keys do: its value is the slider's
-- agent and the direction, such as "ui_menuSettingsAudioDisplay_resolution:-1". The screen draws a slider whose value
-- is no number, such as Resolution, as a box with arrows whose clicks send it.
local function StepSlider(value)
  local colon = find(value, ":", 1, true)
  if not colon then
    return
  end
  local name = sub(value, 1, colon - 1)
  local step = tonumber(sub(value, colon + 1))
  if not step or not find(name, "^ui_menu") or not AgentExists(name) then
    return
  end
  local widget = AgentFind(name).widget
  if widget and widget.Increment then
    widget:Increment(step * (widget.incrementStep or 1))
  end
end

local function OnMenuInput(item, action, value)
  if type(value) ~= "string" then
    return
  end
  if action == "step" then
    StepSlider(value)
    return
  end
  if action ~= "tab" then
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

-- Escape goes back one page of the pause menu, as a pad's B does. On a page of Settings it runs the B command of the
-- page's legend, Options_ExitSettings or Menu_Pop. On a popup of the pause menu, such as Main Menu, it closes the
-- popup with no command, as Cancel does on these popups. The popup of unsaved settings ignores Escape as in the game.
-- Its Cancel button is Restore, which drops the changes. The pause list keeps the game's rule and closes the menu. The
-- exe closes the whole pause menu on Escape from every page and ignores it on a popup [LOCAL S2 Menu_Pause.lua
-- Menu_InputOverride, UI.lua UI_OnButtonMenu, DialogBox.lua]. Going back one page is the owner's choice. A pad's
-- Start keeps the exe's rule.

-- The input code of Escape [LOCAL S2 UI.imap, WidgetInputHandler.imap].
local kEscape = 27

local function PageLegend(menu)
  for _, widget in ipairs(menu.widgets or {}) do
    if type(widget.commands) == "table" and widget.legendSequence then
      return widget
    end
  end
end

-- Returns true when Escape went back a page or must do nothing, false when the game's rule applies.
local function EscapeBack()
  local menu = Menu_GetCurrentMenu()
  if not menu or not menu.agent or AgentGetName(menu.agent) == "ui_menuPause" then
    return false
  end
  if Menu_StackMemberLocked() then
    return true
  end
  local legend = PageLegend(menu)
  if not legend or not legend.commands.faceButtonRight then
    return false
  end
  legend:OnB()
  return true
end

local GameInputOverride = Menu_InputOverride
function Menu_InputOverride(button, event)
  if event and event.code == kEscape and EscapeBack() then
    return
  end
  GameInputOverride(button, event)
end

-- The popups of the pause menu are the game's dialog box. Its input map binds no Escape and the game's
-- UI_OnButtonMenu ignores Escape while a dialog box shows. In the pause menu the game's UI_OnButtonMenu only turns its
-- own input map off and on [LOCAL S2 UI.lua]. A map turned off during its own handler ends the walk of the event over
-- the maps (formats/telltale/engine-api/input.md, "Dispatch"). After a popup WidgetInputHandler's map comes after the
-- UI map and the first Escape would not reach Menu_InputOverride. Escape skips that handler in the pause menu.
local GameOnButtonMenu = UI_OnButtonMenu
if type(GameOnButtonMenu) == "function" then
  function UI_OnButtonMenu(event)
    if event and event.code == kEscape and AgentExists("ui_menuPause") then
      if DialogBox_IsActive() and not Options_PopupShowing() then
        InputMapperDeactivate("DialogBox")
        DialogBox_Dismiss()
      end
      if DialogBox_IsActive() or Game_GetMode() == eModeMenu then
        return
      end
    end
    GameOnButtonMenu(event)
  end
end

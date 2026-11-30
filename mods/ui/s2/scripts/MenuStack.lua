-- S2's pause menu drawn by the player's widgets. The shipped MenuStack.lua has run before this file and keeps every
-- rule: Menu_Pause builds its menu with Menu_Add into the ui_menuPause scene, which stays loaded and hidden, and the
-- cursor's clicks and the keys reach its hidden buttons as before. This file wraps Menu_Insert, which every Menu_Add
-- goes through: after the shipped one made a widget of the pause menu, the screen "pause" binds the widget's agent
-- and, for a list button, its button and label clones as item w<n>, in the order the menu adds them. The wrapper makes
-- no Lua object.
local PrismUI = ...

local kScreen = "pause"
local kMenuAgent = "ui_menuPause"

PrismUI.Replace("ui_menuPause.scene")
PrismUI.Open(kScreen)
PrismUI.Bind(kScreen, "ui_menuPause_background", "", "agent", "ui_menuPause_background")
PrismUI.Bind(kScreen, "ui_menuPause_fillForeground", "", "agent", "ui_menuPause_fillForeground")
PrismUI.Bind(kScreen, "ui_legendButton_backBig", "", "agent", "ui_legendButton_backBig")

local shippedInsert = Menu_Insert
local mMenu
local mCount = 0

function Menu_Insert(menu, constructor, name, ...)
  local widget = shippedInsert(menu, constructor, name, ...)
  if widget and widget.agent and menu.agent and AgentGetName(menu.agent) == kMenuAgent then
    if menu ~= mMenu then
      mMenu = menu
      mCount = 0
    end
    mCount = mCount + 1
    local item = "w" .. mCount
    local agent = AgentGetName(widget.agent)
    local kind = "other"
    if constructor == ListButton then
      kind = "button"
    elseif constructor == Header then
      kind = "header"
    elseif constructor == Legend then
      kind = "legend"
    end
    PrismUI.Set(kScreen, item, "kind", kind)
    PrismUI.Bind(kScreen, item, "", "agent", agent)
    PrismUI.Bind(kScreen, item .. "_button", "", "agent", agent .. "_button")
    PrismUI.Bind(kScreen, item .. "_label", "", "agent", agent .. "_label")
    PrismUI.Set(kScreen, "menu", "count", mCount)
  end
  return widget
end

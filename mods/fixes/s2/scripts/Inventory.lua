-- A new item in the inventory shows for its 5 seconds. The inventory hides itself with each choice and each scene, and
-- the game shows it again only after another item, also when the player had no time to read it
-- (Q-ui-s2-inventory-timeout).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local agent, timeOut, icon = "logic_inventory", "Inventory - Time Out", "ui_inventory_icon"

-- True from the time at which the inventory was hidden before its time was over.
local cut = false
-- True for the ticks in which the inventory is without its time limit, which is the game's own way to show it again.
local opening = false

local show, hide = Inventory_Show, Inventory_Hide

local function isOpen()
  local i = 1
  while AgentExists(icon .. i) do
    if not AgentIsHidden(icon .. i) then
      return true
    end
    i = i + 1
  end
  return false
end

local note = guard(function()
  if AgentExists(agent) and AgentGetProperty(agent, timeOut) and isOpen() then
    cut = true
  end
end)

_G.Inventory_Hide = function(...)
  note()
  return hide(...)
end

local shown = 0 -- the calls of Inventory_Show, for the tick below
_G.Inventory_Show = function(...)
  shown = shown + 1
  return show(...)
end

Mod.EveryTick(function()
  if opening then
    opening = false
    Inventory_EnableTimeOut(true)
  elseif cut and shown > 0 and Game_IsPlayMode() then
    cut = false
    if AgentGetProperty(agent, timeOut) then
      opening = true
      Inventory_EnableTimeOut(false)
    end
  end
  shown = 0
end)

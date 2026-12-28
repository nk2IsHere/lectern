-- The option Jesse's Tools. The inventory of Beacon Town shows the diamond pickaxe and the diamond sword that Jesse
-- carries there. Nothing uses the two items. The crafting table and the free build get an inventory without them, as each
-- item of it can be placed there.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local logic, label = "logic_inventory", "ui_inventory_text"
local tools = {
  ["Inventory - Diamond Pickaxe"] = { texture = "ui_icon_pickaxeDiamond", text = "Diamond Pickaxe" },
  -- The icon of the fights. The season has no other one of this sword.
  ["Inventory - Diamond Sword"] = { texture = "ui_combat_weaponIcon_swordDiamond", text = "Diamond Sword" },
}
local order = { "Inventory - Diamond Pickaxe", "Inventory - Diamond Sword" }

local held, opening, full = false, false, false

-- The inventory has ten icons, and the things that Jesse finds come first.
Callback_OnInventoryRefresh:Add(guard(function(items)
  if #items > 10 then
    full = true
  elseif #items <= 10 - #order then
    full = false
  end
end))

local hold = guard(function(on)
  if held == on then return end
  held = on
  for _, key in ipairs(order) do
    if on then
      local props = AgentGetRuntimeProperties(logic)
      if not PropertyExists(AgentGetProperties(logic), key) then PropertyCreate(props, key, "int", 0) end
      if not Inventory_GetItemFromName(key) then Inventory_InitItem(key, tools[key].texture, tools[key].text) end
      -- A save that was made with the option on has the items already.
      if not Inventory_HasItem(key) then Inventory_AddItem(key, 1) end
    elseif Inventory_HasItem(key) then
      Inventory_RemoveItem(key, 1)
    end
  end
end)

-- The episode has no lines for the two names, and an agent without a line shows its own text.
local onLabel = guard(function(_, node)
  local tool = tools[node]
  local props = AgentGetRuntimeProperties(label)
  if tool then
    PropertySet(props, kText, tool.text)
  elseif PropertyExists(props, kText) then
    PropertyRemove(props, kText)
  end
end)

local enter = Crafting_Enter
_G.Crafting_Enter = function(...)
  opening = true
  hold(false)
  return enter(...)
end

local labelled = false
Mod.EveryTick(function()
  if not (AgentExists(logic) and AgentExists(label) and AgentExists("adv_beaconTown.scene")) then return end
  if not labelled then
    labelled = true
    PropertyAddKeyCallback(AgentGetRuntimeProperties(label), kTextNode, onLabel)
  end
  if Game_ModeIsOnStack(eModeFreeBuild) or Game_ModeIsOnStack(eModeCrafting) then
    opening = false
    hold(false)
    return
  end
  if opening then return end
  if full or not Mod.Option("jesse_tools") then
    hold(false)
  elseif Game_IsPlayMode() then
    hold(true)
  end
end)

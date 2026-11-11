"""bt_craft.py: BeaconTown's crafting drive (mcsm_game input/drive_script.dart;
the exe's through research/2026-11-04/s2g1/drive_lua.py) on stdout: from the
free walk's debug start, the cake's items into the inventory, the table made
selectable as env_beaconTown.dlog's logic node makes it and its
use_craftingTable node run, the pumpkin pie's egg laid alone, then the pie,
then the table cleared and the cake laid, so its result preview shows.
LK_P logs each step."""
import json
LOG = 'LK_P = function(s) if rawget(_G, "H") then H.emit({type = "lk", s = s}) else print(s) end end '
LAY = ('LK_LAY = function(recipe, only) ThreadStart(function() '
       'local rows = {{"BottomLeft", "Bottom", "BottomRight"}, {"MiddleLeft", "Middle", "MiddleRight"}, {"TopLeft", "Top", "TopRight"}} '
       'for r = 1, 3 do for c = 1, 3 do local want = recipe[r] and recipe[r][c] local slot = AgentFind("obj_logicalCrafting" .. rows[r][c]) '
       'if want and (not only or only == want) and slot and not Crafting_IsSlotFilled(r, c) then for n = 1, 16 do local b = AgentFind("ui_inventory_icon" .. n) '
       'local item = b and Inventory_GetItemFromButton(b) if item and (item.propValue or 0) > 0 and string.lower(item.key) == "inventory - " .. string.lower(want) then '
       'LK_P("LAY " .. want .. " " .. rows[r][c] .. " " .. GetFrameNumber()) '
       'Crafting_CursorSelect(nil, b) Crafting_CursorSelect(slot, nil) Yield() Crafting_CursorSelect(nil, nil) WaitForNextFrame() while Crafting_IsPlayingPlacementChore() do WaitForNextFrame() end break end end end end end '
       'LK_DONE = GetFrameNumber() LK_P("LAID " .. LK_DONE) end) end ')
ITEMS = ('for _, n in ipairs({"Egg", "Pumpkin", "Sugar", "Sugar", "Sugar", "Wheat", "Wheat", "Wheat", "Milk", "Milk", "Milk", "Egg"}) do Inventory_AddItem("Inventory - " .. n, 1) end ')
steps = [
  {"at": 'Game_GetMode() ~= nil and Game_GetMode().name == "Navigate" and ScriptManagerGetCurrentScriptName() == "BeaconTown.lua" and rawget(_G, "recipe_cake") ~= nil',
   "do": LOG + LAY + ITEMS + 'LK_P("ITEMS " .. GetFrameNumber()) AgentSetProperty("obj_logicalCraftingParent", "Game Selectable", true) LK_P("VIS " .. tostring(DlgIsObjVisible(Game_GetSceneDialog(), "use_craftingTable"))) ThreadStart(function() Dialog_Run(Game_GetSceneDialog(), "use_craftingTable") end)'},
  {"at": 'Game_GetMode() == eModeCrafting', "do": 'LK_C = GetFrameNumber() LK_DONE = nil LK_P("CRAFT " .. LK_C)'},
  {"at": 'GetFrameNumber() >= LK_C + 60', "do": 'LK_DONE = nil LK_LAY(recipe_pumpkinPie, "egg")'},
  {"at": 'LK_DONE ~= nil and GetFrameNumber() >= LK_DONE + 60', "do": 'LK_DONE = nil LK_LAY(recipe_pumpkinPie)'},
  {"at": 'LK_DONE ~= nil and GetFrameNumber() >= LK_DONE + 60', "do": 'LK_P("CLEAR " .. GetFrameNumber()) ThreadStart(function() Crafting_ClearTable(true) LK_CL = GetFrameNumber() end)'},
  {"at": 'rawget(_G, "LK_CL") ~= nil and GetFrameNumber() >= LK_CL + 60', "do": 'LK_DONE = nil LK_LAY(recipe_cake)'},
  {"at": 'LK_DONE ~= nil and GetFrameNumber() >= LK_DONE + 150', "do": 'LK_P("END " .. GetFrameNumber() .. " built " .. tostring(Crafting_IsItemBuilt(recipe_cake)))'},
]
print(json.dumps(steps, indent=1))

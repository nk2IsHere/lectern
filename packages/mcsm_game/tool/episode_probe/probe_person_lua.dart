part of 'probe_run.dart';

// The Lua --person reads the game with (probe_person.dart).

/// What a person sees each frame: the mode, a peek's state, the reticle's
/// dots (useable agents), the selected agent and its verbs, and whether
/// Jesse is pathing; fields split by `|`.
const _personLua = r'''
local m = Game_GetMode() if m == nil then return "" end
local u = {}
for _, a in ipairs(ReticleSelection_GetUseables() or {}) do
  if a.dot and a.dot.valid then u[#u + 1] = AgentGetName(a) end
end
local d = {}
if m == eModePeek then
  for _, k in ipairs({"Up", "Down", "Left", "Right"}) do
    if AgentGetProperty("logic_peek", "Peek - Chore " .. k) then d[#d + 1] = k end
  end
end
local sel = Reticle_GetSelectedAgent()
local v = {}
if sel then
  for _, x in ipairs(ReticleVerbs_GetAvailableVerbs() or {}) do
    v[#v + 1] = string.gsub(tostring(x.Text), "[|,~]", " ") .. "~" .. tostring(x.Direction)
  end
end
local play = (Game_IsPlayMode() or (rawget(_G, "eModeStation") ~= nil and m == eModeStation))
  and not m.bDisablesReticle
return m.name .. "|" .. tostring(m == eModePeek and Peek_IsTransitioning())
  .. "|" .. tostring(m == eModePeek and Peek_IsPeeking())
  .. "|" .. table.concat(d, ",") .. "|" .. table.concat(u, ",")
  .. "|" .. (sel and AgentGetName(sel) or "") .. "|" .. tostring(Reticle_IsPointerHidden())
  .. "|" .. table.concat(v, ",") .. "|" .. tostring(play)
  .. "|" .. tostring(Navigate_IsPathing())
  .. "|" .. tostring(m == eModePeek and AgentGetProperty("logic_peek", "Peek - Selected Dialog") or "")
''';

/// The enabled dialog triggers of the game scene with their box centres'
/// world positions (`name=x,y,z;…`), and its useable agents not hidden
/// with theirs (`@name=x,y,z`): where a person walks to look for more.
const _personTriggersLua = r'''
local out = {}
for _, a in ipairs(SceneGetAgents(Game_GetScene()) or {}) do
  local n = AgentGetName(a)
  if a.mProps["Trigger Enabled"] and string.find(n, "^trigger_dialog") then
    local sp = AgentGetSceneProperties(a)
    local mn, mx = sp["Extents Min"], sp["Extents Max"]
    local c = AgentGetWorldPos(a)
    if mn and mx then
      c = AgentLocalToWorld(a, Vector((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, (mn.z + mx.z) / 2))
    end
    out[#out + 1] = string.format("%s=%.3f,%.3f,%.3f", n, c.x, c.y, c.z)
  elseif a.mProps["Game Selectable"] and not AgentIsHidden(a) and a ~= Game_GetPlayer()
      and Game_GetUseNodeName and Game_GetUseNodeName(a) then
    local c = AgentGetWorldPos(a)
    out[#out + 1] = string.format("@%s=%.3f,%.3f,%.3f", n, c.x, c.y, c.z)
  end
end
return table.concat(out, ";")
''';

/// A crafting table's next mouse step (Crafting.lua, eModeCrafting): the
/// shown recipe (as craftLua finds it) against the grid and the held item
/// (Crafting.lua's upvalue mHeldItem): `slot=<agent>` to place the held
/// item, `icon=<agent>` to pick the next needed item up, `confirm` when
/// the item is built, else "".
const _personCraftLua = r'''
if Game_GetMode() ~= eModeCrafting or not debug then return "" end
local function up(f, name)
  local i = 1
  while true do
    local n, v = debug.getupvalue(f, i)
    if not n then return nil end
    if n == name then return v end
    i = i + 1
  end
end
local recipes
local i = 1
while true do
  local n, v = debug.getupvalue(Crafting_AddRecipe, i)
  if not n then break end
  if type(v) == "table" and type(v[1]) == "table" and v[1].recipe then recipes = v end
  i = i + 1
end
if not recipes then return "" end
local recipe = recipes[1].recipe
for _, r in ipairs(recipes) do
  if not r.bHideRecipe then recipe = r.recipe break end
end
local rows = {{"BottomLeft", "Bottom", "BottomRight"}, {"MiddleLeft", "Middle", "MiddleRight"}, {"TopLeft", "Top", "TopRight"}}
local held = up(Crafting_CursorSelect, "mHeldItem")
-- In hand: Crafting.lua keeps mHeldItem {} when empty (GetHasItem: a key);
-- the inventory shows the held stack as 0 meanwhile.
local hk = held and held.key and string.lower(held.key)
local need
for r = 1, 3 do
  for c = 1, 3 do
    local want = recipe[r] and recipe[r][c]
    if want and not Crafting_IsSlotFilled(r, c) then
      if hk and string.match(hk, string.lower(want)) then
        return "slot=obj_logicalCrafting" .. rows[r][c]
      end
      need = need or want
    end
  end
end
if need and not hk then
  for n = 1, 16 do
    local b = AgentFind("ui_inventory_icon" .. n)
    local item = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b)
    if item and (item.propValue or 0) > 0 and string.match(string.lower(item.key), string.lower(need)) then
      return "icon=ui_inventory_icon" .. n
    end
  end
end
if not need and Crafting_IsItemBuilt(recipe)
    and not (rawget(_G, "Crafting_IsPlayingPlacementChore") and Crafting_IsPlayingPlacementChore())
    and not AgentIsHidden("ui_crafting_confirmButton") then
  return "confirm=ui_crafting_confirmButton"
end
return ""
''';

/// A free build's next mouse step (Build.lua, eModeFreeBuild), read from
/// the build (its "Free Build - Completed Data" design, its blocks and the
/// item in hand, Build.lua's upvalues): `remove=x,y` (a wrong block's top,
/// right-clicked), `icon=<agent>` (the next needed item's inventory button),
/// `place=x,y` (a placed neighbour's face next to the next missing block,
/// pointed at, then clicked), `done=<agent>` (the done button) once the
/// design stands, or when the inventory can't make it after one block was
/// placed and removed to show it can be. MCSM_PB keeps which neighbour
/// face each missing block was tried on and the demonstration's step.
const _personBuildLua = r'''
if not (eModeFreeBuild and Game_ModeIsOnStack(eModeFreeBuild)) or not debug then return "" end
local function up(f, name)
  local i = 1
  while true do
    local n, v = debug.getupvalue(f, i)
    if not n then return nil end
    if n == name then return v end
    i = i + 1
  end
end
local onSelect = up(Build_OnSelect, "OnSelect")
local build = up(Build_OnCursorMove, "mBuildAgent")
if not build or not onSelect then return "" end
local held = up(onSelect, "mInventoryItem")
local hk = held and held.key
MCSM_PB = MCSM_PB or {tries = {}, demo = 0}
local done = "done=ui_freeBuild_backOutButton"
local cam = SceneGetCamera(AgentGetScene(build))
local function at(world)
  local p = CameraGetScreenPosFromWorldPos(cam, world)
  return string.format("%.5f,%.5f", p.x, p.y)
end
local function icon(key)
  for n = 1, 16 do
    local b = AgentFind("ui_inventory_icon" .. n)
    local it = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b)
    if it and it.key == key and ((it.propValue or 0) > 0 or key == "Inventory - Remove Block") then
      return "icon=ui_inventory_icon" .. n
    end
  end
end
local data = ContainerToTable(PropertyGet(build.mProps, "Free Build - Completed Data")) or {}
local want, need = {}, {}
for _, e in ipairs(data) do
  local b = PropertyGet(e, "Block")
  local item = b and PropertyGet(b, "Item") or ""
  local c = b and PropertyGet(b, "Coordinate")
  if c and item ~= "" then
    want[c.x .. "," .. c.y .. "," .. c.z] = item
    need[item] = (need[item] or 0) + 1
  end
end
local blocks = {}
for _, ch in ipairs(AgentGetChildren(build) or {}) do
  if ch.coord and AgentGetProperty(ch, "Game Selectable") then
    blocks[ch.coord.x .. "," .. ch.coord.y .. "," .. ch.coord.z] = ch
  end
end
local have = {}
for k in pairs(need) do
  local it = Inventory_GetItemFromName(k)
  have[k] = it and it.propValue or 0
end
for k, b in pairs(blocks) do
  local key = b.inventoryItem and b.inventoryItem.key
  if key and want[k] == key and have[key] then have[key] = have[key] + 1 end
end
local can = next(want) ~= nil
for k, n in pairs(need) do
  if (have[k] or 0) < n then can = false end
end
if not can then
  -- No design the inventory makes: one block placed and removed, then done.
  local d = MCSM_PB.demo
  if d >= 4 then return done end
  local ground
  for k, b in pairs(blocks) do
    if b.coord.y == 0 and b.coord.x == 1 and b.coord.z == 1 then ground = b end
  end
  for k, b in pairs(blocks) do ground = ground or (b.coord.y == 0 and b) or nil end
  if not ground then return done end
  local top = blocks[ground.coord.x .. ",1," .. ground.coord.z]
  if d == 0 or d == 1 then
    if top then MCSM_PB.demo = 2 return "" end
    if not hk or hk == "Inventory - Remove Block" then
      for n = 1, 16 do
        local b = AgentFind("ui_inventory_icon" .. n)
        local it = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b)
        if it and it.key ~= "Inventory - Remove Block" and (it.propValue or 0) > 0 then
          return "icon=ui_inventory_icon" .. n
        end
      end
      return done
    end
    MCSM_PB.demo = d + 1
    return "place=" .. at(AgentGetWorldPos(ground) + Vector(0, 0.45, 0))
  end
  if top then
    MCSM_PB.demo = 3
    return "remove=" .. at(AgentGetWorldPos(top) + Vector(0, 0.45, 0))
  end
  MCSM_PB.demo = 4
  return ""
end
for k, b in pairs(blocks) do
  local key = b.inventoryItem and b.inventoryItem.key
  if b.coord.y > 0 and key ~= want[k] then
    return "remove=" .. at(AgentGetWorldPos(b) + Vector(0, 0.45, 0))
  end
end
local dirs = {{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}}
local cp = AgentGetWorldPos(cam)
local best, bd
for k in pairs(want) do
  if not blocks[k] then
    local x, y, z = string.match(k, "([^,]+),([^,]+),([^,]+)")
    local base = blocks[x .. "," .. (tonumber(y) - 1) .. "," .. z]
    local d = base and VectorDistance(AgentGetWorldPos(base), cp) or 0
    if not bd or d > bd then best, bd = k, d end
  end
end
if not best then return done end
if hk ~= want[best] then return icon(want[best]) or done end
local x, y, z = string.match(best, "([^,]+),([^,]+),([^,]+)")
x, y, z = tonumber(x), tonumber(y), tonumber(z)
local n = 0
for _, d in ipairs(dirs) do
  local nb = blocks[(x + d[1]) .. "," .. (y + d[2]) .. "," .. (z + d[3])]
  if nb then
    n = n + 1
    if n > (MCSM_PB.tries[best] or 0) then
      MCSM_PB.tries[best] = n
      return "place=" .. at(AgentGetWorldPos(nb) + Vector(-d[1] * 0.45, -d[2] * 0.45, -d[3] * 0.45))
    end
  end
end
MCSM_PB.tries[best] = 0
return ""
''';

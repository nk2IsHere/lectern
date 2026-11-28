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
const _personCraftLua =
    r'''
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
'''
    '$pickRecipeLua'
    r'''local rows = {{"BottomLeft", "Bottom", "BottomRight"}, {"MiddleLeft", "Middle", "MiddleRight"}, {"TopLeft", "Top", "TopRight"}}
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
-- Nothing to make with what the inventory holds: back out by the table's
-- button, as a player goes off for the missing items (Ep205's heist).
if need and not hk and not canMake and AgentExists("ui_crafting_backOutButton")
    and not AgentIsHidden("ui_crafting_backOutButton") then
  return "back=ui_crafting_backOutButton"
end
if not need and Crafting_IsItemBuilt(recipe)
    and not (rawget(_G, "Crafting_IsPlayingPlacementChore") and Crafting_IsPlayingPlacementChore())
    and not AgentIsHidden("ui_crafting_confirmButton") then
  return "confirm=ui_crafting_confirmButton"
end
return ""
''';

/// True when the pointer is on what the last [_personBuildLua] step aimed
/// at, as Build.lua sees it. For a place, the preview block of
/// Build_OnCursorMove is at the missing block's coordinate. For a remove,
/// the block under the cursor (Build_OnRemove's CursorGetAgent) is the
/// wrong one. A step that aimed at nothing in particular gives true.
const _personBuildAimLua = r'''
local aim = MCSM_PB and MCSM_PB.aim
if not aim or not debug then return "true" end
local i, build = 1, nil
while true do
  local n, v = debug.getupvalue(Build_OnCursorMove, i)
  if not n then break end
  if n == "mBuildAgent" then build = v end
  i = i + 1
end
if aim.place then
  local pv = build and build.previewBlock
  local c = pv and not AgentIsHidden(pv) and pv.coord
  return tostring(c ~= nil and c ~= false and (c.x .. "," .. c.y .. "," .. c.z) == aim.place)
end
local a = CursorGetAgent()
return tostring(a ~= nil and AgentGetName(a) == aim.remove)
''';

/// A free build's next mouse step (Build.lua, eModeFreeBuild), read from
/// the build (its "Free Build - Completed Data" design, its blocks and the
/// item in hand, Build.lua's upvalues): `remove=x,y` (a wrong block's top,
/// right-clicked), `icon=<agent>` (the next needed item's inventory button),
/// `place=x,y` (a placed neighbour's face next to the next missing block,
/// pointed at, then clicked), `done=<agent>` (the done button) once the
/// design stands, or when the inventory can't make it after one block was
/// placed and removed to show it can be, or when a round over the missing
/// blocks placed none (each tried on its every face, then left to the next
/// round) after the camera has been turned for more (`orbit=<direction>`,
/// a peek direction's key). MCSM_PB keeps which neighbour face each missing
/// block was tried on, the blocks a round left, the camera's turns, the
/// step's aim and the demonstration's step.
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
MCSM_PB.aim = nil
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
-- A design to match: its wrong blocks removed first by right clicks (each
-- gives its item back), as a person clears what does not belong.
if next(want) ~= nil and (MCSM_PB.removes or 0) < 40 then
  for k, b in pairs(blocks) do
    local key = b.inventoryItem and b.inventoryItem.key
    if b.coord.y > 0 and key ~= want[k] then
      MCSM_PB.removes, MCSM_PB.cleared = (MCSM_PB.removes or 0) + 1, true
      MCSM_PB.aim = {remove = AgentGetName(b)}
      return "remove=" .. at(AgentGetWorldPos(b) + Vector(0, 0.45, 0))
    end
  end
end
if not can then
  if MCSM_PB.cleared then return done end
  -- No design the inventory makes: one block placed and removed, then done
  -- (a block freed first when nothing is in hand).
  local d = MCSM_PB.demo
  if d >= 4 then return done end
  local function nearest(test)
    local best, bd, bk
    for k, b in pairs(blocks) do
      if test(b.coord) then
        local q = CameraGetScreenPosFromWorldPos(cam, AgentGetWorldPos(b))
        local dd = math.abs(q.x - 0.5) + math.abs(q.y - 0.5)
        if not bd or dd < bd or (dd == bd and k < bk) then best, bd, bk = b, dd, k end
      end
    end
    return best, bk
  end
  local function open(c) return not blocks[c.x .. "," .. (c.y + 1) .. "," .. c.z] end
  if d == 0 or d == 1 then
    -- Placed (the hand may be empty now): the next step removes it.
    if MCSM_PB.places and MCSM_PB.slot and blocks[MCSM_PB.slot] then
      MCSM_PB.demo, MCSM_PB.placed = 2, MCSM_PB.slot
      return ""
    end
    if not hk or hk == "Inventory - Remove Block" then
      for n = 1, 16 do
        local b = AgentFind("ui_inventory_icon" .. n)
        local it = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b)
        if it and it.key ~= "Inventory - Remove Block" and (it.propValue or 0) > 0 then
          return "icon=ui_inventory_icon" .. n
        end
      end
      -- Nothing in hand to place: a placed block (above the ground)
      -- removed by a right click gives its item back; then done if still none.
      if MCSM_PB.freed then return done end
      local rb, rk = nearest(function(c) return c.y > 0 and open(c) end)
      if not rb then return done end
      MCSM_PB.freed, MCSM_PB.slot = true, rk
      return "remove=" .. at(AgentGetWorldPos(rb) + Vector(0, 0.45, 0))
    end
    -- The slot to fill: the freed one, or the room above the column top
    -- nearest the screen's centre.
    if not MCSM_PB.slot then
      local dims = AgentGetProperty(build, "Free Build - Dimensions")
      local base = nearest(function(c) return c.y + 1 <= dims.y and open(c) end)
      if not base then return done end
      MCSM_PB.slot = base.coord.x .. "," .. (base.coord.y + 1) .. "," .. base.coord.z
    end
    local slot = MCSM_PB.slot
    if blocks[slot] then
      MCSM_PB.demo, MCSM_PB.placed = 2, slot
      return ""
    end
    -- A face next to the slot, each in turn (one can hide another).
    MCSM_PB.demo = 1
    MCSM_PB.places = (MCSM_PB.places or 0) + 1
    if MCSM_PB.places > 10 then MCSM_PB.demo = 4 return done end
    local x, y, z = string.match(slot, "([^,]+),([^,]+),([^,]+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    local faces = {}
    for _, dd in ipairs({{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}}) do
      local nb = blocks[(x + dd[1]) .. "," .. (y + dd[2]) .. "," .. (z + dd[3])]
      if nb then faces[#faces + 1] = AgentGetWorldPos(nb) + Vector(-dd[1] * 0.45, -dd[2] * 0.45, -dd[3] * 0.45) end
    end
    if #faces == 0 then MCSM_PB.demo = 4 return done end
    return "place=" .. at(faces[(MCSM_PB.places - 1) % #faces + 1])
  end
  local top = MCSM_PB.placed and blocks[MCSM_PB.placed]
  if d == 2 and top then
    MCSM_PB.demo = 3
    return "remove=" .. at(AgentGetWorldPos(top) + Vector(0, 0.45, 0))
  end
  -- Placed and removed (or the place did not take): done.
  MCSM_PB.demo = 4
  return ""
end
local dirs = {{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}, {0, 1, 0}}
local cp = AgentGetWorldPos(cam)
-- A missing block whose every face was tried waits for the next round, so
-- one the camera can't reach (its faces hidden by others) doesn't hold up
-- the rest.
MCSM_PB.exhausted = MCSM_PB.exhausted or {}
local best, bd
for k in pairs(want) do
  if not blocks[k] and not MCSM_PB.exhausted[k] then
    local x, y, z = string.match(k, "([^,]+),([^,]+),([^,]+)")
    local base = blocks[x .. "," .. (tonumber(y) - 1) .. "," .. z]
    local d = base and VectorDistance(AgentGetWorldPos(base), cp) or 0
    if not bd or d > bd then best, bd = k, d end
  end
end
if not best then
  -- A round again while the last one placed a block; else the design stands
  -- as far as a person gets it, and the build is done.
  local placed = 0
  for _ in pairs(blocks) do placed = placed + 1 end
  if next(MCSM_PB.exhausted) ~= nil and (MCSM_PB.round or -1) < placed then
    MCSM_PB.round, MCSM_PB.exhausted = placed, {}
    return ""
  end
  -- A round that placed none: the camera turned by OrbitCam.lua's keys, as
  -- a person turns the build to see the hidden faces. The turn stops at the
  -- scene's limits (Ep201's statue a little past two quarter turns either
  -- way), so it goes right, then back left past the start, then up and
  -- down.
  local turns = {"Right", "Right", "Left", "Left", "Left", "Left", "Up", "Down"}
  local k = (MCSM_PB.orbits or 0) + 1
  if next(MCSM_PB.exhausted) ~= nil and turns[k] then
    MCSM_PB.orbits = k
    MCSM_PB.round, MCSM_PB.exhausted, MCSM_PB.tries = nil, {}, {}
    return "orbit=" .. turns[k]
  end
  return done
end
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
      -- Only a face turned to the camera and not behind another block: the
      -- cursor's ray enters a block by a face it sees (CursorGetPointOnAgent),
      -- and a back face's point still picks the block by its front.
      local w = AgentGetWorldPos(nb) + Vector(-d[1] * 0.45, -d[2] * 0.45, -d[3] * 0.45)
      local e = cp - w
      local seen = -d[1] * e.x - d[2] * e.y - d[3] * e.z > 0
      local q = seen and CameraGetScreenPosFromWorldPos(cam, w)
      local a = q and AgentAtLogicalScreenPos(q, true)
      if a and AgentGetName(a) == AgentGetName(nb) then
        MCSM_PB.aim = {place = best}
        return "place=" .. at(w)
      end
    end
  end
end
MCSM_PB.tries[best] = 0
MCSM_PB.exhausted[best] = true
return ""
''';

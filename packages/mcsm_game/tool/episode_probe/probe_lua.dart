/// The free-run steering key: "A", "D" or "" (none). Active while a QTE
/// agent of the game scene moves the player through Chase_Move. The enabled
/// triggers named "*fail*" within 12 m ahead (in the camera's frame, Jesse
/// running away from it) block their x span plus a margin; the target is
/// the free x nearest Jesse's. A moves Jesse along −x when Jesse is at
/// negative camera z (Chase.lua's update flips the stick when z > 0).
const steerLua = r'''
local scene = Game_GetScene and Game_GetScene()
local p = Game_GetPlayer and Game_GetPlayer()
if not scene or not p or not Game_ModeIsOnStack(eModeQTE) then return "" end
local active = false
for _, a in ipairs(SceneGetAgents(scene)) do
  if a.mProps["QTE - Player Movement Enabled"]
      and a.mProps["QTE - Player Movement Script"] == "Chase_Move" then
    active = true
    break
  end
end
if not active then return "" end
local cam = AgentGetCamera(p)
if not cam then return "" end
local pp = AgentWorldToLocal(cam, AgentGetWorldPos(p))
local fwd = pp.z > 0 and 1 or -1
local margin = 0.6
local spans = {}
for _, a in ipairs(SceneGetAgents(scene)) do
  local name = string.lower(AgentGetName(a))
  if string.find(name, "fail") and a.mProps["Trigger Enabled"] then
    local sp = AgentGetSceneProperties(a)
    local mn, mx = sp["Extents Min"], sp["Extents Max"]
    if mn and mx then
      local x0, x1, z0, z1 = 1e9, -1e9, 1e9, -1e9
      for _, cx in ipairs({mn.x, mx.x}) do
        for _, cy in ipairs({mn.y, mx.y}) do
          for _, cz in ipairs({mn.z, mx.z}) do
            local w = AgentLocalToWorld(a, Vector(cx, cy, cz))
            local c = AgentWorldToLocal(cam, w)
            x0 = math.min(x0, c.x) x1 = math.max(x1, c.x)
            z0 = math.min(z0, c.z) z1 = math.max(z1, c.z)
          end
        end
      end
      local near = math.min((z0 - pp.z) * fwd, (z1 - pp.z) * fwd)
      local far = math.max((z0 - pp.z) * fwd, (z1 - pp.z) * fwd)
      if far > -0.3 and near < 12 then
        table.insert(spans, {x0 - margin, x1 + margin})
      end
    end
  end
end
local function blocked(x)
  for _, s in ipairs(spans) do
    if x > s[1] and x < s[2] then return true end
  end
  return false
end
if not blocked(pp.x) then return "" end
local best, bestd
for _, s in ipairs(spans) do
  for _, x in ipairs({s[1] - 0.05, s[2] + 0.05}) do
    if not blocked(x) then
      local d = math.abs(x - pp.x)
      if not bestd or d < bestd then best, bestd = x, d end
    end
  end
end
if not best then return "" end
local dx = best - pp.x
-- A: camera x falls when Jesse is at negative z, rises at positive z.
local aSign = pp.z > 0 and 1 or -1
if (dx > 0) == (aSign > 0) then return "A" end
return "D"
''';

/// Sets `recipe` to the crafting table's recipe to make, from `recipes`
/// (Crafting_AddRecipe's upvalue).
const pickRecipeLua = r'''
-- The recipe to make: the first shown one (S2 hides the others' cards:
-- Ep202's Ride C shows only the pickaxe) whose missing items the inventory
-- holds and whose item it does not hold yet (Ep205's heist shows seven:
-- paper, sugar, the fireworks), else the first shown one.
local function count(name)
  local k, n = string.lower(name), 0
  for i = 1, 16 do
    local b = AgentFind("ui_inventory_icon" .. i)
    local item = b and Inventory_GetItemFromButton(b)
    if item and item.key and (item.propValue or 0) > 0
        and string.match(string.lower(item.key), k) then
      n = n + item.propValue
    end
  end
  return n
end
local function makeable(rc)
  local need = {}
  for r = 1, 3 do
    for c = 1, 3 do
      local want = rc[r] and rc[r][c]
      if want and not Crafting_IsSlotFilled(r, c) then need[want] = (need[want] or 0) + 1 end
    end
  end
  for w, n in pairs(need) do
    if count(w) < n then return false end
  end
  return true
end
-- Once an item is in hand or on the grid the recipe stays the one it was
-- picked for: the hand's stack leaves the inventory's count, and a filled
-- slot would count toward another recipe's item.
local busy = false
for r = 1, 3 do
  for c = 1, 3 do
    if Crafting_IsSlotFilled(r, c) then busy = true end
  end
end
local u = 1
while true do
  local n, v = debug.getupvalue(Crafting_CursorSelect, u)
  if not n then break end
  if n == "mHeldItem" and type(v) == "table" and v.key then busy = true end
  u = u + 1
end
local recipe = busy and MCSM_CRAFT or nil
for _, r in ipairs(recipes) do
  if not r.bHideRecipe and not recipe then
    local owned = r.title and count("^" .. string.gsub(string.lower(r.title), "%-", "%%-") .. "$") > 0
    if not owned and makeable(r.recipe) then recipe = r.recipe end
  end
end
local canMake = recipe ~= nil
MCSM_CRAFT = recipe
if not recipe then
  recipe = recipes[1].recipe
  for _, r in ipairs(recipes) do
    if not r.bHideRecipe then recipe = r.recipe break end
  end
end
''';

/// Lays out the recipe to make ([pickRecipeLua]): returns what it placed,
/// "back out" when it left a table that can make nothing, or "" when not
/// crafting. The recipe list is a local of Crafting.lua (an
/// upvalue of Crafting_AddRecipe: the table whose entries have `recipe`).
const craftLua =
    r'''
if Game_GetMode() ~= eModeCrafting or not debug then return "" end
local recipes
local i = 1
while true do
  local n, v = debug.getupvalue(Crafting_AddRecipe, i)
  if not n then break end
  if type(v) == "table" and type(v[1]) == "table" and v[1].recipe then
    recipes = v
  end
  i = i + 1
end
if not recipes then return "" end
'''
    '$pickRecipeLua'
    r'''-- Nothing the inventory makes: out by the table's back-out button, as its
-- click does in Crafting.lua (S2), as a player goes off for the missing
-- items (Ep205's heist laid sugar cane for ever).
if not canMake and not busy and AgentExists("ui_crafting_backOutButton")
    and not AgentIsHidden("ui_crafting_backOutButton") then
  ThreadStart(function()
    Crafting_LeaveSlotSelection()
    Crafting_ClearTable()
    Crafting_Exit()
  end)
  return "back out"
end
local prefixes = {
  {"BottomLeft", "Bottom", "BottomRight"},
  {"MiddleLeft", "Middle", "MiddleRight"},
  {"TopLeft", "Top", "TopRight"}
}
local placed = {}
ThreadStart(function()
  for r = 1, 3 do
    for c = 1, 3 do
      local want = recipe[r] and recipe[r][c]
      local slot = AgentFind("obj_logicalCrafting" .. prefixes[r][c])
      if want and slot and not Crafting_IsSlotFilled(r, c) then
        for n = 1, 16 do
          local b = AgentFind("ui_inventory_icon" .. n)
          local item = b and Inventory_GetItemFromButton(b)
          if item and (item.propValue or 0) > 0
              and string.match(string.lower(item.key), string.lower(want)) then
            Crafting_CursorSelect(nil, b)
            Crafting_CursorSelect(slot, nil)
            Yield()
            Crafting_CursorSelect(nil, nil)
            break
          end
        end
      end
    end
  end
  -- S2's table makes the item on its confirm button (Crafting_CheckRecipe)
  -- once the placements have played.
  if rawget(_G, "Crafting_IsPlayingPlacementChore") then
    local n = 0
    while Crafting_IsPlayingPlacementChore() and n < 300 do
      WaitForNextFrame()
      n = n + 1
    end
    if Crafting_IsItemBuilt(recipe) then Crafting_CheckRecipe() end
  end
end)
for r = 1, 3 do
  for c = 1, 3 do
    if recipe[r] and recipe[r][c] then table.insert(placed, recipe[r][c]) end
  end
end
return table.concat(placed, ",")
''';

/// S2's free build laid out to its design ("Free Build - Completed Data"),
/// as a mouse player does it through Build.lua: a wrong block aimed at with
/// the remove tool and clicked, then, when the inventory holds every item
/// the design needs, each missing one's item picked from the inventory and a
/// face next to its place aimed at (Build_OnCursorMove puts the preview
/// there) and clicked (Build_OnSelect); MCSM_DB ends `done`, `skip` (items
/// short) or `fail: …`.
const designBuildLua = r'''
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
if not build or not onSelect then MCSM_DB = "fail: no build" return end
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
if next(want) == nil then MCSM_DB = "skip" return end
local blocks = {}
for _, ch in ipairs(AgentGetChildren(build) or {}) do
  if ch.coord and AgentGetProperty(ch, "Game Selectable") then
    blocks[ch.coord.x .. "," .. ch.coord.y .. "," .. ch.coord.z] = ch
  end
end
local cam = SceneGetCamera(AgentGetScene(build))
local tried = {}
local function aim(world)
  local p = CameraGetScreenPosFromWorldPos(cam, world)
  CursorSetPos(Vector(p.x, p.y, 0))
  WaitForNextFrame()
  local a = CursorGetAgent()
  table.insert(tried, string.format("%.2f,%.2f:%s", p.x, p.y, tostring(a and AgentGetName(a))))
end
local function pick(key)
  for n = 1, 16 do
    local b = AgentFind("ui_inventory_icon" .. n)
    local it = b and Inventory_GetItemFromButton(b)
    if it and it.key == key then
      b:Select(true)
      WaitForNextFrame()
      return true
    end
  end
  return false
end
MCSM_DB = "running"
local function body()
  -- Wrong blocks first: the remove tool, the highest first, each aimed at
  -- on a face turned to the camera that the cursor finds it by (one under
  -- another block waits for a later pass; Ep205's control center has one
  -- under the block above it).
  local function reach(b)
    local cp = AgentGetWorldPos(cam)
    for _, f in ipairs({{0, 1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}}) do
      local w = AgentGetWorldPos(b) + Vector(f[1] * 0.45, f[2] * 0.45, f[3] * 0.45)
      local e = cp - w
      if f[1] * e.x + f[2] * e.y + f[3] * e.z > 0 then
        aim(w)
        if CursorGetAgent() == b then return true end
      end
    end
    return false
  end
  local removed = true
  while removed do
    removed = false
    local wrong = {}
    for k, b in pairs(blocks) do
      local key = b.inventoryItem and b.inventoryItem.key
      if b.coord.y > 0 and key ~= want[k] then wrong[#wrong + 1] = k end
    end
    table.sort(wrong, function(a, c) return blocks[a].coord.y > blocks[c].coord.y end)
    for _, k in ipairs(wrong) do
      local b = blocks[k]
      if not pick("Inventory - Remove Block") then MCSM_DB = "fail: no remove tool" return end
      if reach(b) then
        Build_OnCursorMove()
        onSelect({})
        blocks[k] = nil
        removed = true
        WaitForNextFrame()
        WaitForNextFrame()
      end
    end
    if not removed and #wrong > 0 then MCSM_DB = "fail: aim at " .. wrong[1] return end
  end
  -- Then each missing block, when the inventory holds them all (else the
  -- items are got first: Ride A's trade with Petra wants the eleven lime
  -- clay the wrong blocks give back): the face of a placed neighbour that
  -- faces it.
  local have = {}
  for k, n in pairs(need) do
    local it = Inventory_GetItemFromName(k)
    have[k] = it and it.propValue or 0
  end
  for k, b in pairs(blocks) do
    local key = b.inventoryItem and b.inventoryItem.key
    if key and want[k] == key and have[key] then have[key] = have[key] + 1 end
  end
  for k, n in pairs(need) do
    if (have[k] or 0) < n then
      MCSM_DB = "skip"
      MCSM_DB_WHY = k .. " " .. tostring(have[k]) .. "/" .. n
      return
    end
  end
  local dirs = {{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}}
  -- Far blocks first, as a player fills the back before the front: a near
  -- block would hide the faces the far ones are placed on.
  local cp = AgentGetWorldPos(cam)
  local order = {}
  for k, item in pairs(want) do
    if not blocks[k] then
      local x, y, z = string.match(k, "([^,]+),([^,]+),([^,]+)")
      local base = blocks[x .. "," .. (tonumber(y) - 1) .. "," .. z]
      local d = base and VectorDistance(AgentGetWorldPos(base), cp) or 0
      table.insert(order, {k = k, d = d})
    end
  end
  table.sort(order, function(a, b) return a.d > b.d end)
  for _, o in ipairs(order) do
    local k, item = o.k, want[o.k]
    if not blocks[k] then
      if not pick(item) then MCSM_DB = "fail: no " .. item return end
      local x, y, z = string.match(k, "([^,]+),([^,]+),([^,]+)")
      x, y, z = tonumber(x), tonumber(y), tonumber(z)
      local placed = false
      for _, d in ipairs(dirs) do
        local nb = blocks[(x + d[1]) .. "," .. (y + d[2]) .. "," .. (z + d[3])]
        if nb then
          local wp, lp = AgentGetWorldPos(nb), AgentGetPos(nb)
          table.insert(tried, string.format("%s w=%.2f,%.2f,%.2f l=%.2f,%.2f,%.2f", AgentGetName(nb), wp.x, wp.y, wp.z, lp.x, lp.y, lp.z))
          aim(AgentGetWorldPos(nb) + Vector(-d[1] * 0.45, -d[2] * 0.45, -d[3] * 0.45))
          Build_OnCursorMove()
          local pv = build.previewBlock
          if pv and not AgentIsHidden(pv) and pv.coord and pv.coord.x == x and pv.coord.y == y and pv.coord.z == z then
            onSelect({})
            WaitForNextFrame()
            WaitForNextFrame()
            for _, ch in ipairs(AgentGetChildren(build) or {}) do
              if ch.coord and ch.coord.x == x and ch.coord.y == y and ch.coord.z == z and AgentGetProperty(ch, "Game Selectable") then
                blocks[k] = ch
              end
            end
            placed = blocks[k] ~= nil
            if placed then break end
          end
        end
      end
      if not placed then
        local cp = AgentGetWorldPos(cam)
        local bp = AgentGetWorldPos(build)
        MCSM_DB = "fail: place " .. k .. " cam=" .. tostring(AgentGetName(cam))
          .. string.format(" %.1f,%.1f,%.1f build=%.2f,%.2f,%.2f ", cp.x, cp.y, cp.z, bp.x, bp.y, bp.z)
          .. table.concat(tried, " ")
        return
      end
      tried = {}
    end
  end
  MCSM_DB = "done"
end
ThreadStart(body)
''';

/// "true" when an enemy's projectile a sword swing hits back is active
/// within 3 m of the player (WeaponMelee.lua's CheckHitEnemyProjectile:
/// `bIsActive`, "Projectile - Can Be Hit", in its hurt box).
const deflectLua = r'''
local j = Game_GetPlayer()
if not j or not Combat_GetAllCharacters then return "false" end
local jp = AgentGetWorldPos(j)
for _, c in ipairs(Combat_GetAllCharacters() or {}) do
  if c ~= j and type(c) == "table" and c.weaponInventory then
    for _, w in ipairs(c.weaponInventory) do
      for _, p in ipairs(w.hittableProjectiles or {}) do
        if p.bIsActive and p.mProps and p.mProps["Projectile - Can Be Hit"]
            and VectorDistance(jp, AgentGetWorldPos(p)) < 3.0 then
          return "true"
        end
      end
    end
  end
end
return "false"
''';

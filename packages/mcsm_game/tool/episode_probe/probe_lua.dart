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

/// Lays out Crafting.lua's first open recipe: returns what it placed, or ""
/// when not crafting. The recipe list is a local of Crafting.lua (an
/// upvalue of Crafting_AddRecipe: the table whose entries have `recipe`).
const craftLua = r'''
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
-- The recipe the table shows (S2 hides the others' cards: Ep202's Ride C
-- shows only the pickaxe), else the first.
local recipe = recipes[1].recipe
for _, r in ipairs(recipes) do
  if not r.bHideRecipe then
    recipe = r.recipe
    break
  end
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

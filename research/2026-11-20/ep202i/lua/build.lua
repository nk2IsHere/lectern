local build = AgentFind(MCSM_BUILD or "freeBuild_wonderlandRideAStatue")
if not build then return "no build" end
MCSM_BP = MCSM_BP or {phase = 0}
local cam = SceneGetCamera(AgentGetScene(build))
local inv = {} local item, rem
for i = 1, 16 do local b = AgentFind("ui_inventory_icon" .. i) local it = b and not AgentIsHidden(b) and Inventory_GetItemFromButton(b) if it then inv[#inv + 1] = i .. ":" .. tostring(it.key) .. "=" .. tostring(it.propValue) if it.key == "Inventory - Remove Block" then rem = rem or ("ui_inventory_icon" .. i) elseif not item and (it.propValue or 0) > 0 then item = "ui_inventory_icon" .. i end end end
local blocks, n = {}, 0
for _, ch in ipairs(AgentGetChildren(build) or {}) do if ch.coord and AgentGetProperty(ch, "Game Selectable") then blocks[ch.coord.x .. "," .. ch.coord.y .. "," .. ch.coord.z] = ch n = n + 1 end end
local function at(w) return CameraGetScreenPosFromWorldPos(cam, w) end
local function nearest(test) local best, bd, bk for k, b in pairs(blocks) do if test(b.coord, k) then local q = at(AgentGetWorldPos(b) + Vector(0, 0.45, 0)) local dd = math.abs(q.x - 0.5) + math.abs(q.y - 0.5) if not bd or dd < bd or (dd == bd and k < bk) then best, bd, bk = b, dd, k end end end return best, bk end
local function open(c) return not blocks[c.x .. "," .. (c.y + 1) .. "," .. c.z] end
local dims = AgentGetProperty(build, "Free Build - Dimensions")
local ph = MCSM_BP.phase local p, what, button = nil, "", "left"
if ph == 0 then local b, k = nearest(function(c) return c.y > 0 and open(c) end) if b then p = at(AgentGetWorldPos(b) + Vector(0, 0.45, 0)) what = "remove " .. k button = "right" MCSM_BP.slot = k end end
if ph == 1 and item then p = AgentGetLogicalScreenPos(item) what = "icon " .. item end
if ph == 2 or ph == 3 then
  local slot = MCSM_BP.slot
  if slot and not blocks[slot] then
    local x, y, z = string.match(slot, "([^,]+),([^,]+),([^,]+)") x, y, z = tonumber(x), tonumber(y), tonumber(z)
    local faces = {}
    for _, dd in ipairs({{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}}) do local nb = blocks[(x + dd[1]) .. "," .. (y + dd[2]) .. "," .. (z + dd[3])] if nb then faces[#faces + 1] = AgentGetWorldPos(nb) + Vector(-dd[1] * 0.45, -dd[2] * 0.45, -dd[3] * 0.45) end end
    local f = faces[ph - 1] if f then p = at(f) what = "place in " .. slot .. " face " .. (ph - 1) end
  else p = Vector(0.5, 0.03, 0) what = "nothing (slot filled)" end
end
if ph == 4 then local b = MCSM_BP.slot and blocks[MCSM_BP.slot] if b then p = at(AgentGetWorldPos(b) + Vector(0, 0.45, 0)) what = "remove " .. MCSM_BP.slot button = "right" end end
if ph >= 5 then p = AgentGetLogicalScreenPos("ui_freeBuild_backOutButton") what = "done" end
MCSM_BP.phase = ph + 1
if p then CursorSetPos(Vector(p.x, p.y, 0)) end
local c = CursorGetPos()
return string.format("phase=%d %s %s at=%.3f,%.3f cur=%.3f,%.3f blocks=%d under=%s inv=%s", ph, what, button, p and p.x or -1, p and p.y or -1, c.x, c.y, n, tostring(CursorGetAgent() and AgentGetName(CursorGetAgent())), table.concat(inv, " "))

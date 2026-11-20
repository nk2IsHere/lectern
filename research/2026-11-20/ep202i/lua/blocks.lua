local build = AgentFind(MCSM_BUILD or "freeBuild_wonderlandRideAStatue")
local m = Game_GetMode()
local n, list = 0, {}
for _, ch in ipairs(build and AgentGetChildren(build) or {}) do if ch.coord and AgentGetProperty(ch, "Game Selectable") then n = n + 1 list[#list + 1] = ch.coord.x .. "," .. ch.coord.y .. "," .. ch.coord.z .. "=" .. tostring(ch.inventoryItem and ch.inventoryItem.key) end end
local pv = build and build.previewBlock
local c = CursorGetPos()
return string.format("f=%d mode=%s free=%s blocks=%d preview=%s cur=%.3f,%.3f under=%s list=%s", GetFrameNumber(), m and m.name or "-", tostring(eModeFreeBuild and Game_ModeIsOnStack(eModeFreeBuild)), n, pv and (tostring(AgentIsHidden(pv)) .. "@" .. tostring(pv.coord and (pv.coord.x .. "," .. pv.coord.y .. "," .. pv.coord.z))) or "-", c.x, c.y, tostring(CursorGetAgent() and AgentGetName(CursorGetAgent())), table.concat(list, " "))

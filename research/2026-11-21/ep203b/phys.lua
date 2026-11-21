--[[ phys.lua: injected with trace.lua: every physics mover call from Lua logged with its frame, agent and arguments (PHYS lines). (a block comment: mkdrive.py joins the lines) ]]
if rawget(_G, "S2T_PH") == nil and rawget(_G, "PhysicsStopMovingAgent") ~= nil and rawget(_G, "S2R_P") ~= nil then
  S2T_PH = true
  local function nm(a) if type(a) == "table" or type(a) == "userdata" or type(a) == "string" then return tostring(AgentGetName(a)) end return tostring(a) end
  local function v3(v) if v and v.x then return string.format("%.4f,%.4f,%.4f", v.x, v.y, v.z) end return tostring(v) end
  for _, fname in ipairs({"PhysicsMoveAgentToBySpeed", "PhysicsMoveAgentToByTime", "PhysicsStopMovingAgent", "PhysicsMoveAgent", "PhysicsStopAllMovingAgents"}) do
    local orig = rawget(_G, fname)
    if orig then
      _G[fname] = function(a, b, c, d, e)
        if AgentExists("Spider01") then
          local p = (type(a) == "table" or type(a) == "string") and AgentExists(nm(a)) and AgentGetPos(a) or nil
          S2R_P("PHYS " .. GetFrameNumber() .. " " .. fname .. " " .. nm(a) .. " at " .. v3(p) .. " to " .. v3(b) .. " " .. tostring(c) .. " " .. tostring(d) .. " " .. tostring(e))
        end
        return orig(a, b, c, d, e)
      end
    end
  end
end

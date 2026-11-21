--[[ hits.lua: injected with trace.lua: during the spider fight, every Combat_RunFunction call (the dealt-damage and damaged functions a hit runs) and every AgentCollide that answers true, with the frame (HIT lines). (a block comment: mkdrive.py joins the lines) ]]
if rawget(_G, "S2T_HT") == nil and rawget(_G, "Combat_RunFunction") ~= nil and rawget(_G, "S2R_P") ~= nil then
  S2T_HT = true
  local function nm(a) if type(a) == "table" or type(a) == "string" then return tostring(AgentGetName(a)) end return tostring(a) end
  local rf = Combat_RunFunction
  Combat_RunFunction = function(func, agent, param)
    if AgentExists("Spider01") then
      local o = type(param) == "table" and param.owner and nm(param.owner) or tostring(param)
      S2R_P("HIT " .. GetFrameNumber() .. " run " .. tostring(func) .. " " .. nm(agent) .. " by " .. o)
    end
    return rf(func, agent, param)
  end
  local ac = AgentCollide
  AgentCollide = function(a, b)
    local r = ac(a, b)
    if r and AgentExists("Spider01") then S2R_P("HIT " .. GetFrameNumber() .. " collide " .. nm(a) .. " " .. nm(b)) end
    return r
  end
end

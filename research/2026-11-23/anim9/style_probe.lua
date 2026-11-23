-- EXTRA_EVERY prefix for gen/ep203s.txt: at cs_Enter_1 14.8 s the Style keys of four inmates and Xara as properties
-- ("SG" lines); at 15.0 s Inmate3's Style Guide set to XARA with Style Idle AngryA, at 15.6 s to MINECRAFTGM with
-- HappyA (which guide's idle chore plays shows in joints_q.lua's controller lists, gated on 15.0-15.5 and 15.6-16.1).
if not rawget(_G, "S2A9_SG") and rawget(_G, "Callback_OnPostUpdate") then
  S2A9_SG = 0
  Callback_OnPostUpdate:Add(function()
    local c = ControllerFind("env_prisonMaze_return_cs_Enter_1.chore")
    if not c then return end
    local t = ControllerGetTime(c)
    if S2A9_SG == 0 and t >= 14.8 then
      S2A9_SG = 1
      for _, n in ipairs({"Inmate1", "Inmate2", "Inmate3", "Inmate4", "Xara"}) do
        local a = AgentFind(n)
        if a then
          local s = "SG " .. n
          for _, k in ipairs({"Style Guide", "Style Guide2", "Style Idle", "Style Idle2"}) do
            s = s .. " | " .. k .. "=" .. tostring(AgentGetProperty(a, k))
          end
          H.emit({type = "sg", s = s})
        end
      end
    elseif S2A9_SG == 1 and t >= 15.0 then
      S2A9_SG = 2
      AgentSetProperty("Inmate3", "Style Guide", "XARA")
      AgentSetProperty("Inmate3", "Style Idle", "AngryA")
      H.emit({type = "sg", s = "SG set XARA AngryA -> " .. tostring(AgentGetProperty("Inmate3", "Style Guide"))})
    elseif S2A9_SG == 2 and t >= 15.6 then
      S2A9_SG = 3
      AgentSetProperty("Inmate3", "Style Guide", "MINECRAFTGM")
      AgentSetProperty("Inmate3", "Style Idle", "HappyA")
      H.emit({type = "sg", s = "SG set MINECRAFTGM HappyA -> " .. tostring(AgentGetProperty("Inmate3", "Style Guide"))})
    end
  end)
end
JQ_GATE = function()
  local c = ControllerFind("env_prisonMaze_return_cs_Enter_1.chore")
  if not c then return nil end
  local t = ControllerGetTime(c)
  if (t >= 14.75 and t <= 14.85) or (t >= 15.0 and t <= 15.5) or (t >= 15.6 and t <= 16.1) then return t end
  return nil
end
CJ_AG = {{"Inmate3", {"Head", "brow_L"}}}

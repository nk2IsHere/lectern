--[[ pick.lua: the drive answers a dialog choice by its text: while a shown button text holds one of S2B_WANT
     substrings, every other shown button counts as tried (the drive answers the least-tried text), and while one holds
     a S2B_HOLD substring the click of the drive is put off, so the choice timer runs out (its default answer).
     The peek big choice is selected only on the dialog S2B_PEEK names; with it set the drive moves no more there, and
     this moves toward S2B_PEEKDIR (Right by default) every 3 s from 20 s on until it is selected. Plain finds: curly quotes in the exe stay out. ]]
if rawget(_G, "S2B_PK") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_PK = true
  Callback_OnPostUpdate:Add(function()
    if Game_GetMode() ~= eModeDialog then return end
    local shown = {}
    for i = 1, 4 do
      local b = AgentFind("ui_dialog_mouse" .. i)
      if b and not AgentIsHidden(b) then table.insert(shown, tostring(AgentGetProperty(b, "Text String"))) end
    end
    local function has(list, t)
      for _, s in ipairs(list or {}) do if string.find(t, s, 1, true) then return true end end
      return false
    end
    local want = nil
    for _, t in ipairs(shown) do if has(S2B_WANT, t) then want = t end end
    S2R_CC = S2R_CC or {}
    if want then
      for _, t in ipairs(shown) do S2R_CC[t] = (t == want) and -1 or 99 end
    end
    for _, t in ipairs(shown) do
      if has(S2B_HOLD, t) then
        if S2B_HELD ~= t then S2B_HELD = t if S2R_P then S2R_P("HOLD " .. t) end end
        S2R_CH = 1000000000
      end
    end
  end)
  if S2R_P then S2R_P("PICK installed") end
end
if rawget(_G, "S2B_PKK") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "S2R_FN") ~= nil then
  S2B_PKK = 0
  Callback_OnPostUpdate:Add(function()
    if rawget(_G, "eModePeek") and Game_GetMode() == eModePeek then
      S2B_PKK = S2B_PKK + 1
      local sel = AgentGetProperty("logic_peek", "Peek - Selected Dialog")
      if S2B_PEEK then
        local f = GetFrameNumber()
        local mv = _G["Peek_On" .. (S2B_PEEKDIR or "Right")]
        S2R_PI = 0
        if S2B_PREL and f >= S2B_PREL then
          S2B_PREL = nil
          ThreadStart(function() mv({type = 1}) end)
        elseif S2B_PKK >= 600 and S2B_PKK < 100000 and sel ~= S2B_PEEK and not Peek_IsTransitioning() and (S2B_PMV or -1000) + 90 <= f then
          S2B_PMV = f
          S2B_PREL = f + 5
          if S2R_P then S2R_P("PEEKMOVE " .. (S2B_PEEKDIR or "Right") .. " " .. tostring(sel)) end
          ThreadStart(function() mv({type = 0}) end)
        end
      end
      if S2B_PKK >= 600 and S2B_PKK < 100000 and sel and sel ~= "" and (S2B_PEEK == nil or sel == S2B_PEEK) and not Peek_IsTransitioning() then
        S2B_PKK = 100000
        if S2R_P then S2R_P("PEEKSELECT " .. tostring(sel)) end
        ThreadStart(function() Peek_OnSelect({}) end)
      end
    else
      S2B_PKK = 0
    end
  end)
end

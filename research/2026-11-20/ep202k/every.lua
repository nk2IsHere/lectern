local f = GetFrameNumber()
local okL, loaded = pcall(Game_GetLoaded)
local m = rawget(_G, "Game_GetMode") and Game_GetMode()
local okS, statue = pcall(LogicGet, "2 - Completed Statue")
local st = "mode=" .. tostring(m and m.name) .. " loaded=" .. tostring(loaded) .. " statue=" .. tostring(statue)
local cb = rawget(_G, "Callback_OnGameSceneStart")
local last = nil
if cb and debug then
  for i, fn in ipairs(cb.mFuncs) do
    local d = debug.getinfo(fn, "S")
    st = st .. " " .. i .. ":" .. tostring(d and d.short_src and string.match(d.short_src, "[^/]*$")) .. ":" .. tostring(d and d.linedefined)
    for u = 1, 80 do
      local n, v = debug.getupvalue(fn, u)
      if not n then break end
      if n == "mbSceneStarted" then st = st .. "=" .. tostring(v) last = v end
    end
  end
end
if rawget(_G, "AgentExists") and AgentExists("group_logicalItemFrames") then
  st = st .. " grp=" .. tostring(AgentGetProperty("group_logicalItemFrames", "Group - Visible"))
  for i = 1, 5 do
    local a = AgentFind("obj_logicalItemFrame" .. i)
    if a then st = st .. " f" .. i .. "=" .. (AgentIsHidden(a) and "H" or "v") .. (AgentGetProperty(a, "Game Selectable") and "s" or "-") .. ((a.dot and a.dot.valid) and "D" or "-") end
  end
  local it = Inventory_GetItemFromName("Inventory - Spider Eye")
  local dm = Inventory_GetItemFromName("Inventory - Diamond")
  st = st .. " eyes=" .. tostring(it and it.propValue) .. " dia=" .. tostring(dm and dm.propValue)
end
if st ~= MCSM_ST then MCSM_ST = st H.emit({type = "st", s = "f=" .. f .. " " .. st}) end
if rawget(_G, "Build_OnComplete") and not MCSM_W then
  MCSM_W = true
  local o = Build_OnComplete
  Build_OnComplete = function(...) H.emit({type = "boc", s = "f=" .. GetFrameNumber() .. " enter"}) o(...) H.emit({type = "boc", s = "f=" .. GetFrameNumber() .. " returned"}) end
  local r = Game_RunSceneDialog
  Game_RunSceneDialog = function(n, ...) H.emit({type = "rsd", s = "f=" .. GetFrameNumber() .. " " .. tostring(n)}) return r(n, ...) end
  H.emit({type = "wrap", s = "f=" .. f})
end

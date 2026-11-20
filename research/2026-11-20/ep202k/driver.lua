MCSM_EV = MCSM_EV or {}
local HH = H
local function ev(s)
  s = GetFrameNumber() .. ":" .. s
  if HH and HH.emit then HH.emit({type = "ev", s = s}) else MCSM_EV[#MCSM_EV + 1] = s end
end
local S = "freeBuild_wonderlandRideAStatue"
if rawget(_G, "Build_OnComplete") and not MCSM_W then
  MCSM_W = true
  local o = Build_OnComplete
  Build_OnComplete = function(...) MCSM_BOC = true ev("boc-enter") o(...) ev("boc-returned") end
  local r = Game_RunSceneDialog
  Game_RunSceneDialog = function(n, ...) ev("rsd " .. tostring(n)) return r(n, ...) end
  local rd = Game_RunDialog
  Game_RunDialog = function(n, ...) ev("rd " .. tostring(n)) return rd(n, ...) end
end
if AgentExists(S) and not MCSM_KC then
  MCSM_KC = true
  PropertyAddKeyCallback(AgentGetRuntimeProperties(S), "Free Build - Number of Blocks", function(k, v)
    ev("nb=" .. tostring(v) .. " match=" .. tostring(Build_GetBuildMatchesCompletedData(S)))
  end)
end
local cb = rawget(_G, "Callback_OnGameSceneStart")
local fl = ""
if cb and debug then
  for i, fn in ipairs(cb.mFuncs) do
    for u = 1, 80 do
      local n, v = debug.getupvalue(fn, u)
      if not n then break end
      if n == "mbSceneStarted" then fl = fl .. i .. "=" .. tostring(v) .. " " end
    end
  end
end
if fl ~= MCSM_FL then MCSM_FL = fl ev("flags " .. fl .. "n=" .. (cb and #cb.mFuncs or -1)) end
local m = Game_GetMode()
local mn = m and m.name or "-"
if mn ~= MCSM_MN then MCSM_MN = mn ev("mode " .. mn) end
if MCSM_THROW and cb and not MCSM_T and #cb.mFuncs == 3 and fl == "1=false 3=false " then
  MCSM_T = true
  table.insert(cb.mFuncs, 3, function() local mcsmThrower = nil return mcsmThrower.x end)
  ev("thrower")
end
if AgentExists(S) and not Game_GetLoaded() then
  if mn == "Navigate" and not MCSM_N then MCSM_N = 0 end
  if MCSM_N then
    MCSM_N = MCSM_N + 1
    local n = MCSM_N
    if n == 30 then AgentSetProperty(S, "Free Build - Active", true) ev("active") end
    if n == 90 then AgentSetProperty(S, "Free Build - Load", true) ev("load") end
    if n == 180 then ev("slot=" .. tostring(SaveLoad_GetSlotValue(S))) if not MCSM_BOC then ThreadStart(Build_OnComplete) end end
    if n == 300 then ev("slot=" .. tostring(SaveLoad_GetSlotValue(S)) .. " match=" .. tostring(Build_GetBuildMatchesCompletedData(S))) AgentSetProperty(S, "Free Build - Active", false) LogicSet("2 - Completed Statue", true) end
    if n == 330 then ThreadStart(function() SaveLoad_Checkpoint("env_wonderlandRideA.dlog", "cs_allHellBreaksLoose") end) ev("checkpoint") end
    if n == 420 then ev("autoload") ThreadStart(function() SaveLoad_AutoLoad() end) end
  end
end

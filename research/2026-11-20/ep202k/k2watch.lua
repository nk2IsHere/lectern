local cb = Callback_OnGameSceneStart
local o, last = {}, nil
for i, fn in ipairs(cb.mFuncs) do
  local d = debug.getinfo(fn, 'S')
  local s = i .. ':' .. tostring(d and d.short_src and d.short_src:match('[^/]*$')) .. ':' .. tostring(d and d.linedefined)
  for u = 1, 80 do
    local n, v = debug.getupvalue(fn, u)
    if not n then break end
    if n == 'mbSceneStarted' then s = s .. '=' .. tostring(v) last = v end
  end
  o[#o + 1] = s
end
if MCSM_EXP2 and not MCSM_T and #cb.mFuncs == 3 and last == false then
  MCSM_T = true
  table.insert(cb.mFuncs, 3, function() local mcsmThrower = nil return mcsmThrower.x end)
end
local d1, d2 = SaveLoad_GetCheckpointDialog()
local m = Game_GetMode and Game_GetMode()
return table.concat(o, ' ') .. ' mode=' .. tostring(m and m.name) .. ' cp=' .. tostring(d1) .. '/' .. tostring(d2)

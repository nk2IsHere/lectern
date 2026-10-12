-- Runs under the gameApp profile (gameapp_profile_test.dart).
local log = {}
error("boom")
log[#log + 1] = "after error"
print("hidden")
log[#log + 1] = tostring(loadstring == load)
log[#log + 1] = tostring(math.log10)
local m = require("Mod.lua")
log[#log + 1] = m.value
log[#log + 1] = tostring(require("Mod.lua") == m)
local ok, err = pcall(require, "Missing.lua")
log[#log + 1] = tostring(ok) .. " " .. err
log[#log + 1] = dofile("Mod.lua").value
log[#log + 1] = tostring(#package.searchers)
return log

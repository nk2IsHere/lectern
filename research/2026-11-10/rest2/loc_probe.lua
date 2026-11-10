-- The localization registry's answers in the exe (frame.sh FRAME_POST_LUA):
-- version numbers (text and audio read one field), flags, downloadable lists.
local out = {}
for _, n in ipairs({"arabic", "english", "french", "Chinese"}) do
  out[#out + 1] = n .. ":" .. tostring(LocalizationGetTextVersionNumber(n)) .. "/" .. tostring(LocalizationGetAudioVersionNumber(n)) .. "/" .. tostring(LocalizationGetFlags(n)) .. "/" .. tostring(LocalizationIsBidirectional(n))
end
local function names(t) local s = {} for i, v in ipairs(t or {}) do s[i] = SymbolToString(v) end return table.concat(s, ",") end
out[#out + 1] = "dl pc " .. names(LocalizationGetDownloadableLanguages(false, "pc"))
out[#out + 1] = "dl pc text " .. names(LocalizationGetDownloadableLanguages(true, "pc"))
out[#out + 1] = "installed " .. names(LocalizationGetAllInstalledLanguages())
out[#out + 1] = "sync " .. tostring(LocalizationGetSyncFSLocation("french", "pc")) .. "|" .. tostring(LocalizationGetSyncFSLocation("french", "nope")) .. "|" .. tostring(LocalizationGetDisplayText("french")) .. "|" .. tostring(LocalizationGetLanguageStringName("french"))
out[#out + 1] = "ext " .. tostring(FileGetExtension("a.b.landb")) .. "|" .. tostring(FileGetExtension("none")) .. "|" .. tostring(PlatformSupportsHLSVideo()) .. "|" .. tostring(NetworkAPICloudCheckLocalSize("French"))
return table.concat(out, " ; ")

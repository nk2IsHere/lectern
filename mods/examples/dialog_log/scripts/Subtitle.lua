-- Runs right after the game's Subtitle.lua, which has the function Subtitle_OnCreate. The game calls it for each line
-- with the line's number.
local PrismUI, Mod = ...
local log = Mod.Require("log.lua")

local onCreate = Subtitle_OnCreate
-- A plain "function Subtitle_OnCreate" would stay in this mod. The game finds its functions in _G.
_G.Subtitle_OnCreate = function(id, ...)
  log.add(SubtitleGetAgentName(id), SubtitleGetText(id))
  return onCreate(id, ...)
end

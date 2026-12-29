-- The option Fewer Obvious Lines. A line of obvious_lines.lua has no voice, no subtitle and no moves of the mouth, and
-- nobody else hears of it, such as the log of the dialogs. The gestures, the camera and the things of its scene stay,
-- and the dialog goes on after it as ever.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local lines = Mod.Require("obvious_lines.lua")

-- Ends the scene that the `dialog` plays at the `second`. The dialog then takes its next step.
local function finish(dialog, second)
  local scene = DlgGetCurPlaybackController(dialog)
  while scene and ControllerIsPlaying(scene) and ControllerGetTime(scene) < second do WaitForNextFrame() end
  if scene and ControllerIsPlaying(scene) then ControllerKill(scene) end
end

-- Gives the second at which a scene ends that has nothing but such a line.
local quiet = guard(function(dialog)
  local second
  for _, id in ipairs(Mod.Lines(dialog)) do
    local ends = lines[SubtitleGetLangResID(id)]
    if ends ~= nil then
      Mod.QuietLine(id)
      second = ends
    end
  end
  return second
end)

Callback_DialogOnExchangeBegin:Add(guard(function(_, _, dialog)
  if not Mod.Option("obvious_lines") then return end
  ThreadStart(function()
    -- The scene is there in the next frame, before its first moment is drawn or heard.
    WaitForNextFrame()
    local second = quiet(dialog)
    if second then finish(dialog, second) end
  end)
end))

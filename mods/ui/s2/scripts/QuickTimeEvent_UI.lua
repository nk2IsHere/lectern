-- S2's QTE prompts, struggle meters and press-and-release prompts drawn by the player's widgets. The shipped
-- QuickTimeEvent_UI.lua has run before this file; StruggleQTE.lua and MultiQTE.lua play their chores in the same
-- ui_quicktimeEvent scene. The scene stays loaded and hidden: its chores still move, scale, fade and swap its agents,
-- the logic reads their controllers, and the screen "qte" draws each agent from the values bound here.
local PrismUI = ...

local kScreen = "qte"
local kScene = "ui_quicktimeEvent.scene"

PrismUI.Replace(kScene)
PrismUI.Open(kScreen)
PrismUI.Bind(kScreen, "scene", "shown", "scene", kScene)

-- One drawn agent: whether it draws, its place, size, roll and alpha on screen, its mesh, its draw order and its
-- "Render Diffuse Color".
local function Agent(name)
  PrismUI.Bind(kScreen, name, "shown", "shown", name)
  PrismUI.Bind(kScreen, name, "x", "place", name, nil, 1)
  PrismUI.Bind(kScreen, name, "y", "place", name, nil, 2)
  PrismUI.Bind(kScreen, name, "sx", "place", name, nil, 3)
  PrismUI.Bind(kScreen, name, "sy", "place", name, nil, 4)
  PrismUI.Bind(kScreen, name, "roll", "place", name, nil, 5)
  PrismUI.Bind(kScreen, name, "alpha", "place", name, nil, 6)
  PrismUI.Bind(kScreen, name, "mesh", "prop", name, "D3D Mesh")
  PrismUI.Bind(kScreen, name, "layer", "prop", name, "Render Layer")
  PrismUI.Bind(kScreen, name, "tint", "color", name, "Render Diffuse Color")
end

local kDirections = { "Up", "Down", "Left", "Right" }
for i = 1, #kDirections do
  Agent("ui_quicktimeEvent_prompt" .. kDirections[i])
  Agent("ui_quicktimeEvent_arrow" .. kDirections[i])
end
Agent("ui_quicktimeEvent_promptTriggerLeft")
Agent("ui_quicktimeEvent_promptTriggerRight")
Agent("ui_quicktimeEvent_iconPlus")
for i = 1, 5 do
  Agent("ui_quicktimeEvent_multiPrompt" .. i)
  Agent("ui_quicktimeEvent_multiArrow" .. i)
end
Agent("ui_quicktimeEvent_struggleMash")
Agent("ui_quicktimeEvent_struggleMashFinish")
Agent("ui_quicktimeEvent_struggleMashProgressFill")
Agent("ui_quicktimeEvent_struggleMashPointer")
Agent("ui_quicktimeEvent_pressReleaseArrow")
Agent("ui_quicktimeEvent_pressReleaseFill")
Agent("ui_quicktimeEvent_pressReleaseWindow")

-- The fills that the logic sets by pausing a chore at a share of its length: the struggle's meter and a timed prompt's
-- ring.
local kMeter = "ui_quicktimeEvent_struggleMashProgressFill"
PrismUI.Bind(kScreen, kMeter, "fill1", "share", "ui_quicktimeevent_strugglemashprogressfill.chore")
PrismUI.Bind(kScreen, kMeter, "fill2", "share", "ui_quicktimeevent_strugglemashprogressfillkeyboard.chore")
PrismUI.Bind(kScreen, kMeter, "fill3", "share", "ui_quicktimeevent_strugglemashprogressfilltouch.chore")
for i = 1, #kDirections do
  local prompt = "ui_quicktimeEvent_prompt" .. kDirections[i]
  local dir = string.lower(kDirections[i])
  PrismUI.Bind(kScreen, prompt, "fill1", "share", "ui_quicktimeevent_promptshowtimedkeyboard" .. dir .. ".chore")
  PrismUI.Bind(kScreen, prompt, "fill2", "share", "ui_quicktimeevent_promptshowtimedfacebutton" .. dir .. ".chore")
end

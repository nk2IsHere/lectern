-- S2's QTE prompts, struggle meters and press-and-release prompts drawn by the player's widgets. The shipped
-- QuickTimeEvent_UI.lua has run before this file; StruggleQTE.lua and MultiQTE.lua play their chores in the same
-- ui_quicktimeEvent scene. The scene stays loaded and hidden: its chores still move, scale, fade and swap its agents,
-- the logic reads their controllers, and the screen "qte" draws each agent from the values bound here.
local PrismUI = ...

local kScreen = "qte"
local kScene = "ui_quicktimeEvent.scene"

PrismUI.Replace(kScene)
PrismUI.Open(kScreen)

-- One drawn agent, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and colours.
local function Agent(name)
  PrismUI.Bind(kScreen, name, "", "agent", name)
end

-- The arrows' mesh is skinned to the one bone of ui_quicktimeEvent_arrow.skl, which the arrow chores move, bend and
-- turn: the screen draws the mesh where that bone puts it.
local kArrowBone = "89afd37b60d6fc5b"

local kDirections = { "Up", "Down", "Left", "Right" }
for i = 1, #kDirections do
  Agent("ui_quicktimeEvent_prompt" .. kDirections[i])
  local arrow = "ui_quicktimeEvent_arrow" .. kDirections[i]
  PrismUI.Bind(kScreen, arrow, "", "agent", arrow, kArrowBone)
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

-- The struggle's meter, which the logic fills by pausing its chore at a share of its length.
local kMeter = "ui_quicktimeEvent_struggleMashProgressFill"
PrismUI.Bind(kScreen, kMeter, "fill1", "chore", "ui_quicktimeevent_strugglemashprogressfill.chore")
PrismUI.Bind(kScreen, kMeter, "fill2", "chore", "ui_quicktimeevent_strugglemashprogressfillkeyboard.chore")
PrismUI.Bind(kScreen, kMeter, "fill3", "chore", "ui_quicktimeevent_strugglemashprogressfilltouch.chore")

-- The in-world prompts ("QTE - UI Enable In-World", MultiQTE.lua and StruggleQTE.lua's ui_quicktimeEventInWorld agents
-- in the 3D scene): the renderer draws them in the game's look, and the screen draws them in the look of the pad or
-- key that the player bound, in the renderer's place. The arrows stay the renderer's. They are bound for a mod that draws
-- the prompts itself.
local function WorldAgent(name, joint)
  PrismUI.Bind(kScreen, name, "", "agent", name, joint)
  PrismUI.Set(kScreen, name, "world", true)
end
for i = 1, #kDirections do
  WorldAgent("ui_quicktimeEventInWorld_prompt" .. kDirections[i])
  WorldAgent("ui_quicktimeEventInWorld_arrow" .. kDirections[i], kArrowBone)
end
WorldAgent("ui_quicktimeEventInWorld_promptTriggerLeft")
WorldAgent("ui_quicktimeEventInWorld_promptTriggerRight")
for i = 1, 5 do
  WorldAgent("ui_quicktimeEventInWorld_multiPrompt" .. i)
  WorldAgent("ui_quicktimeEventInWorld_multiArrow" .. i)
end
WorldAgent("ui_quicktimeEventInworld_struggleMash")
WorldAgent("ui_quicktimeEventInworld_struggleMashFinish")

-- S1's play screens of Struggle.lua drawn by the player's widgets: the struggle's mash button, finishing buttons and meter (screen "struggle", scene ui_struggle). The shipped
-- Struggle.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen: whether it draws, its place, size, roll and alpha, its mesh and draw order, and the
-- texture each of its listed texture instances draws with now, and its colour.
local function Agent(screen, name, ...)
  PrismUI.Bind(screen, name, "shown", "shown", name)
  PrismUI.Bind(screen, name, "x", "place", name, nil, 1)
  PrismUI.Bind(screen, name, "y", "place", name, nil, 2)
  PrismUI.Bind(screen, name, "sx", "place", name, nil, 3)
  PrismUI.Bind(screen, name, "sy", "place", name, nil, 4)
  PrismUI.Bind(screen, name, "roll", "place", name, nil, 5)
  PrismUI.Bind(screen, name, "alpha", "place", name, nil, 6)
  PrismUI.Bind(screen, name, "mesh", "prop", name, "D3D Mesh")
  PrismUI.Bind(screen, name, "layer", "prop", name, "Render Layer")
  PrismUI.Bind(screen, name, "tint", "color", name, "Render Diffuse Color")
  for i = 1, select("#", ...) do
    local texture = select(i, ...)
    PrismUI.Bind(screen, name, "tex." .. texture, "texture", name, texture)
  end
end

-- One text agent: its text, scale, font and colour as well.
local function Text(screen, name, ...)
  Agent(screen, name, ...)
  PrismUI.Bind(screen, name, "text", "text", name)
  PrismUI.Bind(screen, name, "textScale", "prop", name, "Text Scale")
  PrismUI.Bind(screen, name, "font", "prop", name, "Text Font")
  PrismUI.Bind(screen, name, "textColor", "color", name, "Text Color")
end

PrismUI.Replace("ui_struggle.scene")
PrismUI.Open("struggle")
PrismUI.Bind("struggle", "scene", "shown", "scene", "ui_struggle.scene")
PrismUI.Set("struggle", "scene", "season", "s1")
Agent("struggle", "ui_struggle_mashProgressFill", "ui_struggle_mashProgressMeter", "ui_struggle_mashProgressMeterKeyboard")
Agent("struggle", "ui_struggle_pointer", "ui_struggle_pointer")
Agent("struggle", "ui_struggle_buttonMash", "ui_action_PromptFacebuttonFillDown", "ui_action_PromptFacebuttonFacebuttonDown", "ui_action_PromptFacebuttonProgressDown", "ui_action_pointer")
Agent("struggle", "ui_struggle_buttonFinishY", "ui_action_PromptFacebuttonFillUp", "ui_action_PromptFacebuttonFacebuttonUp", "ui_action_PromptFacebuttonProgressUp", "ui_action_pointer")
Agent("struggle", "ui_struggle_buttonFinishX", "ui_action_PromptFacebuttonFillLeft", "ui_action_PromptFacebuttonProgressLeft", "ui_action_PromptFacebuttonFacebuttonLeft", "ui_action_pointer")
Agent("struggle", "ui_struggle_buttonFinishB", "ui_action_PromptFacebuttonFillRight", "ui_action_PromptFacebuttonFacebuttonRight", "ui_action_PromptFacebuttonProgressRight", "ui_action_pointer")
Agent("struggle", "ui_struggle_swipe", "ui_struggle_touchSwipe")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill1", "share", "ui_struggle_mashprogressfill.chore")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill2", "share", "ui_struggle_mashprogressfillkeyboard.chore")
PrismUI.Bind("struggle", "ui_struggle_mashProgressFill", "fill3", "share", "ui_struggle_mashprogressfilltouch.chore")

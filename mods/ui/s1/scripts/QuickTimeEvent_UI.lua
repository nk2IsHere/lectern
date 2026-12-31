-- S1's play screens of QuickTimeEvent_UI.lua drawn by the player's widgets: the QTE prompts and arrows (screen "qte", scene ui_action). The shipped
-- QuickTimeEvent_UI.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_action.scene")
PrismUI.Open("qte")
PrismUI.Set("qte", "scene", "season", "s1")
Agent("qte", "ui_action_arrowUp")
Agent("qte", "ui_action_arrowDown")
Agent("qte", "ui_action_arrowLeft")
Agent("qte", "ui_action_arrowRight")
Agent("qte", "ui_action_promptDown")
Agent("qte", "ui_action_promptUp")
Agent("qte", "ui_action_promptLeft")
Agent("qte", "ui_action_promptRight")

-- The in-world prompts of a QTE (QuickTimeEvent_UI.lua's ui_actionInWorld_<button>_icon in the 3D scene): the renderer
-- draws them in the game's look, and the screen draws them in the look of the pad or key that the player bound, in the
-- renderer's place. The arrows stay the renderer's. They are bound for a mod that draws the prompts itself.
for _, action in ipairs({ "a_icon", "b_icon", "x_icon", "y_icon", "up_arrow", "down_arrow", "left_arrow", "right_arrow" }) do
  local name = "ui_actionInWorld_" .. action
  Agent("qte", name)
  PrismUI.Set("qte", name, "world", true)
end

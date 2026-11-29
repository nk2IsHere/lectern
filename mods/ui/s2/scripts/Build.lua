-- S2's play screens of Build.lua drawn by the player's widgets: free build's legend and its exit (screen "freeBuild", scene ui_freeBuild). The shipped
-- Build.lua has run before this file and keeps its rules. Each scene stays loaded and hidden: its chores still
-- move, scale, fade and swap its agents, the logic reads them, and the screen draws each agent from the values bound
-- here (mods/ui, the Flutter UI design's PrismUI table).
local PrismUI = ...

-- One drawn agent of a screen, read whole: whether it draws, its place, size, roll and alpha, its mesh, draw order and
-- colours, the textures its texture instances draw now and, for a text agent, its text and Text keys.
local function Agent(screen, name)
  PrismUI.Bind(screen, name, "", "agent", name)
end

PrismUI.Replace("ui_freeBuild.scene")
PrismUI.Open("freeBuild")
Agent("freeBuild", "ui_freeBuild_legend")
Agent("freeBuild", "ui_freeBuild_backOutButton")
Agent("freeBuild", "ui_freeBuild_exitConfirm")
Agent("freeBuild", "ui_freeBuild_continue")

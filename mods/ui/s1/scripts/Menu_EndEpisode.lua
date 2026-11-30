-- S1's end of episode drawn by the player's widgets: its backdrop and the stats. The shipped Menu_EndEpisode.lua and
-- Menu_Stats.lua have run before this file and keep their rules and their scenes, ui_menuEndOfEpisode and ui_stats,
-- which stay loaded and hidden. The screen "present" mirrors both. The credits' mine (ui_credits) and the stats' cube
-- (ui_cubeStat) are 3D scenes below them, which the renderer still draws.
local PrismUI = ...

PrismUI.Replace("ui_menuEndOfEpisode.scene")
PrismUI.Replace("ui_stats.scene")
PrismUI.Open("present")
PrismUI.Set("present", "scene", "season", "s1")
PrismUI.Bind("present", "ui_menuEndOfEpisode", "", "mirror", "ui_menuEndOfEpisode.scene")
PrismUI.Bind("present", "ui_stats", "", "mirror", "ui_stats.scene")

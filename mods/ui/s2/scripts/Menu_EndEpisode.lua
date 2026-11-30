-- S2's end of episode drawn by the player's widgets: the episode's title card and the stats beside the credits. The
-- shipped Menu_EndEpisode.lua and Menu_Stats.lua have run before this file and keep their rules and their scenes,
-- ui_menuEndOfEpisode and ui_stats, which stay loaded and hidden: the stats' buttons take the cursor's clicks and the
-- keys as before. The screen "present" mirrors both scenes, also the agents that Menu_Stats makes in ui_stats.
local PrismUI = ...

PrismUI.Replace("ui_menuEndOfEpisode.scene")
PrismUI.Replace("ui_stats.scene")
PrismUI.Open("present")
PrismUI.Bind("present", "ui_menuEndOfEpisode", "", "mirror", "ui_menuEndOfEpisode.scene")
PrismUI.Bind("present", "ui_stats", "", "mirror", "ui_stats.scene")

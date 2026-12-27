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

-- The page that asks to go online for the stats is left out, since Telltale's servers are gone and the main menu has the
-- player's own choices. The end of the episode goes on as after a press on its OK. The page stays in the game's own
-- main menu.
local kOffline = "popupSplash_statsOffline_body"
local EndEpisode, SplashPopup = Menu_EndEpisode, Menu_SplashPopup
if EndEpisode and SplashPopup then
  local ending = false
  Menu_EndEpisode = function(episode)
    ending = true
    EndEpisode(episode)
    ending = false
  end
  Menu_SplashPopup = function(args, delta)
    if ending and args and args.message == kOffline then return end
    return SplashPopup(args, delta)
  end
end

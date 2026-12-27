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

-- Without a connection the stats show a message that asks to go online, since Telltale's servers are gone. It is left
-- out with its background. The Continue button stays and ends the closing credits as before. After the credits the end
-- of the episode goes on without a press on it.
local kOffline = {ui_stats_statsDescription = true, ui_stats_warning = true, ui_stats_background = true}
local EndEpisode, ShowCredits, Continue = Menu_EndEpisode, Menu_ShowCreditsEnd, Menu_Stats_EndEpisodeContinue
if EndEpisode and ShowCredits and Continue then
  local pressed = false
  Menu_Stats_EndEpisodeContinue = function()
    pressed = true
    Continue()
  end
  Menu_EndEpisode = function(...)
    if MenuUtils_PlatformIsConnectedToInternet() then return EndEpisode(...) end
    pressed = false
    local Hide, PlayAndWait = AgentHide, ChorePlayAndWait
    AgentHide = function(agent, hide, ...)
      return Hide(agent, hide or kOffline[agent] ~= nil, ...)
    end
    ChorePlayAndWait = function(...)
      for name in pairs(kOffline) do
        if AgentExists(name) then Hide(name, true) end
      end
      return PlayAndWait(...)
    end
    Menu_ShowCreditsEnd = function(episode)
      ShowCredits(episode)
      if not pressed then Menu_Stats_EndEpisodeContinue() end
    end
    EndEpisode(...)
    AgentHide, ChorePlayAndWait, Menu_ShowCreditsEnd = Hide, PlayAndWait, ShowCredits
  end
end

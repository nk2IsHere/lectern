-- S2's previously on card drawn by the player's widgets. The shipped PreviouslyOn.lua has run before this file and adds
-- ui_previouslyOn, which stays loaded and hidden: the recap's cutscene chore fades, scales and moves its agents. The
-- screen "present" mirrors the scene agent by agent.
local PrismUI = ...

PrismUI.Replace("ui_previouslyOn.scene")
PrismUI.Open("present")
PrismUI.Bind("present", "ui_previouslyOn", "", "mirror", "ui_previouslyOn.scene")

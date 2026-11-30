-- S1's next time on card drawn by the player's widgets. The shipped NextTimeOn.lua of the episode has run before this
-- file and adds ui_nextTimeOn, which stays loaded and hidden while its chore fades its agents. The screen "present"
-- mirrors the scene with S1's own title logo.
local PrismUI = ...

PrismUI.Replace("ui_nextTimeOn.scene")
PrismUI.Open("present")
PrismUI.Set("present", "scene", "season", "s1")
PrismUI.Bind("present", "ui_nextTimeOn", "", "mirror", "ui_nextTimeOn.scene")

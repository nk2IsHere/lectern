-- S2's closing credits drawn by the player's widgets. The shipped Credits.lua has run before this file and keeps its
-- rules: it fills the text agent from the episode's credits dialog and scrolls it each frame while its chore plays,
-- in ui_creditsClosing, which stays loaded and hidden. The screen "present" mirrors the scene.
local PrismUI = ...

PrismUI.Replace("ui_creditsClosing.scene")
PrismUI.Open("present")
PrismUI.Bind("present", "ui_creditsClosing", "", "mirror", "ui_creditsClosing.scene")

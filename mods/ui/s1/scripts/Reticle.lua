-- S1's reticle drawn by the player's widgets in S2's look. The shipped Reticle.lua has run before this
-- file and keeps every rule and its ui_reticle scene, which stays loaded and hidden: it places the reticle on the
-- object under it, sets the object's name and the verbs of its buttons, and its chores show, fade and swap them. The
-- game's own selection runs on the hidden agents. The screen "reticle" mirrors the scene agent by agent, with the
-- text alpha that fades a verb's label out. The hint dots over the selectable objects are agents of the game's 3D
-- scene, which the renderer still draws.
local PrismUI = ...

local kScreen = "reticle"

PrismUI.Replace("ui_reticle.scene")
PrismUI.Open(kScreen)
PrismUI.Set(kScreen, "scene", "season", "s1")
PrismUI.Bind(kScreen, "ui_reticle", "", "mirror", "ui_reticle.scene")

-- The question of the two leaders in Ep105. The camera waits on Jesse from between the two on the stage, Milo's
-- shoulder at the left edge and Isa's at the right one. A look is the counter shot from Jesse's side with the one of
-- that edge alone. It is a cut, as the way there leads between the two.
local PrismUI, Mod = ...

Mod.Require("two_sides.lua"){
  ["env_newWorld_return_cs_nowWhat_19.chore"] = {
    left = { at = { -43.2, 3.62, -17.86 }, front = { -0.68, -0.078, -0.729 }, view = 36.9, cut = true },
    right = { at = { -45.48, 3.4, -16.64 }, front = { -0.72, -0.033, -0.693 }, view = 38.5, cut = true },
  },
}

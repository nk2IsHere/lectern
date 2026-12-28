-- The question of the armor in Ep103. Both who offer theirs stand side by side and look at Jesse, Ellegaard on the left of
-- the waiting shot and Magnus on the right. Each shot is from the front and holds one of the two from the waist to the top
-- of the head. That one is a quarter off the middle, which keeps the other out and the friends beside them in.
local PrismUI, Mod = ...

Mod.Require("two_sides.lua"){
  ["env_sorenValley_cs_thePerfectWitherstorm_13.chore"] = {
    left = { at = { -1.75, 1.62, -86.43 }, front = { -0.348, 0.009, -0.937 }, view = 32 },
    right = { at = { -1.32, 1.62, -86.51 }, front = { 0.248, 0.009, -0.969 }, view = 32 },
  },
}

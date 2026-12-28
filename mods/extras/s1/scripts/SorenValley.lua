-- The question of the armor in Ep103. Both who offer theirs stand side by side and look at Jesse, Ellegaard on the left of
-- the waiting shot and Magnus on the right. Each shot is from the front at the height of the chest and holds one of the
-- two from the knees to the top of the head, above the buttons. The other stands 1.2 m beside and is at the edge of the
-- frame. The camera is so far away that it does not distort the figure. That place is inside the stair up to Jesse, whose
-- lowest step ends at `stair`.
local PrismUI, Mod = ...

local stair = { { -5, 0, -87.02 }, { 2, 0, -87.02 } }
-- The friends stand behind these two.
local people = { "Ellie", "Magnus" }

Mod.Require("two_sides.lua"){
  ["env_sorenValley_cs_thePerfectWitherstorm_13.chore"] = {
    left = { at = { -2.25, 1.0, -83.1 }, front = { -0.158, 0.02, -0.987 }, view = 37.6, past = stair,
      people = people, answer = 1 },
    right = { at = { -1.06, 1.0, -83.25 }, front = { 0.158, 0.02, -0.987 }, view = 37.6, past = stair,
      people = people, answer = 2 },
  },
}

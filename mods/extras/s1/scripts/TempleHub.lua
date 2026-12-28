-- The quarrel in the map room of Ep102. Jesse can take a side, and the sides are the two groups in the room. The one
-- whom Jesse did not bring stands on the left of the waiting shot, by the wall, and the others are on the right. Which
-- scene plays depends on whom Jesse went to first, and both have the same places. The shots of the right side are
-- those of the scene itself from the seconds before the question, the first one moved back a little from the shoulder
-- in it. The left one is from beside the group, as anybody else would stand before it. All have room above the heads,
-- which go up and down while the question waits.
local PrismUI, Mod = ...

local left = { at = { -6.0, 33.6, -68.15 }, front = { 0.806, -0.038, -0.591 }, view = 37.6 }

Mod.Require("two_sides.lua"){
  -- Ellegaard, and Axel with Magnus.
  ["env_templeHub_cs_enterMapRoom_withEllie_27.chore"] = {
    left = left,
    right = { at = { -3.95, 33.2, -71.95 }, front = { 0.187, 0.083, 0.979 }, view = 31.5 },
  },
  -- Magnus, and Olivia with Ellegaard.
  ["env_templeHub_cs_enterMapRoom_withMagnus_28.chore"] = {
    left = left,
    right = { at = { -4.53, 33.51, -72.73 }, front = { 0.349, -0.005, 0.937 }, view = 24.4 },
  },
}

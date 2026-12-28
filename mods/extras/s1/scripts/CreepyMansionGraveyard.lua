-- The question of the parlor in Ep106. Stacy, who does not dig, is on the left of the waiting shot, and those who dig
-- are at the rubble on the right. Both shots are places of the scene's own camera, the first one after the answer and
-- the other one before the question. They are turned a little, as somebody would be cut by the edge of the frame.
local PrismUI, Mod = ...

Mod.Require("two_sides.lua"){
  ["env_creepyMansionGraveyard_parlor_cs_cassieEscapes_6.chore"] = {
    left = { at = { 4.91, 46.92, 147.52 }, front = { 0.086, 0.155, -0.984 }, view = 28, answer = 2 },
    right = { at = { 5.97, 46.2, 150.8 }, front = { 0.603, 0.25, -0.757 }, view = 46.8, answer = 1 },
  },
}

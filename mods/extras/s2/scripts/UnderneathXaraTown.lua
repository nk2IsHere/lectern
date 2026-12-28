-- The option Pickaxes for the Stone. Jesse and Petra take a pile of stone apart in Xara's town in Ep204. Both strike it
-- with the right hand, and that hand is empty. It has a pickaxe here for as long as the struggle with the pile goes on.
-- The next scene begins with a cut, and the pickaxes are gone with it.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")
local scenes = Mod.Require("scenes.lua")

local pile, gathering = "obj_rubblePileXaraTownABlocks", "env_underneathXaraTown_return_struggle_destroyStuff.chore"
-- The pickaxe of the golem fight before, and the place of Jesse's pickaxe in the hand in Ep202's spire. Jesse strikes with
-- the same movement there.
local prop, hand = "obj_pickaxeIronA201.prop", "wrist_R"
local place, turn = { -0.014, -0.034, 0.078 }, { -90, 0, -90 }

local function give(who, pickaxe)
  AgentCreate(pickaxe, prop, Vector(0, 0, 0), Vector(0, 0, 0), AgentGetScene(who))
  AgentAttachToNode(pickaxe, who, hand)
  -- The agent keeps its place in the world as it is attached.
  AgentSetPos(pickaxe, Vector(unpack(place)))
  AgentSetRot(pickaxe, Vector(unpack(turn)))
end

-- The scenes before and after the struggle begin with a cut. This comes after the chores of a frame, and the pickaxes are
-- in the first frame of the struggle and in no other scene.
Callback_OnPostUpdate:Add(guard(function()
  local gather = Mod.Option("stone_pickaxe") and scenes.second(pile, gathering)
  for _, who in ipairs{ "Jesse", "Petra" } do
    local pickaxe = "obj_extraPickaxe" .. who
    local has = AgentExists(pickaxe)
    if gather and not has and AgentExists(who) then
      give(who, pickaxe)
    elseif has and not gather then
      AgentDestroy(pickaxe)
    end
  end
end))

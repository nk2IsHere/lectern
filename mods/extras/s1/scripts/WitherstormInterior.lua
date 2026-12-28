-- The option Hold On to Reuben. Jesse and the wither head pull at Reuben for two shots of the sacrifice, and the player
-- helps with the game's own struggle. The meter fills with each press, sinks as Reuben slips away and goes with his fall.
-- The scene plays in its own time whatever the player does.
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

local sacrifice = "env_witherstormInterior_cs_reubensUltimateSacrifice_%s.chore"
local before, scene = sacrifice:format("1"), sacrifice:format("1B")
-- The seconds of the scene at which the first of the two shots starts, at which Reuben begins to slip and at which he
-- falls, and the most that the meter can show.
local from, slip, fall, most = 1.758, 3.4, 4.189, 0.75

local name, percentage, limit = "struggle_extraReuben", "Button Mash - Current Percentage", "Button Mash - Max Percentage"
-- The parts of the prompt hang on this agent, whose place leaves room for a subtitle of two lines below them.
local prompt, place = "ui_struggle_parent", Vector(0, -2.5, 0)
-- The dialog that plays the scene, whether the struggle runs and whether its prompt has its place.
local dialog, holding, placed = nil, false, false

local function hold()
  local agent = AgentFind(name) or AgentCreate(name, "struggle.prop", Vector(0, 0, 0), Vector(0, 0, 0), Game_GetScene())
  AgentSetProperty(agent, "Struggle - Losing Allowed", false)
  AgentSetProperty(agent, "Struggle - Max Time Between Mashes", fall)
  -- The time is short, thus the meter follows the presses faster than in other struggles.
  AgentSetProperty(agent, "Chore Scrubber - Dampening Positive", 4)
  AgentSetProperty(agent, limit, most)
  Struggle_Enter(agent)
end

local update = guard(function()
  if not dialog then return end
  local controller = DlgGetCurPlaybackController(dialog)
  local time = controller and ControllerGetTime(controller) or fall
  if not holding and time >= from and time < slip and Mod.Option("hold_reuben") then
    holding, placed = true, false
    hold()
  elseif holding and time >= slip and time < fall then
    -- The game takes 0 for a meter without a limit.
    local least = math.max(most * (fall - 0.2 - time) / (fall - 0.2 - slip), 0.01)
    AgentSetProperty(name, limit, least)
    AgentSetProperty(name, percentage, math.min(AgentGetProperty(name, percentage), least))
  end
  if holding and not placed and AgentExists(prompt) then
    placed = true
    AgentSetPos(prompt, place)
  end
  if time >= fall then
    if holding then Struggle_Exit() end
    dialog, holding = nil, false
  end
end)

Callback_DialogOnExchangeBegin:Add(guard(function(file, node, instance)
  local chore = DlgExchangeGetChore(file, node)
  local played = chore and ResourceGetName(chore)
  if played == before and Mod.Option("hold_reuben") then
    -- The game waits in this function for the chore to start.
    ThreadStart(Preload_Scene, "ui_struggle", nil, 0)
  elseif played == scene then
    dialog = instance
  end
end))
Mod.EveryTick(update)

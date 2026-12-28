-- The button to mash in a struggle and its meter change with the input device. The game picks those of the keyboard or
-- of the controller as the struggle starts and keeps them, also after the player went over to the other device
-- (Q-input-struggle-prompt-fixed-at-start).
local PrismUI, Mod = ...
local guard = Mod.Require("guard.lua")

-- The scenes of the two seasons have the same parts under other names. Season Two has a copy in the scene of the game.
local parts = StruggleQTE_Enter
    and {
      key = "ui_quicktimeEvent_promptKeyboardQ.d3dmesh",
      copies = {
        { button = "ui_quicktimeEvent_struggleMash", meter = "ui_quicktimeEvent_struggleMashProgressFill" },
        {
          button = "ui_quicktimeEventInworld_struggleMash",
          meter = "ui_quicktimeEventInworld_struggleMashProgressFill",
        },
      },
    }
  or {
    key = "ui_action_promptKeyboardQ.d3dmesh",
    copies = { { button = "ui_struggle_buttonMash", meter = "ui_struggle_mashProgressFill" } },
  }
local meter = parts.copies[1].meter
local mesh = "D3D Mesh"

-- The meshes of the buttons that a struggle of Season Two can ask for. Those of Season One ask for A alone, which the
-- button has from its scene.
local buttons = { a = "Down", b = "Right", x = "Left", y = "Up" }
local prompt
if StruggleQTE_Enter then
  local enter = StruggleQTE_Enter
  local note = guard(function(agent)
    prompt = buttons[AgentGetProperty(agent, "Struggle - Mash Prompt"):lower()]
  end)
  _G.StruggleQTE_Enter = function(agent, ...)
    note(agent)
    return enter(agent, ...)
  end
end

-- The controllers of the meter that this file put in the place of the game's.
local instead = {}

local setPercent, kill = ControllerSetTimePercent, ControllerKill
_G.ControllerSetTimePercent = function(controller, ...)
  return setPercent(controller and instead[controller] or controller, ...)
end
_G.ControllerKill = function(controller, ...)
  if controller and instead[controller] then
    kill(instead[controller])
    instead[controller] = nil
  end
  return kill(controller, ...)
end

local function choreOf(controller)
  return ResourceGetName(ControllerGetChore(controller)):lower()
end

-- Plays the meter's chore `to` where the game plays `from`, at the same place.
local function swap(agent, from, to)
  for _, running in ipairs(AgentGetControllers(agent)) do
    if choreOf(running) == from:lower() .. ".chore" then
      local game = running
      for theirs, ours in pairs(instead) do
        if ours == running then
          game = theirs
        end
      end
      local controller = ChorePlay(to, 100, meter, agent)
      ControllerPause(controller)
      setPercent(controller, ControllerGetTime(running) / ControllerGetLength(running))
      kill(running)
      instead[game] = controller
    end
  end
end

Callback_OnSetInputMode:Add(guard(function(useCursor)
  for _, copy in ipairs(parts.copies) do
    if AgentExists(copy.button) and not AgentIsHidden(copy.button) then
      local props, keys = AgentGetProperties(copy.button), meter .. "Keyboard"
      if useCursor then
        props[mesh] = parts.key
        swap(copy.meter, meter, keys)
      else
        if prompt then
          props[mesh] = "ui_quicktimeEvent_promptFacebutton" .. prompt .. ".d3dmesh"
        else
          PropertyRemove(props, mesh)
        end
        swap(copy.meter, keys, meter)
      end
    end
  end
end))

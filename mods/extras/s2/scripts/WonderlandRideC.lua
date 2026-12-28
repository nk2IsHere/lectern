-- The option Iron Chips. The fourteen iron blocks of the wall in Ride C go one after the other as Jesse strikes, and
-- nothing falls from them. The emitter of the game's own breaking block, pale as iron, bursts in the place of each one.
local PrismUI, Mod = ...

local scene, letters = "adv_wonderlandRideC.scene", "ABCDEFGHIJKLMN"
local chips, enabled = "fx_extraChips%s", "Emitter - Enabled"
local shown = {}

Mod.EveryTick(function()
  if not (Mod.Option("iron_chips") and AgentExists("obj_ironBreakableARideC")) then
    if next(shown) then shown = {} end
    return
  end
  for letter in letters:gmatch(".") do
    local block, name = "obj_ironBreakable" .. letter .. "RideC", chips:format(letter)
    local visible = not AgentIsHidden(block)
    if visible then
      if AgentExists(name) then
        -- The next burst starts as the emitter is turned on again.
        if not shown[letter] then AgentSetProperty(name, enabled, false) end
      else
        AgentCreate(name, "fx_blockBreakEmitter.prop", AgentGetWorldPos(AgentFind(block)), Vector(0, 0, 0), scene)
        AgentSetProperty(name, "Emitter - Max Particles", 24)
      end
    elseif shown[letter] then
      AgentSetProperty(name, enabled, true)
    end
    shown[letter] = visible
  end
end)

-- The option Charged Creepers. Every creeper of this place is a charged one, and bursts through the effect group that its
-- agent owns as it hides. The three groups of the scene are the bursts of the horde.
local PrismUI, Mod = ...

local key = "Emitters - Effect Scale"
local larger = 2.5
local groups = { "fxg_explosionCreeper", "fxg_explosionCreeper01", "fxg_explosionCreeper02" }
for i = 1, 30 do groups[#groups + 1] = string.format("Creeper%02d", i) end

local own, on = {}, false
Mod.EveryTick(function()
  -- The script runs before its scene opens, and the scene opens with its own values.
  if not AgentExists(groups[1]) then
    on = false
    return
  end
  if on == Mod.Option("charged_creepers") then return end
  on = not on
  for _, name in ipairs(groups) do
    if AgentExists(name) then
      own[name] = own[name] or AgentGetProperty(name, key)
      -- A negative scale stands for none, 1 on the effect.
      AgentSetProperty(name, key, on and math.max(own[name], 1) * larger or own[name])
    end
  end
end)

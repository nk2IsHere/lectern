-- Stronger effects of a scene while an option is on. A script of the scene names the option, the agents that own the
-- effect groups, the first of which tells that the scene is open, and the new values by key, each from the own value.
-- A value of -1 stands for none, and the emitters then use their own.
local PrismUI, Mod = ...

return function(option, names, values)
  local own, on = {}, false
  Mod.EveryTick(function()
    -- A script runs before its scene opens, and the scene opens with its own values.
    if not AgentExists(names[1]) then
      on = false
      return
    end
    if on == Mod.Option(option) then return end
    on = not on
    for _, name in ipairs(names) do
      if AgentExists(name) then
        own[name] = own[name] or {}
        for key, value in pairs(values) do
          own[name][key] = own[name][key] or AgentGetProperty(name, key)
          AgentSetProperty(name, key, on and value(own[name][key]) or own[name][key])
        end
      end
    end
  end)
end

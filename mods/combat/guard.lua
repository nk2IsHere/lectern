-- Guards what a mod adds to the game. Such a function runs in a thread or a callback of the game, and an error in it
-- ends the game's own work there, up to a scene that never starts. A guarded function gives nil after an error, and the
-- game goes on. The error ends a thread of its own, from which the log and the Mods page have it.
-- A guarded function cannot wait for a frame, also not in a function of the game that it calls. Start a thread for that.
local PrismUI, Mod = ...

-- The errors that were raised already. A function of every frame has the same one again and again.
local raised = {}

return function(added)
  return function(...)
    local ok, result = pcall(added, ...)
    if ok then
      return result
    end
    if not raised[result] then
      raised[result] = true
      ThreadStart(function()
        assert(false, result)
      end)
    end
    return nil
  end
end

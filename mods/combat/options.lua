-- The options of the mod's page for the code of a fight.
local PrismUI, Mod = ...

return function()
  return {
    difficulty = Mod.Option("difficulty"),
    camera = Mod.Option("camera"),
    signs = Mod.Option("signs"),
    taps = Mod.Option("taps"),
  }
end

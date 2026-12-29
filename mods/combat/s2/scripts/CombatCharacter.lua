-- The enemies' side of a free fight. The game's scripts keep their attacks, their clips and their deaths.
local PrismUI, Mod = ...

if not FreeCombat then
  return
end

for _, name in ipairs({ "CombatCharacter_UpdateMovement", "CombatCharacter_Attack" }) do
  local own = _G[name]
  _G[name] = function(...)
    if not FreeCombat.Active() then
      return own(...)
    end
  end
end

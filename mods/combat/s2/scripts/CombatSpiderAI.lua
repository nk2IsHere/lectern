-- A spider in a free fight. The mod's code has its leap, and the game's scripts keep its health and its death.
if not FreeCombat then
  return
end

local function instead(name, own)
  local game = _G[name]
  if game then
    _G[name] = function(agent, ...)
      if agent.freeCombat == true then
        return own(agent, ...)
      end
      return game(agent, ...)
    end
  end
end

local function nothing()
end
instead("CombatSpider_Attack", nothing)
instead("CombatSpider_DealtDamage", nothing)
-- The function of all other fighters.
instead("CombatSpider_Damaged", function(...)
  return CombatCharacter_Damaged(...)
end)

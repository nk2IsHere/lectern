-- A spider in a free fight. The mod's code has its leap, and the game's scripts keep its health and its death.
if not FreeCombat then
  return
end

local function instead(name, own)
  local game = _G[name]
  if game then
    _G[name] = function(agent, ...)
      if agent.freeCombat then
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
instead("CombatSpider_Damaged", function(agent, weapon)
  weapon:DealDamage(agent)
end)

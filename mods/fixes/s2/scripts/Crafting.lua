-- The items of the crafting table have sizes that fit each other. The game shows each mesh at its own size, an egg of a
-- third of a slot beside a block that fills one, and a cake beside the button that is larger than the button
-- (Q-ui-s2-crafting-item-sizes).
local PrismUI, Mod = ...

-- The longest side of each mesh that is small for a slot or not a block beside the button. A slot is 1 wide.
local longest = {
  egg = 0.3, cookie = 0.31, mushroomA = 0.5, mushroomB = 0.38, snowball = 0.38, bowl = 0.47, bowlSoup = 0.47,
  skullWither = 0.5, bucketMilk = 0.55, bucketWater = 0.55, bucketEmpty = 0.55, diamond = 0.59, torch = 0.62,
  eyeSpider = 0.62, pumpkin = 0.68, fireworkStarBlue = 0.75, fireworkStarGreen = 0.75, fireworkStarMagenta = 0.75,
  fireworkStarOrange = 0.75, gunpowder = 0.75, lever = 0.75, potatoPoisonous = 0.75, sugar = 0.75, firework = 0.75,
  coal = 0.81, cocoaBean = 0.81, stick = 0.81, sugarCane = 0.81, prismarineShard = 0.81,
}
-- An item in a slot is at least this long, and the item beside the button exactly.
local least, preview = 0.6, 0.75

local scaleKey, meshKey = "Render Global Scale", "D3D Mesh"

-- The agents that show an item, those of the slots, the one that hangs over a slot and the one beside the button.
local confirm = "ui_crafting_objConfirm"
local items = {
  [confirm] = "", obj_craftingPreviewMesh = "", obj_craftingCubeBottomLeft = "", obj_craftingCubeBottom = "",
  obj_craftingCubeBottomRight = "", obj_craftingCubeMiddleLeft = "", obj_craftingCubeMiddle = "",
  obj_craftingCubeMiddleRight = "", obj_craftingCubeTopLeft = "", obj_craftingCubeTop = "",
  obj_craftingCubeTopRight = "",
}

-- The size that each of them has in its scene.
local own = {}

-- The longest side of the mesh of the file `name`, such as obj_eggCrafting201.d3dmesh.
local function sideOf(name)
  return longest[name:match("^obj_(.-)Crafting")] or 1
end

Mod.EveryTick(function()
  if not Game_ModeIsOnStack(eModeCrafting) then
    return
  end
  for agent, known in pairs(items) do
    if AgentExists(agent) then
      local mesh = ResourceGetName(AgentGetProperty(agent, meshKey)) or ""
      if mesh ~= known then
        own[agent] = own[agent] or AgentGetProperty(agent, scaleKey)
        items[agent] = mesh
        local side = sideOf(mesh)
        local size = agent == confirm and preview / side or math.max(least / side, 1)
        AgentSetProperty(agent, scaleKey, own[agent] * size)
      end
    end
  end
end)

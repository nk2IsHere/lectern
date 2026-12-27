-- S1's reticle drawn by the player's widgets in S2's look. The shipped Reticle.lua has run before this
-- file and keeps every rule and its ui_reticle scene, which stays loaded and hidden: it places the reticle on the
-- object under it, sets the object's name and the verbs of its buttons, and its chores show, fade and swap them. The
-- game's own selection runs on the hidden agents. The screen "reticle" mirrors the scene agent by agent and draws
-- each verb as S2's at its button's place, with the text alpha that fades a verb's label out. The hint dots over the selectable objects are agents of the game's 3D
-- scene, which the renderer still draws.
local PrismUI = ...

local kScreen = "reticle"

PrismUI.Replace("ui_reticle.scene")
PrismUI.Open(kScreen)
PrismUI.Set(kScreen, "scene", "season", "s1")
PrismUI.Bind(kScreen, "ui_reticle", "", "mirror", "ui_reticle.scene")

-- The preset of each verb button, under the item "verbs", for the screen to draw S2's icon of the verb. A choice of a
-- dialog can have a text and no preset, as the Look at of Soren's courtyard, and then gives its text. The wrapper calls
-- the shipped function and returns its table as it came; it makes no Lua object.
local kVerbs = "verbs"
local kButtons = {
  South = "ui_reticle_icon1",
  East = "ui_reticle_icon2",
  West = "ui_reticle_icon3",
  North = "ui_reticle_icon4"
}
local GetAvailableVerbs = ReticleVerbs_GetAvailableVerbs
if GetAvailableVerbs then
  ReticleVerbs_GetAvailableVerbs = function()
    local verbs = GetAvailableVerbs()
    if type(verbs) == "table" then
      local key, verb = next(verbs)
      while key ~= nil do
        local button = type(verb) == "table" and kButtons[verb.Direction]
        if button then
          local preset = verb.Preset
          if preset == nil or preset == "" then preset = verb.Text end
          PrismUI.Set(kScreen, kVerbs, button, preset)
        end
        key, verb = next(verbs, key)
      end
    end
    return verbs
  end
end

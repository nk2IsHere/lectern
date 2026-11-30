-- S2's dialog choices drawn by the player's widgets. The shipped DialogChoices.lua has run before this file and keeps
-- every rule and its ui_dialog scene, which stays loaded and hidden: it sets the choices' texts, shows the button set
-- of the input mode, fades the buttons and plays the timer chore whose end picks the default choice. The screen
-- "dialog" reads the scene through bindings. The cursor's clicks and the keys reach the hidden buttons as before.
local PrismUI = ...

local kScreen = "dialog"

PrismUI.Replace("ui_dialog.scene")
PrismUI.Open(kScreen)

for i = 1, 4 do
  PrismUI.Bind(kScreen, "ui_dialog_mouse" .. i, "", "agent", "ui_dialog_mouse" .. i)
  PrismUI.Bind(kScreen, "ui_dialog_controller" .. i, "", "agent", "ui_dialog_controller" .. i)
end
PrismUI.Bind(kScreen, "ui_dialog_controllerCenter", "", "agent", "ui_dialog_controllerCenter")
PrismUI.Bind(kScreen, "ui_dialog_timerBackground", "", "agent", "ui_dialog_timerBackground")
PrismUI.Bind(kScreen, "ui_dialog_timer", "", "chore", "ui_dialog_timer")
-- The fill's colour: ui_dialog_timer.chore keys it from green to red on the runtime key of the fill material's colour,
-- a key whose name the data does not hold.
for i, key in ipairs({"r", "g", "b", "a"}) do
  PrismUI.Bind(kScreen, "timerFill", key, "prop", "ui_dialog_timerFill", "#d1937ad4596f4862", i)
end

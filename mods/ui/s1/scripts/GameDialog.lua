-- S1's dialog choices drawn by the player's widgets in S2's look. The shipped GameDialog.lua has run before this file
-- and keeps every rule and its ui_dialog scene, which stays loaded and hidden: it sets the choices' texts, shows the
-- button set of the input mode, fades the buttons and plays the timer chore whose end picks the default choice. The
-- screen "dialog" reads the scene through bindings. The cursor's clicks and the keys reach the hidden buttons as
-- before.
local PrismUI = ...

local kScreen = "dialog"

PrismUI.Replace("ui_dialog.scene")
PrismUI.Open(kScreen)
PrismUI.Set(kScreen, "scene", "season", "s1")

for i = 1, 4 do
  PrismUI.Bind(kScreen, "ui_dialog_mouse" .. i, "", "agent", "ui_dialog_mouse" .. i)
  PrismUI.Bind(kScreen, "ui_dialog_controller" .. i, "", "agent", "ui_dialog_controller" .. i)
end
PrismUI.Bind(kScreen, "ui_dialog_controllerCenter", "", "agent", "ui_dialog_controllerCenter")
PrismUI.Bind(kScreen, "ui_dialog_timerBackground", "", "agent", "ui_dialog_timerBackground")
PrismUI.Bind(kScreen, "ui_dialog_timer", "", "chore", "ui_dialog_timer")
-- The timer chore turns the bar from green to red as the time runs out.
PrismUI.Bind(kScreen, "ui_dialog_timerBar", "", "agent", "ui_dialog_timerBar")

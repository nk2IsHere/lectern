-- S2's dialog boxes drawn by the player's widgets. The shipped DialogBox.lua has run before this file and keeps every
-- rule and its ui_dialogBox scene, which stays loaded and hidden: it sets the texts, shows the box, selects a button
-- and takes the result from the button the cursor or the keys press in the hidden scene. The screen "dialogBox"
-- reads the scene's agents.
local PrismUI = ...

local kScreen = "dialogBox"

PrismUI.Replace("ui_dialogBox.scene")
PrismUI.Open(kScreen)

for _, agent in ipairs({
  "ui_dialogBox_overlay",
  "ui_dialogBox_window",
  "ui_dialogbox_header",
  "ui_dialogbox_message",
  "ui_dialogBox_button1",
  "ui_dialogBox_button2",
  "ui_dialogBox_legend"
}) do
  PrismUI.Bind(kScreen, agent, "", "agent", agent)
end

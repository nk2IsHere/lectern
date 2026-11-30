-- S1's dialog boxes drawn by the player's widgets in S2's look. The shipped DialogBox.lua has run before this file and
-- keeps every rule and its ui_dialogBox scene, which stays loaded and hidden: it sets the text and the buttons, shows
-- the box and takes the result from the button the cursor or the keys press in the hidden scene. The screen
-- "dialogBox" reads the scene's agents.
local PrismUI = ...

local kScreen = "dialogBox"

PrismUI.Replace("ui_dialogBox.scene")
PrismUI.Open(kScreen)
PrismUI.Set(kScreen, "scene", "season", "s1")

for _, agent in ipairs({
  "ui_dialogBox_overlay",
  "ui_dialogBox_background",
  "ui_dialogBox_text",
  "ui_dialogBox_button1",
  "ui_dialogBox_button2"
}) do
  PrismUI.Bind(kScreen, agent, "", "agent", agent)
end

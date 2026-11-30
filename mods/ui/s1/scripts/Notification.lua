-- S1's notifications drawn by the player's widgets in S2's look. The shipped Notification.lua has run before this file
-- and keeps every rule and its ui_notification scene, which stays loaded and hidden: it sets the choice and tutorial
-- texts and plays the chores that show and hide them. The screen "ui_notification" reads the scene's agents.
local PrismUI = ...

local kScreen = "ui_notification"

PrismUI.Replace("ui_notification.scene")
PrismUI.Open(kScreen)

for _, agent in ipairs({
  "ui_notification_parent",
  "ui_notification_background",
  "ui_notification_choiceIcon",
  "ui_notification_choiceText",
  "ui_notification_tutorialIcon",
  "ui_notification_tutorialText"
}) do
  PrismUI.Bind(kScreen, agent, "", "agent", agent)
end

-- The hide chores' time: the screen slides and fades the bar out as S2's hide chore of the same length does.
PrismUI.Bind(kScreen, "choiceHide", "", "chore", "ui_notification_choiceHide")
PrismUI.Bind(kScreen, "tutorialHide", "", "chore", "ui_notification_tutorialHide")

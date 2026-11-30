-- S2's notifications drawn by the player's widgets. The shipped Notification.lua has run before this file and keeps
-- every rule and its ui_notification scene, which stays loaded and hidden. The renderer leaves the scene out. The
-- screen "notification" reads what the scene shows through bindings.
local PrismUI = ...

local kScreen = "notification"
local kText = "ui_notification_text"

PrismUI.Replace("ui_notification.scene")
PrismUI.Open(kScreen)

-- The shared text with its background: the show and hide chores of every kind fade it in and out and slide its text.
PrismUI.Bind(kScreen, "text", "text", "text", kText)
PrismUI.Bind(kScreen, "text", "node", "prop", kText, kTextNode)
PrismUI.Bind(kScreen, "text", "visible", "visible", kText)
PrismUI.Bind(kScreen, "text", "alpha", "prop", kText, "Render Constant Alpha")
PrismUI.Bind(kScreen, "text", "textAlpha", "prop", kText, "Text Alpha Multiply")
PrismUI.Bind(kScreen, "text", "textOffsetX", "prop", kText, "Text Offset", 1)
-- Its place, which the show and hide chores slide down from above the view and back up.
PrismUI.Bind(kScreen, kText, "", "agent", kText)

-- The move icon: its parent fades, one of its three variants shows by the input mode.
PrismUI.Bind(kScreen, "move", "visible", "visible", "ui_notification_movementIconParent")
PrismUI.Bind(kScreen, "move", "alpha", "prop", "ui_notification_movementIconParent", "Render Constant Alpha")
PrismUI.Bind(kScreen, "move", "controller", "visible", "ui_notification_movementIconController")
PrismUI.Bind(kScreen, "move", "keyboard", "visible", "ui_notification_movementIconKeyboard")
PrismUI.Bind(kScreen, "move", "touch", "visible", "ui_notification_movementIconTouch")

-- Each kind's last dialog node: the screen draws the icon of the kind whose node the text agent shows. A wrapper notes
-- the node and calls the shipped entry point with its arguments as they came; it makes no Lua object.
local function Remember(name, kind)
  local shipped = _G[name]
  _G[name] = function(dialogNode, ...)
    PrismUI.Set(kScreen, kind, "node", dialogNode)
    return shipped(dialogNode, ...)
  end
end
Remember("Notification_ShowChoice", "choice")
Remember("Notification_ShowTutorial", "tutorial")
Remember("Notification_ShowBranch", "branch")
Remember("Notification_ShowCodex", "codex")
Remember("Notification_ShowRelationship", "relationship")

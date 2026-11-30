-- The HUD of both seasons drawn by the player's widgets in S2's look. The shipped UI.lua has run before this file and
-- keeps every rule and its ui_overlay and ui_main scenes, which stay loaded and hidden: it fades the screen through
-- the overlay's background colour, shows the paused text and S2's menu button. The screen "hud" reads them.
local PrismUI = ...

local kScreen = "hud"

PrismUI.Replace("ui_overlay.scene")
PrismUI.Replace("ui_main.scene")
PrismUI.Open(kScreen)

PrismUI.Bind(kScreen, "ui_overlay", "", "agent", "ui_overlay")
PrismUI.Bind(kScreen, "ui_overlay_textPaused", "", "agent", "ui_overlay_textPaused")
PrismUI.Bind(kScreen, "ui_main_buttonMenu", "", "agent", "ui_main_buttonMenu")
for i, key in ipairs({"r", "g", "b", "a"}) do
  PrismUI.Bind(kScreen, "fade", key, "prop", "ui_overlay", "Text Background Color", i)
  PrismUI.Bind(kScreen, "pausedBackground", key, "prop", "ui_overlay_textPaused", "Text Background Color", i)
end

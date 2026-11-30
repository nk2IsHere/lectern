-- The subtitles of both seasons drawn by the player's widgets in S2's look. The shipped Subtitle.lua has run before
-- this file and keeps every rule and its ui_subtitle scene, which stays loaded and hidden: the engine binds the
-- subtitle's text agent, reveals its line and colours it by the speaker. The screen "subtitle" reads the agent.
local PrismUI = ...

PrismUI.Replace("ui_subtitle.scene")
PrismUI.Open("subtitle")
PrismUI.Bind("subtitle", "ui_subtitle_text", "", "agent", "ui_subtitle_text")

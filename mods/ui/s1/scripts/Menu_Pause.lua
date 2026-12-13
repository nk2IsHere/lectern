-- The pause menu in play is the player's own (docs/superpowers/specs/2026-12-13-flutter-pause-menu-design.md). The
-- shipped Menu_Pause.lua and Menu_Options.lua have run before this file and keep their globals. Menu_Open and
-- Menu_Close still pause the game, hide the paused scenes and play the menu's chores. This file replaces only the
-- builder of the list, Menu_Pause, which opens the screen "pause" in place of the game's Lua menu. A game folder
-- without the UI mod shows the game's own menu.
local PrismUI = ...

local kScreen = "pause"

-- The pause menu's scene and the templates its menus clone from stay loaded and hidden, drawn by no one.
PrismUI.Replace("ui_menuPause.scene")
PrismUI.Replace("ui_listButton.scene")
PrismUI.Replace("ui_listButtonBig.scene")
PrismUI.Replace("ui_listToggle.scene")
PrismUI.Replace("ui_listToggleBig.scene")
PrismUI.Replace("ui_listSlider.scene")
PrismUI.Replace("ui_listSliderBig.scene")
PrismUI.Replace("ui_header.scene")
PrismUI.Replace("ui_headerBig.scene")
PrismUI.Replace("ui_tooltipDisplay.scene")
PrismUI.Replace("ui_bgMusic_menuPause.scene")

-- The texts that the player's menu shows, read when the menu opens as the game's menu reads its labels.
local kTexts = {
  "header_pause", "label_resumegame", "label_settings", "label_mainmenu", "popup_mainmenu_header",
  "popup_mainmenu_message", "popup_quit_header", "popup_quit_message", "popup_settingsconfirm_header", "label_apply",
  "label_restore", "label_ok", "label_cancel", "label_controls", "label_gameplay", "label_subtitles",
  "label_subtitleSize", "label_small", "label_medium", "label_large", "label_inverty", "label_displayStyle",
  "label_standard", "label_minimal", "label_volume_master", "label_volume_music", "tooltip_volumeMaster",
  "tooltip_volumeMusic", "tooltip_subtitles", "tooltip_subtitleSize", "tooltip_invertY", "tooltip_displayStyle",
}

-- The game's prefs that the player's Settings shows and sets.
local kPrefs = {
  "Volume Master", "Volume Music", "Enable Subtitles", "Subtitle Size", "Invert Joystick", "Enable Reticle Hint Dots",
  "FX anti-aliasing", "Windowed", "Reticle - Keep Selection In Verb Gaps",
}

local function PublishPrefs()
  local prefs = GetPreferences()
  for _, key in ipairs(kPrefs) do
    local v = prefs[key]
    if type(v) == "boolean" or type(v) == "number" then
      PrismUI.Set(kScreen, "prefs", key, v)
    end
  end
end

-- Opens the player's menu in place of the game's list. S1 waits for its show chore [LOCAL S1 Menu_Pause.lua].
function Menu_Pause(player)
  for _, node in ipairs(kTexts) do
    PrismUI.Set(kScreen, "texts", node, Menu_Text(node))
  end
  PrismUI.Set(kScreen, "texts", "label_exitgame", Menu_Text("label_exitgame"))
  PublishPrefs()
  -- The length of the hide chore in seconds, which the player's menu fades out over [LOCAL S1
  -- ui_menuPause_hide.chore].
  PrismUI.Set(kScreen, "menu", "fade", 1.0)
  PrismUI.Open(kScreen)
  ChorePlayAndWait("ui_menuPause_show.chore")
end

-- The game's Menu_Pause_Main hides the current Lua menu with Menu_Hide(), which fails while no Lua menu is pushed
-- [LOCAL Menu.lua and MenuStack.lua Menu_Hide]. With no menu there is nothing to hide.
local GameMenuHide = Menu_Hide
function Menu_Hide(menu, ...)
  if menu == nil and Menu_GetCurrentMenu() == nil then
    return
  end
  return GameMenuHide(menu, ...)
end

local GameMenuClose = Menu_Close
function Menu_Close()
  PrismUI.Close(kScreen)
  GameMenuClose()
end

-- The player's menu sends these inputs. Resume Game waits while the menu opens and closes it once it is open, which
-- the frames of a bounded loop allow. A pref takes its value at once, as the game's immediate settings write it, and
-- save writes the prefs as Settings_Commit saves them [LOCAL S1 UI_Setting.lua].
local function OnPauseInput(item, action, value)
  if action == "resume" then
    local frames = 0
    while PrismUI.IsOpen(kScreen) and frames < 600 do
      Menu_Pause_Close()
      if PrismUI.IsOpen(kScreen) then
        Yield()
      end
      frames = frames + 1
    end
  elseif action == "mainMenu" then
    Menu_Pause_Main()
  elseif action == "exit" then
    EngineQuit()
  elseif action == "pref" and value ~= nil then
    local prefs = GetPreferences()
    if prefs[item] ~= value then
      prefs[item] = value
    end
    PrismUI.Set(kScreen, "prefs", item, value)
  elseif action == "save" then
    SaveLoadPreSave()
    SavePrefs()
    SaveLoadPostSave()
  end
end
PrismUI.OnInput(kScreen, OnPauseInput)

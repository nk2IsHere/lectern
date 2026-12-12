# The pause menu in play

The pause menu of both seasons is Lua: `UI.lua` opens it, `Menu_Pause.lua` builds its list and owns its open and close,
`Menu_Options.lua` builds the settings pages and `UI_Setting.lua` keeps the settings' changes until they are applied.
The facts below are read from the shipped scripts of our copy of each season, on the PC and Mac paths of their platform
checks. A season differs where a section says so.

## Opening

The input map `UI.imap` binds Escape and a pad's Start to `UI_OnButtonMenu` and the space bar (code 32) to
`UI_OnButtonPause`, the pause without a menu that shows `ui_overlay_textPaused` [LOCAL S1 UI.lua, S2 UI.lua].
`UI_OnButtonMenu` does nothing in the modes `eModeDialogBox`, `eModePaused` and `eModeCredits`. S2's also does nothing
while the loading screen shows [LOCAL S2 UI.lua]. Outside the menu mode it calls `Menu_Open`. In the menu mode S1's
closes the menu with `Menu_Pause_Close` and S2's does nothing, since S2's menu takes Escape and Start through its own
overrides (below) [LOCAL S1 UI.lua, S2 UI.lua, Menu_Pause.lua]. The menu button of the HUD, `ui_main_buttonMenu`, runs
`UI_OnButtonMenu()` too [LOCAL S1 UI.lua, S2 UI.lua].

`Menu_Open` returns while the menu opens or is open. A call while it closes opens it again once it is closed. It
then takes these steps in order [LOCAL S1 Menu_Pause.lua, S2 Menu_Pause.lua].

| step | S1 | S2 |
|---|---|---|
| Callbacks | none | `Callback_OnGamePaused:Run(true)`, which has no listener in the shipped scripts, then Crowd Play's overlay while Crowd Play is on |
| Mode | `Game_PushMode(eModeMenu)`; `eModeMenu` pauses the game (`bPausesGame = true` in `Game.lua`) | the same |
| Scenes | adds `ui_menuPause.scene` and hides each scene of `Game_GetPausedScenes()` that shows, remembering them | the same; it also hides `ui_inventory.scene` |
| Music | shows `ui_bgMusic_menuPause.scene` (`Menu_Pause_StartBGMusic`) and adds the menu's audio actor | none |
| Inputs | none | `WidgetInputHandler_SetFunctionOverride` of `OnStart`, `OnEscape` and `MenuButton` to `Menu_InputOverride`, which calls `Menu_Pause_Close` |
| List | `Menu_Pause(player)` with the player's agent name (`Game_GetPlayer`, else "Rhys"); it plays `ui_pause_background<player>.chore`, which S1's data does not hold [LOCAL S1 s1.zip], pushes the list and waits for `ui_menuPause_show.chore` | `Menu_Pause()` pushes the list and plays `ui_menuPause_show.chore` |

The show chore is 1.0 s long in S1 and 0.5 s in S2, the hide chore 1.0 s in S1 and 0.6 s in S2 [LOCAL S1 and S2
ui_menuPause_show.chore, ui_menuPause_hide.chore].

## The list

| button | label node | command | shown |
|---|---|---|---|
| Resume Game | `label_resumegame` | `Menu_Pause_Close()` | always |
| Settings | `label_settings` | `Menu_Options()` | always |
| Main Menu | `label_mainmenu` | `Menu_Pause_ReturnToMainPopup()` | S1: not in a trade-show demo or a trial; S2: not under the resource set `E3` |
| Exit Game | `label_exitgame` (`label_exitdemo` in a trial) | `Menu_Pause_Exit()` | on PC and Mac |

The header is `header_pause`. The legend gives `legend_select` on the pad's A and `legend_resumeGame` on B, which runs
`Menu_Pause_Close()`. The other buttons of the scripts (achievements, help, record, restart demo) are for consoles,
video recording and demos and do not show on PC and Mac [LOCAL S1 Menu_Pause.lua, S2 Menu_Pause.lua]. No button
restarts a chapter or an episode or shows the choices; the list is the same in every episode of a season.

`Menu_Pause_ReturnToMainPopup` asks with `UI_Confirm("popup_mainmenu_header", "popup_mainmenu_message",
"Menu_Pause_Main()")`. Its OK runs `Menu_Pause_Main`, which turns every input map off, plays the hide chore, hides the
menu, ends the scene loader and calls `SubProject_Switch("Menu", "Menu_Main.lua")` without closing the menu first.
`Menu_Pause_Exit` asks with `UI_Confirm("popup_quit_header", "popup_quit_message", "EngineQuit()")` in a licensed game
and shows the upsell in a trial [LOCAL S1 Menu_Pause.lua, S2 Menu_Pause.lua]. S1's popups are `UI_Popup.lua`, S2's
are `DialogBox.lua`.

The English texts of these popups are "Are you sure you want return to the Main Menu? All unsaved progress will be
lost!" in S1 and the same with a full stop in S2. The quit message is "Are you sure you want to quit the game and
return to the desktop? All unsaved progress will be lost." [LOCAL S1 and S2 ui_menu_english.landb]. The records hold
no node names. The pairing of these texts with their nodes is read from their wording [INF].

## Closing

`Menu_Pause_Close` returns while the menu is not open, opens or closes or while the settings' popup shows. Settings
with unapplied changes go through `Options_ExitSettings(false)` first, which may show that popup. It then clears the
menu stack, plays `ui_menuPause_hide.chore`, waits for it and calls `Menu_Close` [LOCAL S1 Menu_Pause.lua, S2
Menu_Pause.lua]. `Menu_Close` shows the hidden scenes again (S2 also `ui_inventory.scene`), removes
`ui_menuPause.scene` and waits until it is gone, stops S1's pause music, pops `eModeMenu`, turns the widgets' input
back on and, in S2, clears the three input overrides and runs `Callback_OnGamePaused:Run(false)`.

Escape and Start close the whole menu from every page of the list and the settings: S1 through `UI_OnButtonMenu` in
the menu mode, S2 through `Menu_InputOverride`. B goes back one page by each page's legend [LOCAL S1 UI.lua, S2
Menu_Pause.lua, Menu_Options.lua].

## The settings pages

`Menu_Options` builds the Settings list. Its buttons on PC and Mac in the pause menu are these [LOCAL S1 and S2
Menu_Options.lua].

| season | buttons | only in the main menu |
|---|---|---|
| S1 | Controls, Audio/Video (`Menu_AV`), Gameplay, Graphics; Crowd Play while it is on | Account Settings, Credits |
| S2 | Controls, Audio/Display (`Menu_AudioDisplay`), Gameplay, Crowd Play where it is supported, About | Save Files, Languages, Accounts |

S2's Audio/Display page holds two buttons more: Adjust Brightness (`Menu_Gamma`) and Advanced Display, which opens
`Menu_Graphics`. S2's Graphics page leaves out Render Quality, ambient occlusion, depth of field and bokeh on a Mac
(`IsPlatformMac`). Controls shows the season's controls diagram in both seasons.

Each row writes one pref of `GetPreferences()`.

| page | row | pref | S1 | S2 |
|---|---|---|---|---|
| Audio | Master Volume, Music Volume | `Volume Master`, `Volume Music` | at once | at once |
| Audio | Display Subtitles, Subtitle Size | `Enable Subtitles`, `Subtitle Size` | on Apply | on Apply |
| Audio | Brightness (S1) | `Brightness` | at once | not a row |
| Display | Full Screen | `Windowed` (inverted) | on Apply, on the Graphics page | at once |
| Display | Resolution | `Window Size` and `Fullscreen Size` | on Apply | on Apply, with the popup |
| Gameplay | Invert Y Axis, Reticle Hint Dots | `Invert Joystick`, `Enable Reticle Hint Dots` | on Apply | on Apply |
| Graphics | Texture Quality (S1), Anti-Aliasing | `Texture Quality`, `FX anti-aliasing` | on Apply | at once |
| Graphics | Render Quality, ambient occlusion, depth of field, bokeh (S2 off a Mac) | `Render Quality`, `Render - HBAO Platform Preset`, `Render - DOF Quality`, `Render - Bokeh Quality` | not rows | at once |

A slider writes its pref at once in both seasons (`ListSlider.immediate`, S2's `Slider.immediate`). S1's toggles wait
for Apply. S2's toggles wait unless their `Menu_Add` passes the last argument, true [LOCAL S1 UI_ListSlider.lua,
UI_ListToggle.lua, S2 UI_Slider.lua, UI_ListToggle.lua, Menu_Options.lua].

## Apply and Restore

`UI_Setting.lua` keeps two tables. `Settings_Set(key, value)` records the first value of a key as its original and
each value as its change. `Settings_Commit` writes each changed value into the prefs, logs it, clears both tables and
saves the prefs (`SavePrefs`, inside `SaveLoadPreSave` and `SaveLoadPostSave` in S1). `Settings_Revert` writes each
original value back and clears both tables. `Settings_IsDirty` compares the two values of a key, or of every key
[LOCAL S1 and S2 UI_Setting.lua].

`Options_ApplySettings` commits and `Options_RestoreSettings` reverts. Each then pops the page when its argument is
true. S2's also refreshes Crowd Play's overlay and puts back its own copy of Crowd Play's prefs [LOCAL S1 and S2
Menu_Options.lua].

`Options_ExitSettings` is the way back from Settings and from S2's pages. It asks with `UI_Confirm(
"popup_settingsconfirm_header", "popup_settingsconfirm_message", <apply>, <restore>, "label_apply",
"label_restore")`, whose buttons are Apply and Restore. S1 asks whenever a setting is dirty and pops the page without
a question otherwise. S2 asks only when `Window Size` is dirty and applies the changes without a question otherwise
[LOCAL S1 and S2 Menu_Options.lua]. The message is "You have changed your settings. Save these changes?" in S1 and
"You have changed your resolution settings. Save these changes?" in S2, each with two spaces after the first sentence,
and the buttons read "Apply" and "Restore" [LOCAL S1 and S2 ui_menu_english.landb]. The pairing of the messages with
`popup_settingsconfirm_message` is read from their wording, as above [INF].

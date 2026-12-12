# Our pause menu in play, with Apply and Restore in Settings

Release 0.4.7 replaces the game's Lua pause menu in play with our own Flutter menu in both seasons. Settings gets
Apply and Restore in the main menu and in play. The game's own pause menu is traced in
[pause-menu](../../formats/telltale/pause-menu.md); this spec cites that page for every fact about the game.

## The problem

In play the pause menu today is the game's Lua menu, mirrored agent by agent by the UI mod's screen `menu`
(`menu_screen.dart`, `menu_layout.dart`, `menu_page.dart`). The game owns the focus and the values. The player's own
options are injected into its pages by `mods/base/settings_rows.yml` (`menu_player_rows.dart`, `UiPlayerRows`) and the
Developer entry by `UiDeveloperEntry`. Hover and selection pass through the game's hidden widgets: the pointer map moves
the game's cursor into a hidden agent under a drawn row. The owner's dump `owner-1212-dump4-1` (S1, Settings,
Audio/Video, 341.4 s) shows the result: the pointer over Music Volume selects nothing. The pages are also a mix of two
menus: the game's pages (Controls, Audio/Video, Gameplay, Crowd Play, About) beside our rows, which hold different
options and labels from the main menu's Settings.

## Decisions

- The pause menu in play is ours in both seasons: a list of Resume Game, Settings, Main Menu and Exit Game, and
  Developer with Enable Developer Options, drawn by the kit in S2's look at the place of today's list.
- Settings in play is the main menu's Settings screen with the same tabs and rows, built by the same code. One source
  gives every option, in the main menu and in play. The Game tab, which converts and removes episodes, shows in the
  main menu only.
- The game's actions run the game's own Lua: `Menu_Pause_Close` for Resume Game, `Menu_Pause_Main` for Main Menu and
  `EngineQuit` for Exit Game. The game's `Menu_Open` and `Menu_Close` keep the pause mode, the hidden scenes, S1's pause
  music, S2's input overrides and the chores' timing.
- Settings gets Apply and Restore. A changed value takes effect and is saved at once, as today. Restore sets back every
  value that changed since Settings opened or since the last Apply, on every tab. Apply keeps the changes and starts a
  new set. Leaving Settings with changes asks with the game's popup: Apply, Restore, or Escape to stay on the page.
- The game's Lua menu code stays in the game's data and runs its definitions as before. Only the UI mod's module file
  replaces the builder of the list. A game folder without the UI mod, or a mod that drops that replacement, shows the
  game's own menu.

## The game side

Each season's module file `mods/ui/s<n>/scripts/Menu_Pause.lua` is rewritten. The shipped `Menu_Pause.lua` and
`Menu_Options.lua` have run before it and defined their globals. The module file then does these things.

- It replaces the global `Menu_Pause`, the builder of the list, which `Menu_Open` calls. The replacement plays
  `ui_menuPause_show.chore` as the shipped builder does (S1 waits for its 1.0 s, S2 does not), pushes no Lua menu and
  opens the PrismUI screen `pause` with the season and the list's buttons. The buttons follow the shipped rules: Main
  Menu and Exit Game show on PC and Mac in a licensed game outside a demo, which is the port's case.
- It answers the screen's inputs with `PrismUI.OnInput("pause", …)`.

| input | Lua | notes |
|---|---|---|
| `resume` | `Menu_Pause_Close()` in a thread | Waits while the menu opens, then closes it. The exe drops a second Escape during S1's 1.0 s show chore; our list takes the press and the close follows the open. |
| `mainMenu` | `Menu_Pause_Main()` | After our confirm popup. |
| `exit` | `EngineQuit()` | After our confirm popup; the player closes the session and quits, as today. |
| `pref`, `<key>`, `<value>` | `GetPreferences()[key] = value` | The game's immediate write, which runs the prefs' key callbacks, such as S1's brightness and the volumes. |
| `savePrefs` | `SavePrefs()`, inside `SaveLoadPreSave` and `SaveLoadPostSave` in S1 | As `Settings_Commit` saves. Sent once the changes stop for 0.6 s, as the main menu writes the prefs. |

The screen's inputs are extension ops of the UI mod. Routes record them and replays give them back, as for every
screen of an extension today. The game's own Escape path stays: S1's `UI_OnButtonMenu` and S2's `Menu_InputOverride`
close the menu on Escape and Start, which the headless probes (`probe_human.dart`) and old routes use.

`Settings_IsDirty()` stays false since our Settings does not call `Settings_Set`. `Menu_Pause_Close` therefore shows no
game popup. `Menu_ClearStack` runs on an empty stack, which Phase 2 checks first in `pause_test.dart`.

## The player side

The screen `pause` is drawn by the UI mod's screens package (`mcsm_ui_mod_screens`, `lib/src/play/pause_screen.dart`)
with the kit's own widgets: the list buttons of the main menu (`UiListButtonLook` at today's place, 135 and 190
reference pixels), the popups (`UiPopup`) and the settings screen (`UiSettingsScreen`). The player gives the screen
what the mod cannot know through one registry in `mcsm_ui`, `UiPauseHost`.

- `settings`: builds the `UiSettingsPage` of Settings in play, path "Paused / Settings".
- `developer`: opens today's developer page. The list shows Developer with Enable Developer Options.
- `texts`: the season's own texts of the list and the popups (`header_pause`, `label_resumegame`, `label_settings`,
  `label_mainmenu`, `label_exitgame`, `popup_mainmenu_*`, `popup_quit_*`, `popup_settingsconfirm_*`, `label_apply`,
  `label_restore`), read from the session as the main menu reads them.

`settings_tabs.dart` builds its tabs over an interface, `SettingsSource`, in place of `GameMenuState`. The main menu's
source writes the prefs into every season's store, as `GameMenuState.setPref` does today. The source in play
(`play_settings.dart`) writes a game pref with the `pref` op above and the other seasons' stores as the main menu does.
It writes a player option through the launcher's options, as today's rows in play do. A row whose change does not take
effect in a running episode says so in its description; Phase 2 checks each row in play.

### Input

The screen takes the keys, a pad and the pointer itself while it shows, as the main menu does. The game receives
none of them.

| input | list | Settings |
|---|---|---|
| Arrows, W and S, the d-pad, the left stick | move the focus | move the focus, step a value |
| Enter, Space, A, a click | press | press |
| Escape, Backspace, B | Resume Game | back one page; with changes, the Apply popup |
| Q and E, the shoulder buttons | none | switch tabs |
| A pad's Start | Resume Game | Resume Game; with changes, the Apply popup first |
| The pointer | over a button, focuses it | over a row, focuses it; the bar, the box and the check take clicks and drags |
| The wheel | none | scrolls the list |

The OS pointer shows over the screen and the game's cursor hides, as for `UiPlatformPointer` screens today. The press
that opened the menu does not act on it: the screen acts on presses that start while it shows. The hint line of the
list gives Select and Resume (mockup 1).

### Look and timing

The menu fades in over 120 ms over today's shade, as today's list does. Resume Game fades it out over the game's hide
chore, 1.0 s in S1 and 0.6 s in S2, while the game's foreground fades in. The game takes input again when `Menu_Close`
ends, as in the exe. The list, Settings and the popups are the same widgets in both seasons; the texts are each
season's own.

## Apply and Restore

`SettingsChanges` (in `mcsm_ui`, `settings_changes.dart`) holds the value of each setting before its first change since
Settings opened or since the last Apply. A setting is any row with a value: the game's prefs, the player's options, the
audio output, the window mode, the key bindings as one whole set and the update check. Buttons that act, such as
Brightness Setup, the Game tab's conversion and removal and Check for Updates, are not settings. A value changed back to
its first value leaves the set.

| action | result |
|---|---|
| A change | Takes effect at once and is saved at once, as today. |
| Apply | Clears the set. Nothing else changes, since the values are already saved. |
| Restore | Sets each value of the set back to its first value, saves it and clears the set. |
| Back from Settings with an empty set | Leaves at once. |
| Back from Settings, or Resume Game, with changes | Shows the popup "Apply Changes" with the season's message, Apply and Restore. Escape and B close the popup and stay on the page. |

The popup takes the game's own nodes: `popup_settingsconfirm_header`, `popup_settingsconfirm_message` ("You have
changed your settings. Save these changes?" in S1), `label_apply` and `label_restore`. S2's message speaks of the
resolution only. S2's Settings therefore takes S1's message. The main menu takes the message of its look's season.

While the set holds changes, the foot of the panel shows a line such as "2 settings changed" and the buttons Restore
and Apply, inside the panel's frame at the inset of its texts (mockups 4, 5 and 7). Down from the last row focuses
Restore, Left and Right move between the two and Up goes back to the last row. The pointer focuses them as it does a
row. While one of them has the focus, the panel lists the changes, as "Subtitle Size: Medium to Large" (mockup 5).

The exe asks on leaving whenever a setting waits for Apply in S1 and only for a new resolution in S2
([pause-menu](../../formats/telltale/pause-menu.md) "Apply and Restore"). Our rule is S1's rule for every setting in
both seasons, the main menu included. Both exes keep a change unsaved until Apply, while ours saves at once and Restore
undoes it. The result for the player is the same. A crash in Settings keeps the shown values.

## What goes

- The screen `menu`'s mirror of `ui_menuPause` and its layout: `menu_screen.dart`, `menu_layout.dart`, `menu_page.dart`,
  `menu_inputs.dart`, the module files' `tab` and `step` inputs, the Escape wrappers of both module files and the
  `inputs` binding of the menu. The popups of play (`popup_look.dart`, `legend_popup.dart`) stay for the game's other
  popups, such as the offline popup at an episode's end.
- `mods/base/settings_rows.yml`, its declaration subject (`DeclaredSettingsRow`, `settingsRowsOf`), `UiPlayerRows`,
  `menu_player_rows.dart` and the player's rows in play (`player_stack.dart`). The rows themselves
  (`mouseSensitivityRow`, `uiMsaaRow`) stay in the tabs.
- `UiDeveloperEntry` and its key and pointer glue: Developer is a list button.
- `UiHurry` and the in-play tab switch times, once nothing else uses them.
- The decision "The player's rows in the settings in play" in `decisions.md`, which this spec replaces with "Our pause
  menu in play". The decision "Escape goes back one page in the pause menu" stays and holds for our menu.

## What stays

- The game's `Menu_Pause.lua`, `Menu_Options.lua`, `UI_Setting.lua`, `UI.lua` and their chores and scenes, with
  `Menu_Open`, `Menu_Close`, `Menu_Pause_Close` and `Menu_Pause_Main` as shipped. `ui_menuPause.scene` is still added
  and hidden, which `pause_test.dart` and the probes check.
- S1's pause music (`ui_bgMusic_menuPause.scene`).
- The developer page and its tools.

## Differences from the exe

These go into the release notes and `docs/areas/player.md`. The game state and timing of a pause stay the exe's: the
pause mode, the scenes hidden, the music and the chores. The differences are in the menu only.

- The list and Settings are ours in S2's look; the exe draws the game's menus on its dirt background.
- Settings holds our tabs and rows. The game's Crowd Play and About pages are not in play, as Crowd Play is hidden
  everywhere and About is in the main menu. S2's Adjust Brightness is our Brightness and Brightness Setup.
- Leaving Settings with changes asks in both seasons, as S1 does.
- Escape goes back a page (the decision of 2026-12-07).
- A Resume Game during S1's 1.0 s show chore closes the menu once it is open, where the exe drops it.

## Routes and snapshots

Routes recorded before 0.4.7 replay their Escape and Start presses through the game's own path, which still opens and
closes the menu. Their clicks and keys on the old menu's rows do nothing now. A route that changed a setting or left
through Main Menu in the old menu replays differently from that moment. The corpus runs are made by the probes, which
open and close the menu with Escape only; their fingerprints are expected unchanged.

## Landing steps

1. `SettingsSource`: `settings_tabs.dart` over an interface, the main menu's source over `GameMenuState`. No change of
   behaviour; the settings tests pass.
2. `SettingsChanges` with the panel's foot and the leave popup in `UiSettingsScreen`, wired in the main menu. Tests in
   `settings_test.dart` for keys, a pad and the pointer on Restore and Apply and for the popup's three answers.
3. The game side: both module files, `PrismUI.OnInput("pause", …)` and a Lua test in `pause_test.dart` that opens the
   menu, sets a pref, saves, resumes during S1's show chore and returns to the main menu.
4. The screen `pause`, `UiPauseHost` and the source in play. The owner's moment of `owner-1212-dump4-1` (S1, Settings,
   Audio, the pointer over Music Volume) is checked on a fresh run at the same scene, since the old route's presses
   were made on the old menu.
5. The removals of "What goes" and the docs: `player.md` ("Presentation, menu and reticle screens", "Settings"),
   `runtime.md` (the UI mod), `decisions.md`, `features.md` if the pause menu is listed, the release notes of 0.4.7.
6. A play check on the Mac in each season with the keys, a pad and the mouse: open, each button, each tab, a change,
   Apply, Restore, the leave popup's three answers, Main Menu, Exit Game and Developer. Then the gate and D1; the
   corpus once, at the end of 0.4.7's changes.

## Open questions for the owner

1. Apply and Restore with changes saved at once and undone by Restore, as above, or changes held unsaved until Apply,
   as the exes do. The first keeps today's writes; the second loses the shown values in a crash.
2. The popup on leaving Settings after any change, in both seasons (S1's rule), or only after a change of the window
   (S2's rule of a resolution), with every other change applied without a question.
3. The place of Apply and Restore at the foot of the panel (mockups 4, 5 and 7). A pad reaches them by Down from the
   last row; a pad's View button for Restore is possible as a second way.
4. Restore of a tab to its defaults, beside Restore of the changes. Controls already has Reset to Defaults for the key
   bindings. Not in this round unless wanted.
5. Main Menu Look in Settings in play. It changes only the main menu; the spec keeps it for one source of rows.

# The UI survey for the Flutter UI (U0)

This survey covers step U0 of the [UI plan](../../../docs/superpowers/specs/2026-11-29-flutter-ui-plan.md) for the
[UI design](../../../docs/superpowers/specs/2026-11-29-flutter-ui-design.md). It lists the UI modules and `ui_*` scenes
of both seasons, the entry points the game's logic calls, the split of logic and presentation, the S2 assets the look
needs, a proposal for `PrismUI`'s calls and the list of screens per plan step. Facts come from the decompiled views of
the shipped bytecode, the converted scenes and props and our runtime's code, all `[LOCAL]` unless tagged otherwise.

## Files

| file | content |
|---|---|
| [modules-s1.md](modules-s1.md), [modules-s2.md](modules-s2.md) | every UI module: lines, globals and locals, wrap class, screen, step, entry points with their caller count, input maps, engine names our runtime does not bind |
| [functions-s1.md](functions-s1.md), [functions-s2.md](functions-s2.md) | per module of a screen: its UI agents, scenes and chores, text ids, input map functions, registered callbacks, and per function its callers and its presentation, logic, input and wait calls |
| [layout-s2.md](layout-s2.md) | each S2 UI scene that a screen takes: its agents' parents, places, sizes, textures and text props |
| [scenes.md](scenes.md) | every `ui_*` scene: episodes that hold it, screen, step, the Lua and data that mention it, agents, textures, fonts |
| `scan.py` | the module index: functions, their engine calls, scenes, chores and callers across the season's scripts, flows, dialogs, chores, props and scenes |
| `scenes.py` | the `ui_*` scenes of each episode and the Lua and data strings that mention them |
| `layout.py` | each `ui_*` scene's agents: parent, place, meshes and their textures, the Text props and handles of the prop chain, button commands |
| `report.py` | the tables above and the module and scene assignment to screens and steps |

The indexes are in `$MCSM_DATA/evidence/ui-survey/` (`<season>-modules.json`, `<season>-scenes.json`,
`<season>-layout.json`; S2's layout from Ep201, S1's from Ep101). To make them again, extract the Lua strings of the
season's data with `rg` (the pattern is in `scan.py`'s doc), list the names our runtime binds (the quoted names in
`packages/mcsm_game/lib` and `packages/mcsm_runtime/lib`), then run `scan.py`, `scenes.py`, `layout.py` and
`report.py`.

## Result in short

- S1 has 110 UI modules (27,700 lines of decompiled Lua) and 74 `ui_*` scenes (72 in every episode, `ui_airBubbles`
  in Ep108 and `ui_harperVR` in Ep107). S2 has 131 UI modules (49,600 lines) and 82 `ui_*` scenes, the same in every
  episode.
- The game's logic depends on the state of its UI scenes in most UI modules, not only on their Lua. The dialog
  choice timer is the controller of the UI chore `ui_dialog_timer`, time-scaled to the choice's length. The
  default pick fires when that controller ends, in both seasons. A choice's result waits for the press chore of the
  chosen button. Death reloads only after its close chore. S2's opening credits and previously on are animated by
  cutscene chores of 3D scenes. 56 S2 modules and 49 S1 modules read UI agents, UI chore controllers or UI scene states for values
  their logic uses (the "tangled" class below).
- Function-by-function replacement after the shipped module loads reaches only globals. Of S2's 131 modules, 29 keep
  all presentation in globals, 15 keep it in locals behind thin globals, 57 mix logic and presentation in one
  function or behind one local and 30 have no presentation. S1: 23, 13, 49 and 25.
- The game's menus are data: every menu of both seasons is built by `Menu_Add(<widget class>, id, label id, command)`
  over the widget framework (`MenuStack`, `Widget`, `UI_ListButton`, `UI_ListToggle`, `UI_ListSlider`, `UI_Legend`,
  ...). The framework's classes and functions are globals. The mod can replace the framework and leave every
  `Menu_*` module running unchanged.
- Input reaches UI modules through Lua globals only: input map events call `mScriptFunction` globals (32 S2 maps, 31
  S1), buttons run their `Button - Command` string and engine callbacks call functions by name
  (`SubtitleSetCreateCallback("Subtitle_OnCreate")`, `DlgAddCallbackChoicesAvailable`). A Flutter input can become a
  route event that calls the same global with the same arguments.
- Recommendation (a decision for the coordinator and the owner, see "Replacing presentation"): the sim keeps loading
  and ticking the `ui_*` scenes as now, without drawing them. The mod's Lua wraps the modules' global entry points,
  and the UI model reads the rest from the headless UI agents (texts, visibility, chore progress). This keeps every
  logic value of the routes as it is. The corpus then need not move for logic. Removing the UI scenes from the sim, as
  decision 1 says, means our runtime must answer 91 (S1) and 98 (S2) engine functions on UI agents and chores that no
  longer exist.

## How the UI modules work

- A module owns one or more `ui_*` scenes, mostly by a `local kScene = "ui_<name>"` at its top. It adds the scene
  (`SceneAdd`, `MenuUtils_AddScene`), preloads it on each game scene open (`Callback_OnGameSceneOpen:Add(...)` with
  `Preload_Scene`), shows and hides it (`SceneHide`) and removes it (`SceneRemove`).
- A UI scene's agents are quads with UI meshes (`meshes/ui_*.glb`, one texture each, alpha blend) and text agents.
  The scene's camera `cam_ui*` is at z 41 with Field of View 20, a vertical 15 degrees
  ([dialog](../../../docs/formats/telltale/engine-api/dialog.md)). A UI unit is 1/5.3977 of the half screen height:
  x from -9.596 to 9.596 at 16:9, y from -5.398 to 5.398, y up. S2's dialog button 2 at (2.53, -4.05) is drawn at
  (1213.11, 134.83) of 1920 by 1080 ([s2 frame](../../../docs/formats/s2/frame.md)).
- Texts: `Text String` (`kText`) holds literal text, `Text Dialog 2.0 Node Name` (`kTextNode`) a node of a dialog
  (`ui_episode.dlog` and others) whose localised line the engine shows. `Text Font`, `Text Scale`, `Text Width`,
  `Text Leading`, `Text Color` and `Text Reference Screen Size` (1920 by 1080) come from the agent's prop chain.
- Open and close animations are chores. A scene agent's `UI Scene - Chore Open` and `UI Scene - Chore Close` props
  name them; buttons name `Button - Chore Press`, `- Chore Select`, `- Chore Deselect`; other chores are literal
  (`ui_notification_choiceShow`). UI sounds play from these chores' sound tracks and from `Button - Sound Press` and
  `Button - Sound Select`.
- Modes: modules push game modes (`Game_PushMode(eModeDialog)`, `eModeDialogBox`, `eModeMenu`); a mode with
  `bPausesGame` pauses the scene. The pause menu hides the paused 3D scenes.
- Callbacks are `Callback()` objects in globals (`Callback_OnSetInputMode`, `Callback_DialogOnChoicesShown`, ...).
  Modules add local functions to them at load.

## Replacing presentation after the shipped module loads

The design has the mod load the shipped module and replace its presentation functions with `PrismUI` calls. In Lua
5.2.3 the mod can reach:

- every global function and every function in a global table (`ListButton:Initialize`, `Menu_Add`);
- a local function only through a global closure that captures it as an upvalue, with `debug.getupvalue` and
  `debug.setupvalue` (`prismarine_lua`'s debug library has both and the engine keeps `debug`); a local captured by
  no global and added only to a `Callback` object is reachable through that object's list;
- every engine call of the module's chunk by loading the chunk with its own environment (`load(bytes, name, "b",
  env)`). All functions of a chunk share its `_ENV` upvalue. An environment table whose `__index` falls back to
  `_G` and whose `__newindex` writes to `_G` sees each engine call of that module and no other's.

The wrap class of each module is in the module tables:

| class | S1 | S2 | meaning |
|---|---|---|---|
| globals | 23 | 29 | every function with presentation calls is a global; replace those globals |
| thin-globals | 13 | 15 | presentation is in locals and the globals that reach them make no logic call; replace the globals whole |
| tangled | 49 | 57 | a function mixes logic calls with presentation, directly or through a local; replacing it means writing its logic again |
| none | 25 | 30 | no presentation call |

The class is computed from calls only (`scan.py`'s `wrap_class`) and is a guide. Notification is "tangled" by one
preference read: `Notification_ShowChoice` shows only while `Enable Reticle Hint Dots` is set.

Wrapping is not enough where the logic reads the UI back:

- Timers on UI chores: DialogChoices and S1's GameDialog (`ui_dialog_timer` as the choice timer, the default pick on
  its end), PanicMeter (`ui_panicMeter_timer` and `ui_dialog_timer`), Drag (press and hold, nine time-scale calls),
  Peek, QuickTimeEvent_UI and StruggleQTE (prompt durations from controller lengths), Inventory, Health.
- Waits on UI chores before logic: DialogChoices (`DlgSelectChoice` after the press chore), Death (`SaveLoad_AutoLoad`
  after the close chore), TitleCard, Menu_Main, Menu_Saves, Menu_EndEpisode, Credits, DialogBox.
- Hit tests and layout read back: `Buttons_OnPress(event, scene)` with the agent under the cursor (DialogChoices,
  Crafting, UI), `AgentGetSelectionSize` (the choice panel moves up by the subtitle's height), `TextGetExtents`
  (Notification's background width), `AgentGetPos` and `AgentGetWorldPos` of UI agents (Crafting, Build, QTE
  connectors).
- Random numbers from the shared generator: Menu_Stats (made-up percentages, 7 call sites), ChoiceStats (images),
  SeasonStats, BlockBuilding, Menu_SaveFileCreator, CrowdPlay. Lua's `math.random` is the engine's xorshift shared
  with the logic ([lua-runtime](../../../docs/formats/telltale/lua-runtime.md)). A screen that stops drawing these
  numbers changes every later random draw.
- Logic modules outside the UI modules that open UI scenes or play UI chores themselves (below).

Three ways remain, in order of preference:

1. Headless UI scenes (recommended). The sim loads, ticks and snapshots the `ui_*` scenes as now; the renderer skips
   them. The mod wraps the modules' global entry points and the widget framework to feed the UI model. Screens whose
   state is in locals read it from the headless agents through bindings declared by the mod (an agent's text,
   visibility, a chore controller's time and length). Logic stays exact by construction and no engine function needs
   a stand-in. Cost: the UI scenes' CPU work stays (today's cost); decision 1 changes from "no `ui_*` scene runs" to
   "no `ui_*` scene is drawn".
2. An environment shim per module: each shipped UI chunk loads over its own environment whose presentation calls go
   to the UI model, with stand-ins for scenes, agents and controllers. The UI modules use 311 engine names in S1 and
   390 in S2; 91 and 98 of them act on scenes, agents, chores, text, cameras or sound (the scan's
   presentation pattern). Each needs a stand-in with the shipped
   answers (controller lengths from the chores, selection sizes, hit tests).
3. Global overrides that write the logic again in our Lua. Exact only where the logic is small; not for the
   tangled modules above.

### Logic modules that drive UI scenes

These are not UI modules and the mod must leave their logic alone:

- S1: CombatPlayer and CombatJesse (`ui_combat`, `ui_reticle`), TheEnd (`ui_fryingPan`), WildernessMine
  (`ui_openingCredits`), BadlandsTownExcavated (`ui_harperVR`), VillagePyramidBeacon (`ui_nextTimeOn`), GameOverrides
  and MenuBoot (`ui_debug`), AppleTVTouchPad (`ui_main`); flows of Ep103 to Ep108 for `ui_airBubbles`, `ui_health`,
  `ui_inventory`, `ui_overlay`, `ui_reticle`, `ui_struggle` and `ui_subtitle`.
- S2: CombatPlayer (`ui_combat`), CaveWonders205, PrisonMaze, UnderneathTower and Ep202's BeaconTownDamaged
  (`ui_fryingPan`), SeaTempleInteriorCenter and BeaconTownDamaged (`ui_notification`), GameTimer (`ui_overlay`),
  ChoreUtilities (`ui_dialog`), TVRemoteManager (`ui_main`); flows for `ui_fryingPan`, `ui_inventory`,
  `ui_notification`, `ui_panicMeter`, `ui_reticle` and the five `ui_credits20x` flows for `ui_menuEndOfEpisode`.
- Cutscene chores of 3D scenes animate text agents with `ui_` names inside the 3D scenes (S2's opening credits
  `ui_creditsOpening_*` in `adv_underneathTower`, `adv_prisonMaze`, `adv_beaconTownTwisted`, `adv_underneathXaraTown`).
  These are 3D scene agents; the design keeps text drawn in 3D scenes.

## Key modules

Entry points list the globals that code outside the UI modules calls, with the caller count from
[modules-s2.md](modules-s2.md) and [modules-s1.md](modules-s1.md).

### Notification (U1's proof)

- S2 `Notification` (214 lines): `Notification_ShowChoice` (44 callers), `_ShowTutorial` (22), `_ShowBranch` (28),
  `_ShowMoveIcon` (2), `_HideMoveIcon`, `_IsShowing`; also `_ShowCodex`, `_ShowRelationship`, the `_Hide*` set and
  `Notification_Hide`. Callers are flows, `ui_episode.dlog` script nodes and chores, with a dialog node name of
  `ui_episode.dlog` as the text (`"branch_story…"` 52 times, `"choice_theyRemember"` 28).
- Arguments: `(dialogNode, delay, duration)`; `duration` defaults to 6 s and 0 means "until hidden"; `delay` waits
  before showing. Six kinds (`eNotificationType`): Choice, Tutorial, Branch, Move, Codex, Relationship.
- Logic that stays: the pref `Enable Reticle Hint Dots` gates Choice; one thread per kind, killed and restarted on a
  new show; one text agent is shared and a text kind waits while another holds the lock; `mNotificationShowing` answers
  `Notification_IsShowing`. `Notification_HideRelationship` hides Codex (shipped behaviour, kept).
- Presentation: `ui_notification` scene (added on first show, three frames waited), the show and hide chores per kind
  (`ui_notification_<kind>Show` and `Hide`, waited before the hide functions run), `ui_notification_backgroundWidth`
  paused at the text's width fraction (`TextGetExtents` over `Extents Max`), the move icon's three variants by input
  mode, `ui_notification_smallScreen`.
- All presentation is in locals (`ShowNotification`, `HideNotification`, `ShowTextNotification`), reached from the
  globals. The hide path waits on the hide chore before it clears the text and the lock. A wrapper that drops the
  chore changes the timing of the next notification.
- S1 `Notification` (110 lines): `Notification_ShowChoice` (90 callers), `_ShowTutorial` (38), `_HideTutorial`,
  `_HideChoice`, `Notification_Hide`; two kinds, the same structure.
- Proposal: with headless scenes, wrap the globals to publish `{kind, node, delay, duration}` and bind the screen's
  visibility to the kind's show and hide chore controllers. Without them, the globals are replaced whole and the 6 s
  default, the lock and the chore lengths (`ui_notification_*Show` and `Hide`) are written again.

### Dialog choices: S2 DialogChoices, S1 GameDialog

- Entry points: `Dialog_OnChoicesAvailable(dialogID)` (registered with `DlgAddCallbackChoicesAvailable`),
  `Dialog_OnChoicesNode`, `Dialog_OnCancelChoice` (engine callbacks), `Dialog_ActivateChoice(index)` (each button's
  command, `"Dialog_ActivateChoice( 2 );"`), `Dialog_ActivateDefaultChoice` (AutoPlay), the `Dialog_On*` input map
  functions (`DIALOG.imap`).
- Logic: the visible choices and their order (`Choice - Index`, the default moved to slot 4, the two-choice layout by
  input mode and the `Dialog Choices - Cursor UI Use List Layout` pref), the default and exit choices, delayed and
  interrupting choices, pre-selected choices, the timer length from the choices node's `Choices - Timer` or the
  dialog's idle controller, the event log events `Dialog Choice`, `Dialog Choice Time` and `Dialog Choice Timeout`, the
  wait for the speaking subtitle before `DlgSelectChoice`, crowd play.
- Presentation: `ui_dialog` (mouse, controller and touch button sets of 4, a 3-choice variant, timer bar, crowd play
  tallies), `ui_dialog_<set>Show`, `Hide`, `Press`, `Unpress`, `OutOfTime` chores, the panel moved up by the
  subtitle's height.
- Tangled: `ActivateChoice` and the timer thread are locals that mix both. The choice text per slot comes from
  `AgentSetProperty(<button>, "Text String", text)`, `"..."` for a hidden default.

### Subtitles (both seasons)

- The engine calls `Subtitle_OnCreate(id)`, `_OnDestroy`, `_OnBeginSequence`, `_OnEndSequence` by name. OnCreate binds
  the text agent `ui_subtitle_text` to the subtitle (`SubtitleBindDisplayAgent`), sets its text and the speaker's
  `Speaker - Subtitle Color`; the engine reveals the text at `Text Playback Speed` 2.
- Prefs: `Enable Subtitles`, `Subtitle Size` (a paused chore `ui_subtitle_textScale`), the logic agent's
  `Subtitles - Force Off` and `- Force On`.
- `Subtitle_GetCurrentID`, `Subtitle_Wait` and `Subtitle_GetSelectionHeight` are read by DialogChoices and flows.

### Menus (U2 and the pause menu)

- Every menu is built in a `Populate` function by `Menu_Add(class, id, labelId, command)`; Menu_Pause adds `Header`
  `header_pause`, `ListButton`s `label_resumegame` (`Menu_Pause_Close()`), `label_settings` (`Menu_Options()`),
  `label_mainmenu` (`Menu_Pause_ReturnToMainPopup()`), the exit button and `Legend` entries. Settings rows are
  `ListToggle` and `ListSlider` bound to prefs (`UI_Setting`).
- `Menu_Add` calls by widget class over both seasons: ListButton 71, Legend 30, ListToggle 24, SparseMenu 22, Header 22,
  LegendButtonBack 20, TooltipDisplay 13, MenuArrow 8, ListSlider 7, StatSeason 6, others 1 to 4.
- Proposal: the mod replaces `Menu_Create`, `Menu_Add`, `Menu_Insert`, `Menu_Push`, `Menu_Pop`, `Menu_Replace`,
  `Menu_Remove`, `Menu_ClearStack` and the widget classes' constructors and `Show`/`Hide` and records each menu as a
  list of items for the UI model. A pick runs the item's command string (as the shipped `ListButtonExecute` does) at
  a tick boundary. Popups go through `UI_Confirm(header, message, command)` and `DialogBox`.
- The episode lists (`Menu_Episodes`, `Menu_Carousel`, S1 `Menu_EpisodeSelect`), saves (`Menu_Saves`), new game
  (`Menu_SaveFileCreator`, S1 `Menu_CharacterSelect`) and stats (`Menu_Stats`) carry their own logic (save slots,
  playthroughs, the season's episode list, the stats' random numbers); U2 keeps their Lua and replaces only the
  framework under them.

### Other modules by step

- U3: `Menu_Pause` (opened by EpisodeSystem; `Menu_Open` hides the paused scenes), `Menu_Rewind` (S1), `DialogBox`
  (`DialogBox(...)` from `_system`), `UI_Popup`, `UI_PopupWindow`, `UI` (the HUD scene `ui_main`, `UI_OverlayFadeIn`
  and `Out`, the menu button's `UI_OnButtonMenu`), the reticle family (`Reticle_Enable`, `_EnableSelection`,
  `_EnableCombatMode` from Game; verbs and their labels from ReticleVerb; S2's `Minecraft2ReticleCameraControl` and
  `Minecraft2Navigate` are camera and walk logic with no UI scene), `Cursor`, `LegendButton` and `UI_Legend` (button
  hints).
- U4: QuickTimeEvent is logic over QTE agents of the 3D scenes and calls `QTE_UI_*` globals (`QTE_UI_ShowPrompt`,
  `_ShowSuccess`, `_ShowFailure`, `_ShowTimedButton`, `_StartHoldTimer`, `_UpdateHoldTimer`, `_RunReticleConnectors`,
  ...) in QuickTimeEvent_UI, a clean global boundary. StruggleQTE (S2, `StruggleQTE_Enter`, `_Exit`, 4 flows) and
  Struggle (S1, `Struggle_Enter` 46 callers, `_Exit` 34), MultiQTE, ButtonMash (S1), Drag (press and hold), Health
  (`Health_DoDamageSplash` 26 callers in S1), Death (`Death` 41 callers in S2, 60 in S1), Crafting (`Crafting_Enter`,
  `_Exit`, `_BuildItem`, `_IsItemBuilt`, `_AddRecipe`), ItemPlacement and ItemPlacementBuild, Station, Inventory
  (`Inventory_AddItem` 30 callers in S1), InventorySelection (S1), Build and BlockBuilding (free build), CrowdPlay and
  CrowdPlayOverlay, Peek (`Peek_Enter`, `_Exit`), PanicMeter, ShootingGallery (Ep204's ride), Archery and
  InteractiveTimer (S1).
- U5: TitleCard (`TitleCard_Show(duration, delay)`, no caller in the shipped data), PreviouslyOn and NextTimeOn (a 3D
  scene plus `ui_previouslyOn` or `ui_nextTimeOn`; per-episode copies), Credits (`Credits()` from EpisodeSystem),
  Menu_Credits, Menu_EndEpisode (`Menu_EndEpisode("201")` from NextTimeOn), Vignette (`Vignette_Show`, `_Hide` from
  Game), AspectRatio (`RenderSetAspectRatio` wrapper), Menu_VideoPlayer.

## Scenes

The table is [scenes.md](scenes.md). Notes:

- Scenes no Lua mentions: S1 `ui_titleCard`, `ui_previouslyOn`, `ui_keyArt`, `ui_investigation` (the scene agent
  only); S2 `ui_locationCard`, `ui_letterbox`, `ui_creditsOpening`, `ui_choreTrackerDev`. They come in with the
  episode's boot. No chore, dialog or flow of either season mentions the agents of `ui_titleCard` (S1),
  `ui_locationCard`, `ui_letterbox` or `ui_investigation`, and no data calls S2's `TitleCard_Show`: these look unused
  in the shipped episodes. A run settles it (see "Not determined").
- Cutscene chores of 3D scenes drive some presentation scenes' agents directly: S2's previously on
  (`env_previouslyOn_cs_previouslyOn_1` in Ep201 and Ep203 to Ep205 animates `ui_previouslyOn_*`, added by
  `PreviouslyOn.lua` at load) and S1's key art chores (`ui_keyArt_show`). No Lua function stands between them and the
  screen, so their screens need the headless scene and a binding on its agents, or a chore observer.
- `NextTimeOnMC201` adds `ui_nextTimeOnOverlay.scene`, which no install file holds.
- The key art is a 3D scene (`adv_keyArt101`, `adv_keyArt201`) that the main menu shows behind its UI; `ui_keyArt` is
  its UI layer. The main menu's backdrop can stay a 3D scene drawn by our renderer.
- `ui_bgMusic_menuMain`, `ui_bgMusic_menuPause` and `ui_menuAudio` (S1) hold only music; they stay as sound.

## Assets for the S2 look

All paths are in the S2 season overlay, `$MCSM_DATA/converted/game/s2/`.

- Fonts (`fonts/<name>.json` with `fonts/<name>/0.png` pages; bitmap fonts, no distance field): Gameplay Body Small,
  Medium, Large (Pexico 30, 40, 60), Gameplay Display Small, Medium, Large (Mojang Bitmap 31, 48, 72), Menu Body
  Small, Medium, Large (Gotham Light 28, 40, 60), Menu Display Small, Medium, Large (Gotham 26, 40, 60), `default`
  (Arial 16). Uses by agents in Ep201's UI scenes: GameplayBodySmall 172, MenuBodySmall 104, GameplayDisplaySmall 71,
  GameplayDisplayMedium 51, GameplayBodyMedium 34, MenuDisplaySmall 23, GameplayDisplayLarge 18, MenuDisplayMedium 14,
  GameplayBodyLarge 12, MenuBodyLarge 7, MenuBodyMedium 5, MenuDisplayLarge 1. S1's are Mojang Bitmap, Pexico, Bevan
  and Rockwell.
- Textures (`textures/ui_<name>.png`, with `.ktx2`): 696 UI textures in the season; 260 of them on the meshes of Ep201's
  UI scenes. Each UI mesh (`meshes/ui_<name>.glb`) has one texture of the same name, alpha blended; the mesh's bounds
  are its size in UI units (the dialog button `ui_dialog_mouse` is 4.87 by 1.28). Highlight states are separate
  textures (`ui_dialog_mouseSelected`) or `Button - Texture Select` and `- Texture Press`. Per-scene lists are in
  `s2-layout.json`.
- Layout: each agent's parent, local place, mesh size, textures and the Text props of its chain are in
  [layout-s2.md](layout-s2.md), in the UI camera's units (above). The dialog button: `Text Scale` 0.95, `Text Width` 4.5, `Text Leading` 0.9,
  `Extents` ±2.35 by ±0.35, font GameplayBodySmall.
- Sounds (`audio/events.json` and the banks in `audio/banks/`): menu UI `ui_back`, `ui_locked`, `ui_popupSplash_show`,
  `ui_popup_hide`, `ui_popup_show`, `ui_press`, `ui_rotate_cube_left`, `_right`, `ui_select`, `ui_sliderDecrease`,
  `_Increase`, `fol_bookPageFlip03` (under `event:/Common/100+201 Common/Com SFX/Mojang source SFX/menu UI/`);
  in-game `UI_SFX_Branch`, `UI_SFX_Dialog_Expire`, `UI_SFX_Dialog_Tutorial`, `UI_SFX_Notification`,
  `UI_SFX_Reticle_Show`, `UI_Sucess`, `UI_weaponSwap` (`.../Telltale custom SFX/UI/`); music `event:/Music/Menu/`
  `MUS_Boot_090_A`, `_End`, `MUS_MakeIt_105_Main`, `MUS_NoMoreCreepers_126_FullVocal_EndCredits`, `MUS_Pause_070_A`,
  `MUS_Zoom_120_A`; buses `bus:/SFX/UI/In-game UI` and `bus:/SFX/UI/Menu`. Most UI sounds play from UI chores' sound
  tracks; with headless scenes they keep playing from the sim.

## PrismUI calls (proposal)

`PrismUI` is a global table of Dart functions on the sim isolate. Screens and items carry the game's own names. Every
call changes only the UI model; the model is part of the sim's state.

| call | use |
|---|---|
| `PrismUI.Open(screen, args)` and `PrismUI.Close(screen)` | show or hide a screen; `args` a table of the screen's fields |
| `PrismUI.Set(screen, key, value)` | one field of a screen: a text (literal or `{dialog=, node=}`), a number, a flag, a list |
| `PrismUI.Items(screen, items)` | a list screen's items: `{id, label, command, kind, value, enabled, isNew, locked}` |
| `PrismUI.Bind(screen, key, binding)` | a field read each tick from a headless UI agent or controller: `{agent=, prop=}`, `{agent=, hidden=true}`, `{controller=}` (time and length) |
| `PrismUI.Notify(kind, text, delay, duration)` | a notification of the six kinds; returns at once |
| `PrismUI.Choices(id, choices, timer)` | a choice set: slot, text, hidden, default; `timer` a controller or nil |
| `PrismUI.Prompt(id, args)` and `PrismUI.ClearPrompt(id)` | a QTE or action prompt: button, place (screen or agent), window, hold progress |
| `PrismUI.Card(kind, args)` | title, location, previously on, next time on, credits: texts, times |
| `PrismUI.Popup(header, message, buttons)` | a confirmation; each button `{label, command}` |
| `PrismUI.OnInput(screen, handler)` | the Lua global a screen's input calls; the default is the command string of the item |

Input goes the other way: a widget's input becomes a route event `ui` with `{screen, action, args}`; at the next tick
boundary the sim runs the item's command string (`DoString`, as `ListButtonExecute` and `Buttons_OnPress` do) or
calls the screen's handler global with `args`. Keys and pad buttons that the shipped input maps cover stay sim input
and reach the same `mScriptFunction` globals as now.

## Screens per step

Counts are modules and scenes of S1 and S2 together; [modules-s1.md](modules-s1.md), [modules-s2.md](modules-s2.md) and
[scenes.md](scenes.md) list them.

| step | screens | modules | lines | scenes |
|---|---|---|---|---|
| U2 | main menu (seasons, episodes, playthroughs), new game setup (S1 character select, S2 save file creator), saves, settings (with controls diagram, gamma, languages), choices recap and stats, extras | 55 | 19,700 | 55 |
| U3 | pause menu, dialog choices with timer, subtitles, notifications, popups and dialog boxes, reticle and prompts with button legends, HUD (menu button, overlay fades) | 41 | 13,300 | 30 |
| U4 | QTE prompts, struggle and button mash, press and hold, combat and health, death, crafting and station, inventory, free build, crowd play, peek, panic meter, frying pan, timer, S1's archery, Harper's VR, air bubbles, investigation | 36 | 22,800 | 27 |
| U5 | title card, location card, previously on, next time on, credits, end of episode, letterbox, vignette, video player, main menu backdrop | 21 | 1,900 | 19 |
| none | widget framework (replaced under the menus), online services and touch input (dropped), dev tools, logic-only modules | 88 | 20,100 | 25 |

Screens that both seasons share: every screen of U2, U3 and U5 and QTE, combat, crafting, inventory, peek, panic
meter and frying pan in U4. S1 only: character select, rewind, archery, button mash, investigation, Harper's VR, air
bubbles, the timer. S2 only: save file creator, gamma, languages, free build, crowd play, the location card,
letterbox.

## Determinism and snapshots

- Clock: UI modules time their work with `Wait`, `Sleep` and chore controllers on the sim clock; QuickTimeEvent,
  StruggleQTE, DialogChoices, Crafting and others read `GetTotalTime`. A Flutter timer draws the controller's time from
  the model; it does not count on its own.
- Random: Menu_Stats, ChoiceStats, SeasonStats, BlockBuilding, Menu_SaveFileCreator and CrowdPlay draw from the
  shared generator (above). Their Lua must keep running in the sim.
- Prefs: 43 S2 modules read prefs (`GetPreferences`). The settings, subtitles, gamma, languages and menus write them
  (`SavePrefs`). The F1 panel and the settings screen write the same prefs.
- Saves: Menu_Saves, Menu_Main, Menu_Episodes, Death (`SaveLoad_AutoLoad`), Menu_Pause and the stats read or write the
  save store; these run in the sim as now.
- Event log: DialogChoices writes `Dialog Choice`, `Dialog Choice Time` and `Dialog Choice Timeout`; Death writes
  `Death`; menus write many more. These stay with the Lua.
- Lua object ids: a Lua object's id orders `pairs` over object-keyed tables ([runtime](../../../docs/areas/runtime.md)).
  The mod's Lua creates objects of its own (wrappers, item lists) between the game's. Ids of later objects move. A
  logic table keyed by both kinds of objects would iterate in another order. The mod creates its lasting objects at
  load and keeps per-tick work free of new tables.
- Snapshot: the Lua state holds the modules' locals already. The UI model (open screens, items, bindings, notification
  queue) goes into the snapshot with its own codec; with headless scenes the scenes and controllers are in the
  snapshot as now. UI input events are route events and replay at the same ticks.

## Not determined

- The scenes no Lua mentions (above): which of them the game opens and from what. A headless run per episode with a
  log of `SceneAdd` and chore plays on `ui_*` agents settles it; this survey did no run.
- Engine names the UI modules call and our runtime does not bind are listed per module; the list comes from a search
  for quoted names in our Dart code. A name bound by a computed string shows as missing. Most listed names are
  online, platform or tool calls (`TellNet*`, `NetworkAPI*`, `Platform*`, `InputMapperAddEvent` in tool-only
  `CreateAssets`, `DlgInsertNode` in `CreateAssets`). Names in shipped paths: `SceneRemoveAll` (Menu_Pause's debug
  path, MenuBootUtils), `UTF8Length` and `UTF8Truncate` (Menu_Saves' save names), `MovieGetStatus`,
  `MovieGetDuration` and `MovieSetTime` (video player), `AgentSetWorldPosFromCursorPos` (CoverFlow).
- Layouts are from Ep201 and Ep101; the UI scenes were not compared across episodes.
- S1's counterparts of S2's localised text ids and label ids were not listed; both come from the menus' `Menu_Add`
  calls and the `ui_*.dlog` dialogs.

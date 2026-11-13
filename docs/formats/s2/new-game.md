# A new game of Season 2

How Minecraft2.exe's menus start a new season, from the title to the first episode's first script, and what the slot holds then.
The port runs the steps that write state (`session_save_creator.dart`); the area page is [s2](../../areas/s2.md).

## From the title to the episode [LOCAL BootTitle.lua, Menu_Main.lua, Menu_SaveFileCreator.lua, Menu_Episodes.lua, UI_CarouselElementEpisode.lua] [ORACLE2 ep201 new game]

- A restart of the exe sits at `BootTitle.lua` (`ui_boot.scene`); Press Start (`BootTitle_OnButtonStart`) runs the content updates and switches to the Menu project's `Menu_Main.lua` (`adv_keyArt201.scene` and the main menu's UI scenes).
- Play is `Menu_Main_Episodes`: with the previous game's data offered (`cross_title_saves.prop` has a key) and none in the slot (no "Previous Game Data Begin" in its event log), it opens the save file creator (`ui_saveFileconfig.scene`).
- The creator's first page has Start Now (`Menu_CharacterSelect(false, false, false)`) and Import or Create; a button's press logs "Save File Creator Button Executed" with its label, then runs its command.
- The character select's pick (`Menu_CharacterSelect_Complete(choice)`) is `PlayerChoice_Set(choice)` (male Jesse 1 is 7), then, for Start Now, `Menu_SaveFileCreator_StartNow`:
  - `SaveFileImporter_SavePreviousGameDataToSlot("exampleGameSave39.estore")` starts the slot's log (`EventLog_Start`), adds the tags "Previous Game Data Begin" and "Previous Game Data End", and logs "Previous Game Data Begin" (the store's name), every "Executing Dialog Node" of the store in its order, then "Previous Game Data End", and saves the log;
  - "Save File Start Story" 39;
  - `Menu_SaveFileCreator_Exit` opens Episode Select (`ui_carouselDisplay.scene`, `ui_carouselElementEpisode.scene`).
- Import or Create's questions (`ui_saveFileCreator.dlog`) end in one of 48 premade outcomes, `exampleGameSave01`–`48`, picked at random among the saves `ui_outcomeSaves.prop` lists for the answers; `SaveFileImporter_SavePreviousGameDataToSlot(file, file)` copies it the same way.
- Episode 1's Start button runs `Menu_Episodes_LogCommand('Start 1')` ("Episodes Menu Player Command") and `Menu_Episodes_Start(1, true)`: `SaveLoad_SetEpisode(1)`, then `Menu_StartEpisode(1)`: `EventLog_Start(slot)`, `EventLog_SetNonPurgable`, "Begin Episode" 1 (a number, where S1 logs "Minecraft10<n>"), then `Menu_LoadEpisode`: the input maps off, `EventLog_Save`, `SubProject_StartEpisode("Minecraft201")`.
- The project switch runs `Minecraft201.prop`'s "Episode - First Script", which names the script with its extension (`PreviouslyOnMC201.lua`; S1's configs name it bare).
- With exampleGameSave39 the recap's `PersistentLogic_SetGameLogic` sets "Episode 103 - Chose Magnus" true.

## The recap and the treasure room [ORACLE2 ep201 new game] [LOCAL PreviouslyOnMC201.lua, Game.lua]

- `PreviouslyOnMC201.lua` opens `adv_previouslyOnMC201.scene` and its entry function adds `adv_orderHallTreasureRoom201.scene` with a blocking add (`Game_AddScene(…, true)`), so the treasure room's agents are set up two frames after the recap opens, its scene hidden (`Game_OnSceneAdded`).
- The recap is the treasure room intro's `cs_Enter` chain, whose start node preloads the recap scene ("Preload - Scene for Node Chain"); its end swaps to the treasure room 2,257 frames (75.2 s) after the recap opened, in the same Lua state (`Game_SwapScene` with both scenes active: no LoadScript), and the treasure room's `cs_Enter2` follows.
- Through the recap the bottom scene is `adv_previouslyOnMC201.scene`, its camera `cam_cutsceneChore`, which the intro's `cs_Enter_16` chore moves (its Active Camera names the shot: treehouse, endercon, the Witherstorm, beacontown, portal hall); the hidden treasure room's camera is its own `cam_cutsceneChore`. [ORACLE2 ep201 new game, research/2026-11-04/s2g1/recap-camera-probe.txt]
- The treasure room's `Game_PreloadAndAddScene("BeaconTown")` preloads and adds `adv_beaconTown.scene` in the background; its end swaps to BeaconTown the same way, 7,834 frames after the recap opened on branch 1.

## The previous season's choices [LOCAL SaveFileImporter.lua, CrossTitleSaveManager.lua, PersistentLogic.lua, ChoiceStats.lua] [ORACLE2 ep201 Order Hall Treasure Room]

- The slot's event log carries them: "Previous Game Data Begin" (the source's name), every S1 "Executing Dialog Node", "Previous Game Data End".
- They come from one of three places: Start Now's `exampleGameSave39.estore`, the creator's questions' `exampleGameSave<nn>`, or Import, which mounts S1's user space through `cross_title_saves.prop` (`CrossTitleSaveManager_Open`, the PC directory "Minecraft Story Mode", encrypted) and copies its `_saveslot<n>_id.estore` as "Local Save".
- `PersistentLogic_SetGameLogic` (the episode's first script calls it) evaluates each key of `persistent.prop` up to the current episode with ChoiceStats against the slot's log and sets `logic_game_persistent.prop`: for Ep201 "Episode 101 - Build Choice String", "Episode 103 - Chose Magnus" and "Episode 105 - Demolished Ivor's House".
- A slot without previous data gives every key its false or nil.

## A debug start [ORACLE2 ep201 Order Hall Treasure Room]

- The release build's project switch runs the episode's first script, whose scene function calls `PersistentLogic_SetGameLogic`; the exe harness's debug start calls it before the button's command, so a debug start applies whatever the current slot holds.
- In the oracle the current slot is the last new game's, whose "Previous Game Data Begin" is `exampleGameSave39.estore`: after the order hall's debug start "Episode 103 - Chose Magnus" is true, "Demolished Ivor's House" false and the build choice nil, and the armour stand plays Magnus.
- The port's debug start (`GameSession.bootDebugEntry` on S2) copies Start Now's save into the slot unless it already holds previous data, then runs `PersistentLogic_SetGameLogic`, before the button's command.
- `QueryEventLog(EventLog_GetLogName())`, a log named without `.estore` (SaveFileImporter.lua, Menu_Stats.lua), answers from the slot's store, as with the extension.

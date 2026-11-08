# A new game of Season 2

How Minecraft2.exe's menus start a new season, from the title to the first episode's first script, and what the slot holds then.
The port runs the steps that write state (`session_boot_s2.dart`); the area page is [s2](../../areas/s2.md).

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

# Resource descriptors and the episode boot

This file covers the `_resdesc_50_*.lua` resource descriptors, how S1's exe turns them into resource sets and lookup order, and which sets each episode, the menu and male Jesse enable.
The descriptors' encryption is in [lua.md](lua.md).

## Descriptor shape [LOCAL]

Each file is a straight-line script with the same shape; the one bytecode descriptor compiles the same shape.

```lua
local set = {}
set.name = "Boot"                 -- also setName, descriptionFilenameOverride
set.logicalName = "<Boot>"
set.logicalDestination = "<>"     -- "<>" = none; e.g. "<Minecraft101>" for voice sets
set.priority = 10
set.localDir = _currentDirectory
set.enableMode = "bootable"       -- constant | bootable | localization
set.version = "trunk"             -- trunk | patch | lang | dummydata (matters only in tool builds)
set.descriptionPriority = 0
set.gameDataName = "Boot Game Data"
set.gameDataPriority = 0          -- always 0 in MCSM
set.gameDataEnableMode = "constant"
set.localDirIncludeBase = true
set.localDirRecurse = false
set.localDirIncludeOnly = nil
set.localDirExclude = { "_dev/" }
set.gameDataArchives = { _currentDirectory .. "MCSM_pc_Boot_anichore.ttarch2", ... }
RegisterSetDescription(set)
```

- `gameDataArchives` is optional.
  - Some sets register no game data at all, such as S1's `_resdesc_50_Chinese102.lua` (a localization set mapped into `<Minecraft102>`).
- The meaning of "50" in the filenames is not known. [INF]

## Priorities [LOCAL]

| Set | Priority | Notes |
|---|---|---|
| Engine Lua | -9989 | |
| Shaders | -9979 | |
| Project | -8888 | |
| Boot | 10 | |
| Menu | 20 | |
| UI | 30 | |
| Minecraft101–108 | 101–108 | bootable |
| JesseMale voice sets | 120–135 | localization, destination `<Minecraft10x>` |
| PC_10x patch sets | 200–720 | destinations such as `<Boot>` |
| Language sets | 1500 | |
| PC_106_CHN | 2100 | |

## Archives on disk [LOCAL]

- Every archive a loose descriptor names exists on disk in both seasons.
- Archives on disk that no loose descriptor references:
  - S1 (3): `MCSM_pc_DebugMenu_all`, `MCSM_pc_JesseMale107_dlog`, `MCSM_pc_JesseMale108_dlog`.
  - S2 (20): all localisation data, including `MC2_{Ar,Ch,De,Es,Fr,Pt,Ru,TC}_Minecraft20{2,3}_*_data`, `MC2_Jp_Minecraft203_Jp_data`, and `MC2_pc_{Arabic,Chinese,Traditional_Chinese}_compressed`.
- These are probably registered at run time by scripts or by descriptors inside archives. [INF]
- Duplicate set names happen.
  - In S1, `_resdesc_50_Shaders.lua`, `…Shaders102.lua`, `…Shaders103.lua` and `…Shaders104.lua` all register a set named `Shaders` with `descriptionPriority = 1000`.
  - Shaders105–108 use distinct names.
  - The first in sorted filename order wins (`_resdesc_50_Shaders.lua` → `MCSM_pc_Shaders_mem`), since the engine discovers descriptors in byte order. [INF] [EXE 0x4fc7b0]
  - Only the D3D shaders are affected.

## Engine semantics [LOCAL strings] [SRC TE EngineLuaAPI.cpp L323-535, ResourceRegistry.cpp L1139-1154, L2790-2805]

These come from the Lua embedded in the executables and from Telltale Editor's reimplementation.

- Duplicate set names: the higher `descriptionPriority` wins; on a tie the first registration is kept.
- The main set follows `enableMode`:
  - `constant` → static;
  - `bootable` → dynamic and bootable;
  - `localization` → dynamic and sticky.
- If `logicalDestination` is not `"<>"`, the location `<Name>` is mapped into the destination location at `priority`.
- The game-data set maps every archive into `<Name>` at `gameDataPriority` (0).
- The archive filename suffix sets the cache mode: `_mem` → mem, `_sync` → hddsync, otherwise hdd.
- Enabled at boot in retail: every game-data set and every `constant` main set.
- `bootable` and `localization` sets are enabled later by game scripts, for example on loading an episode or choosing Jesse's gender.
- Each logical location keeps a priority-ordered stack; the highest priority is searched first and the first hit wins.
  - Example: the patch set `PC_103_Boot` (priority 350, destination `<Boot>`) shadows Boot's own game data (0).

## Resource sets in GameApp.exe [EXE] [LOCAL research/2026-10-10/sp2h/exe_order_model.dart]

- There is one set per `setName`.
  - `ResourceSetCreate(name, prio, …)` creates the set only if it is absent, so the first call fixes its priority and flags. [EXE 0x741210]
  - Later calls for the same name do nothing.
  - No S1 script calls it or `ResourceSetChangePriority`.
- Mappings carry no priority.
  - `ResourceSetMapLocation` appends {src, dest} to the set in call order. [EXE 0x741480, 0x5ef700]
- Enabling applies the priority.
  - `ResourceSetEnable` inserts every mapping of the set into its destination's child multiset, all at the set's priority at that moment. [EXE 0x741920, 0x5f0050, 0x4f22c0, 0x4f3ea0]
  - Children sort by priority, highest first; equal priorities keep insertion (enable) order.
  - If any of the set's locations is missing, the set waits on a pending list instead. [EXE 0xe006e8]
- Boot order: `AssembleResources` enables every game-data set (priority 0, archives in list order) and every `constant` main set before any script runs.
  - So a boot set beats an equal-priority set that a script enables later.
- Archives of one set are searched in list order (game data at priority 0, ties in insertion order). [EXE]
- Lookup: `ResourceFinder::LocateResource` walks depth-first from `<>` (slot 9) in child order; the first location holding the name wins. [EXE 0x559820, 0x4f2d80]
- Discovery: the loader runs `_res*` files in `std::less<String>` order, that is byte order, so `_resdesc_50_Shaders.lua` wins the `Shaders` name tie. [INF] [EXE 0x4fc7b0]

### Visit order is random per launch [EXE]

- `AssembleResources` walks `pairs(_resourceRegistry)`, and the exe's Lua 5.2.3 seeds its string hash from `time()` and heap addresses.
- A set that several descriptions share therefore gets a random first member, so its priority and its mapping order change every launch.
- In S1 the shared setNames are `JesseMale` ×5, `JesseMale101` ×3, `JesseMale102` ×2, `JesseMaleChores101/102` ×2, `Chinese` ×7 and `Russian` ×6.
- For male Jesse in Ep101, 143 files differ between launches: 69 chores among `PC_P_J101`, `JesseMale101` and `JesseMaleChores101`, and 74 Jesse meshes and textures in the `JesseMale` tree. [LOCAL]
- S2 has no shared setNames. [LOCAL]

## Episode boot [LOCAL S1 scripts and data]

The game plays one episode at a time.

- `SubProject_Boot` and `SubProject_Switch` (`SubProject.lua`) enable the project's own set, the sets its config prop lists under `SubProject - Resource Sets`, and the caller's list.
  - The switch path calls `ResetGame(firstScript, sets)`.
  - `Menu_StartEpisode` → `SubProject_StartEpisode(name)` passes no extra sets, and neither does any `Game_EndEpisode` caller.
- The constant sets stay on, including every constant `PC_*` patch set mapped into `<Boot>`, `<Menu>`, `<UI>`, `<Project>` and `<Minecraft10x>`.
- A set is enabled by its `setName`, which brings in every description that joins it.
  - `PC_P_J101` and `PC_DLOG_J101` join `JesseMale101`, `PC_P_JC101` joins `JesseMaleChores101`, and `PC_103/104/105_Male` and `PC_D102_Male` join `JesseMale`.

### Ep201 [LOCAL S2 Minecraft201.prop, PlayerChoice.lua]

- Ep201 enables `Minecraft201` (priority 101), `UI` and `Menu` (`Episode.prop`'s `SubProject - Resource Sets`), and for male Jesse (choices 7–12) `JesseMale` (125) and `JesseMale201` (230).
- `PlayerChoice_Set` (the winning copy is `PC_205_Proj`'s) also enables `JesseMaleChores<n>` by name, but S2 registers no such set.
- `Minecraft201.prop`: `Episode - Number` 201, `Episode - First Script` PreviouslyOnMC201.lua.
- The constant patch sets `PC_202_*` to `PC_205_*`, `PC_EOS_*` and `Project_patchLocGender` are on in every boot.
- An unset save slot gives `Player Choice` 1 (female); male look 1 is choice 7, whose textures take the suffix `A`.

### Ep101

Ep101 enables these sets in this order; the order breaks equal-priority ties.

| Set | Why |
|---|---|
| `Minecraft101` | the episode itself |
| `UI`, `Menu` | `Episode.prop` lists `SubProject - Resource Sets` = `["UI","Menu"]`; `Minecraft101.prop` inherits it |
| male Jesse only: `JesseMale`, `JesseMale101`, `JesseMaleChores101` | sticky localization sets that `PlayerChoice.lua` enables for choices 4–6; choices 1–3 (female) are the base data |

### Ep102 [LOCAL Minecraft102.prop]

- Ep102 enables `Minecraft102` (priority 102), `UI`, `Menu`, and for male Jesse `JesseMale` (125), `JesseMale102` (130) and `JesseMaleChores102` (120).
- `Minecraft102.prop`: `Episode - Number` 102, `Episode - First Script` PreviouslyOn, title "Assembly Required".
- The constant patches into `<Minecraft102>` are `PC_P_M102` (550), `PC_105_M102` (475), `PC_104_M102` (400) and `PC_103_M102` (350).

### Ep103 [LOCAL Minecraft103.prop, persistent.prop]

- Ep103 enables `Minecraft103` (priority 103), `UI`, `Menu`, and for male Jesse `JesseMale` (125), `JesseMale103` (130) and `JesseMaleChores103` (120).
- `Minecraft103.prop`: `Episode - Number` 103, `Episode - First Script` PreviouslyOn, title "The Last Place You Look".
- Its recap adds six shipped copies named `adv_previouslyOn<Scene>`: SorenInterior twice, TownFairDestroyed, WildernessTile, MagnusInterior or EllieCourtyard by the Ep101 branch, and TempleHubDusk.
- The copies' `obj_*Blocks.prop` agents (Magnus's towers, the Ellie courtyard machines, the gatling gun) name block meshes that ship only in `Minecraft102`.
  - Ep103 doesn't enable `Minecraft102` (EpisodeSystem.lua toggles only language and platform sets), so the game loads those agents without meshes.
- `persistent.prop` adds under `Minecraft103` `Episode 102 - Fell into Maze`, a node GUID that generatedLog102B has and 102A doesn't.
- It also adds `Episode 101 - Build Choice`, a `Map<String,String>` of value → expression.
  - PersistentLogic.lua walks it with the container's `:iterator()` and sets the key to the first value whose expression holds (101A: `Creeper`, 101B: `Enderman`).

### Ep105 [LOCAL Minecraft105.prop, persistent.prop]

- Ep105 enables `Minecraft105`, `UI`, `Menu`, and for male Jesse `JesseMale`, `JesseMale105` and `JesseMaleChores105`.
- `Minecraft105.prop`: `Episode - Number` 105, title "Order Up!", `Episode - First Script` JungleFortressNight.
- Ep105 has no recap: no PreviouslyOn scene and no `adv_previouslyOn*` copies.
- JungleFortressNight.lua calls `PersistentLogic_SetGameLogic()` itself (when not a debug start), so the choice hand-over happens there.
- Its "Script to Scene Map" lists ten 3D scenes: adv_jungleFortressNight, adv_jungleFortress, adv_villagePyramidBeacon105, adv_orderHallTreasureRoom, adv_skylandTown, adv_skylandSpeakeasy, adv_skylandThroneRoom, adv_skylandThroneRoomNight, adv_newWorld, adv_skylandTownDestroyed.
- `persistent.prop` adds under `Minecraft105` `Episode 104 - Lukas Left`, `Lukas Pissed` (two GUIDs joined by `|`), `Took Cake` and `Armor Choice` (a value → expression Map, "1"…"8").
- generatedLog104A has none of the first three and armor "3"; 104B has all three and armor "3".

### Starting an episode from the menu [LOCAL Menu_EpisodeSelect.lua, Menu_Main.lua, ChoiceStats.lua, PreviouslyOn.lua]

- `Menu_StartEpisode(n)` → `SubProject_StartEpisode("Minecraft10" .. n)`.
- For n > 1 on a slot whose last finished episode is earlier, the menu first asks to randomise choices.
  - `Menu_EpisodeSelect_GenerateChoices` sets the slot's `Episodes Skipped` (",1" for Ep102 on a fresh slot) and `Generated Choices ID` = `RandomInt(1, 2)`.
- ChoiceStats.lua reads the skipped episodes' choices from the shipped `generatedLog10<n>A/B.estore` (A for 1, B for 2).
- It reads the played episodes' choices from the slot's own event log (`_<slot>_id.estore`, tag "Executing Dialog Node", node GUIDs).
- `persistent.prop` maps each episode's logic keys (such as "Episode 101 - Chose Ellie") to expressions over those GUIDs.
- `PersistentLogic_SetGameLogic` (PreviouslyOn.lua) writes them into the game logic.
- `getLogData` returns early, with no choices at all, unless the slot's own `_<slot>_id.estore` exists; `Menu_StartEpisode`'s `EventLog_Start` makes it.
- The shipped sets: A has "Chose Ellie" false, "Traded Sword" false, and "Saved Petra", "Entered Portal First" and the three "Crafted …" true. [LOCAL generatedLog101A]
- B has "Chose Ellie" and "Traded Sword" true and the rest false. [LOCAL generatedLog101B]

### Ep101's end goes through the menu [LOCAL NextTimeOn.lua]

- `NextTimeOn_EndEpisode` → `Menu_EndEpisode("Minecraft101")` (the end-of-episode menu and credits), then `Game_EndEpisode("Menu", "Menu_Main")` → the main menu.
- Ep102 starts from Episode Select.

### The main menu after an episode enables Minecraft101 [LOCAL Menu.prop]

- `Game_EndEpisode("Menu", "Menu_Main")` → `SubProject_Switch("Menu", …)`, and `Menu.prop`'s `SubProject - Resource Sets` is `["Minecraft101", "UI"]`.
- So the reset enables Menu, Minecraft101 and UI and disables the episode's own set.
- During Ep108's World Chicken Zombie `ResourceSetEnabled("Minecraft101")` is false, `ResourceSetEnabled("Minecraft108")` true and `ResourceExists("adv_townFairHall_genericMaleA.chore")` false; at the main menu that follows, the reverse.
  [ORACLE ep108 WorldChickenZombie to main menu]
- At the main menu the key art's GenericMaleFair and GenericFemaleFair crowd plays `adv_townFairHall_genericMaleA/B.chore`, their "Walk Animation - Idle".
- The key art (adv_keyArt101.scene) names four files only Minecraft101 holds.
  - The two crowd idles.
  - `adv_townFair_genericCharactersStage1.chore`, nested in `adv_townFairUIMenu_backgroundCharacters.chore`, the idle of `dummy_charactersADVManager`: the crowd walking the street from 31 s.
  - `obj_boothTownFairRainbowBeaconSwitcherBlocks_block.d3dmesh`, the beacon booth's blocks.
- The crowd's idles start at random, so the key art's crowd stands and walks differently in every launch of the exe. [EXE 0x6dd513]
  - The WalkAnimator draws a random start time and speed per agent from "Idle Force Start" −1 and "Idle Scale Range" 0.85–1.15 in module_walk_animator.prop.
- The key art chore itself (cameras, booths, the posed characters) has no randomness: frames at the same chore time are the same, from 9 to 42 s.
  [ORACLE main menu adv_keyArt101]
- `ui_keyArt101.chore` (41 s) is a montage of camera cuts over the fair, 2 to 5 s each, and the exe draws each of them behind the main menu: at 22.5 s the camera looks straight down at a booth's ladder, chest and bed with no one in the shot.
  Its last shot, the street up to the dome, stays after the chore's end, as the exe's frame at 42 s shows. [LOCAL ui_keyArt101.chore] [ORACLE main menu adv_keyArt101]

### Scenes a dialog plays in [LOCAL Game.lua, SceneLoader.lua, Ep102 data]

- Game.lua's scene dialog is the scene agent's `Scene - Dialog`, so one dialog can serve several scenes.
  - Ep102's `adv_templeHub` and `adv_templeHubDusk` both name `env_templeHub.dlog`; "Dialog to Scene Map" lists only the first.
- Ep102's recap (`PreviouslyOn.lua` → `SceneLoader_Init`) reads `Preload - Scene for Node Chain` off each "Cutscenes" chain head of `env_previouslyOn.dlog`.
- It adds those scenes one chain at a time over `adv_previouslyOnMC102`, which stays open: `adv_forestStage101`, `adv_townFairHall101`, `adv_wildernessTile101`, `adv_theNetherStation101`, `adv_templeHubNight101`, `adv_templeHubInterior101`, `adv_townFairDestroyed101`, `adv_templeHub101`.
  - These are copies shipped in Ep102's archives, and only the `.scene` files.
- 16 chores that their agents' props name exist only in `Minecraft101` and `JesseMaleChores101`. [LOCAL catalog]
  - Examples: "Walk Animation - Idle" AnimOrChore values such as `adv_forestStage_crowdPart1.chore` on `dummy_crowdIdleManager`, `adv_townFairHall_genericMaleA.chore` on the GenericFemaleFair crowd, and the `cam_*_drift` cameras' idles.
  - Neither set is on in Ep102: Minecraft101 isn't in its switch list, and `PlayerChoice_Set` disables `JesseMaleChores101`…`108` before enabling `JesseMaleChores102`.
  - So the game can't load them during the recap and those base layers don't play.

## Male Jesse's sets

### The male patches lose to the base patch [EXE]

- `PC_P_M101` is constant and enabled at boot at priority 550.
- `JesseMale101`'s set is at most 550 and is enabled later, so `PC_P_M101` wins every tie in `<Minecraft101>`.
- So the male dialog and landb patches `PC_P_J101` and `PC_DLOG_J101` never win a file that `PC_P_M101` also holds (122 files in Ep101).
- `PC_P_JC101` (60 files) and `PC_P_JC102` (281) are shadowed completely.

### Global winners differ from an episode's

The global winner view picks later episodes' copies. [LOCAL]

- `env_theEnd.dlog` is 60,827 B globally but 2,194 B in Ep101 (`PC_P_M101`).
- `skM1_jesse.prop` is 1,581 B globally against 1,319 B in Ep101.
- `env_forestTreehouse.dlog` is 110,671 B, from `PC_P_M101`.

### Chores retimed to the male recordings [LOCAL catalog]

- `JesseMaleChores10x` (and some `JesseMale10x`) carry copies of base chores with `mSynchronizedToLocalization` flags 257 (base copies: 1).
- Their blocks and control-curve keys were moved so each line's block fits the male take, and the animation resources' `Time` curves were squeezed with them.
- So a chore whose male line is much shorter plays its animations that much faster.
- The exe plays these copies: with male Jesse `ChoreGetLength` answers `env_skylandThroneRoomNight_cs_saveIsa_1.chore` 1.023 s (female 2.65) and `cs_keepMoving_1` 12.854 s (female 14.3).
  [ORACLE ep105 adv_skylandThroneRoomNight]
- `cs_isaShowsUp_9` answers 3.15 s, the `JesseMale105` copy (priority 134), over `JesseMaleChores105`'s 2.877 s and the base 4.93 s.
- The winning copies differ from the base in 476 (Ep101), 35, 41, 778, 586 (Ep105), 513, 535 and 472 (Ep108) chores.
- Of those, the ones shorter than 0.8 of the base number 41, 5, 4, 73, 61, 20, 22 and 20.
- The shortest go to 0.3–0.4 of the base.
  - Ep104 `env_farlandsSwamp_ambient_eat_potato4`: 5.37 → 1.62 s.
  - Ep105 `cs_saveIsa_1` "Gotcha!": a 2.0 s run animation in 0.86 s.
  - Ep105 `cs_partingWays_14` plays `JesseMale105`'s 3.38 s copy over `JesseMaleChores105`'s 1.81 s; the exe answers the same length.
- The exe plays the squeeze as the data says, with chore time advancing 1:1 with game time, at fixed 1/60 and 1/30 s steps.
  [ORACLE ep105 adv_skylandThroneRoomNight cs_keepMoving_1]
  - In `cs_keepMoving_1` Jesse's turn (63° → 132°) runs from chore time 6.52 to 6.78 s, 20.5° per 1/15 s.
  - The base copy's `skM1_minecraftGM_turnL45` takes 1.0 s, the male copy's 0.426 s.
  - Squeezed clips in `cs_keepMoving_1` play at 1.7–2.7× their natural speed, the nested mood-transition faces up to 7×.
- In `cs_saveIsa_1` Jesse runs from 5.44 to 8.05 m in its first 0.25 s.
  [ORACLE ep105 adv_skylandThroneRoomNight cs_saveIsa_1]

### Line texts from another script revision [LOCAL]

- The `JesseMale105_dlog` copies of Ep105's `*_english.landb` differ from the base text in 693 lines, for every speaker.
- Both genders' recordings say the base text.
  - 367407403: "Bingo" in both recordings; male landb "Bingo. Treasure ho, guys."
  - 367433948: "Poor dead bush. Barely more than a bundle of sticks."; male landb "Poor dead bush."
  - Ivor's 367457342: "And you didn't say anything?"; the male landb adds "I was getting ready to punch trees over here!"
- The exe shows the male text: playing `env_skylandThroneRoomNight_use_bush_1.chore` with male Jesse, `SubtitleGetText` answers "Poor dead bush." for 367433948.
  [ORACLE ep105 adv_skylandThroneRoomNight use_bush_1]
- So with male Jesse the shipped Ep105 subtitles often say more or less than the voice.
- Ep102's male landbs differ in 32 lines, Ep103's and Ep104's in none.

## Sets an episode does not enable

- `Boot`, which isn't in the switch list.
- The other episodes' bootable sets and voice sets.
- Platform sets: `resourceSets.prop` "Platforms" lists Android, iOS, consoles and `Win10` (the Windows Store build), and `Project.lua` enables one only for Win10 and consoles. [LOCAL]
  - The GOG PC build matches none of them. [INF]
- Language sets: the retail path in `_system.lua` enables only a sticky set named after the user's language, and S1 registers no `English` set. [LOCAL]
- Unregistered archives.

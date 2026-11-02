# Encrypted Lua and resource descriptors

Tags as in [ttarch2.md](ttarch2.md).

## Encrypted Lua

| Header | Decode | Output |
|---|---|---|
| `\x1bLEn` | Blowfish-decrypt bytes [4..end) with the season key, replace the first 4 bytes with `\x1bLua` | same size |
| `\x1bLEo` | Blowfish-decrypt bytes [4..end) and drop the 4-byte magic | 4 bytes shorter |
| `\x1bLua` | none (already a plain chunk) | |
| anything else | treat as plain source | |

The Blowfish here is the same modified variant as the archives, with the same tail rule. [SRC ttarchext L1674-1683; LOCAL]

What decrypting yields [LOCAL]:
- All 340 loose `Archives/_resdesc_50_*.lua` files (150 S1 + 190 S2) are `LEo` and decrypt to **plain Lua source** with CRLF line endings.
- The exception is S2 `_resdesc_50_Project_loc_gender_patch.lua`, which is `LEn` → **bytecode**.
- `_rescdesc_50_version_*.lua` (note `rescdesc`) are unencrypted source: `GameEngine_AddBuildVersionInfo("101 2015-RC 2016.05.17 15:35")`.
- In-archive scripts (231 sampled) are all `LEn` and decrypt to the header `1B 4C 75 61 52 00 01 04 04 04 04 00 19 93 0D 0A 1A 0A`:
  - **Lua 5.2**, format 0, little-endian;
  - int, size_t and Instruction are each 4 bytes;
  - **lua_Number is a 4-byte float** (the integral flag is 0).

  Standard 5.2 tools assume an 8-byte double, so they must be patched to read these files. TTK claims S1 uses Lua 5.1.2; that is wrong for this build.
- **S2: all 322 winning scripts** have that same header. `packages/mcsm_lua` undumps and re-dumps every one byte for byte (`files 322 undumped 322 redump-exact 322 fails 0`), and unluac views come out for all 322. EngineTypes and MenuSyncFSOverrides are empty chunks (a bare RETURN). [LOCAL 2026-11-02, `research/2026-11-02/s2survey/lua_scan.dart`]
- **How Minecraft2.exe holds Lua:** 5.2.3 (`$LuaVersion: Lua 5.2.3`) is statically linked into the x64 exe. So the 4-byte size_t in the chunk header means its undump is patched (INFERRED). The C runtime is MSVC 2015 x64/UCRT, so S1's traced number and text quirks (lua-runtime.md) need re-checking for S2.
- **How the S2 exe registers its bindings:** every engine Lua function goes through one function (0x14015b5e0), called from small static-init stubs. A scan of those stubs lists 1,425 names with their C addresses (`data/evidence/s2survey/oracle/s2_lua_bindings.tsv`, `lua_bindings.py`); the same scan finds nothing in S1's 32-bit exe. [LOCAL]

## Resource descriptors (`_resdesc_50_*.lua`)

Each file is a straight-line script with the same shape (the bytecode one compiles the same shape):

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

Priorities seen [LOCAL]:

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

### Engine semantics

These come from the Lua embedded in the executables [LOCAL strings] and from Telltale Editor's reimplementation [SRC TE `EngineLuaAPI.cpp` L323-535, `ResourceRegistry.cpp` L1139-1154, L2790-2805].

- **Duplicate set names:** the higher `descriptionPriority` wins; on a tie the first registration is kept.
- **Main set**, per `enableMode`:
  - `constant` → static;
  - `bootable` → dynamic + bootable;
  - `localization` → dynamic + sticky.

  If `logicalDestination` is not `"<>"`, the location `<Name>` is mapped into the destination location at `priority`.
- **Game-data set:** at `gameDataPriority` (0), maps every archive into `<Name>`. The filename suffix sets the cache mode: `_mem` → mem, `_sync` → hddsync, otherwise hdd.
- **Enabled at boot (retail):** every game-data set plus every `constant` main set. `bootable` and `localization` sets are enabled later by game scripts, e.g. on loading an episode or choosing Jesse's gender.
- **Lookup:** each logical location keeps a priority-ordered stack, and the highest priority is searched first; the first hit wins.
  - Example: patch set `PC_103_Boot` (priority 350, destination `<Boot>`) shadows Boot's own game data (0).

**Resource sets in GameApp.exe** [EXE, S1; sp2h RE, `research/2026-10-10/sp2h/exe_order_model.dart`]:
- **One set per `setName`.** `ResourceSetCreate(name, prio, …)` (0x741210) creates the set only if absent, so the first call fixes its priority and flags. Later calls for the same name do nothing. No S1 script calls it or `ResourceSetChangePriority`.
- **Mappings carry no priority.** `ResourceSetMapLocation` (0x741480 → 0x5ef700) appends {src, dest} to the set in call order.
- **Enable applies the priority.** `ResourceSetEnable` (0x741920 → 0x5f0050) inserts every mapping of the set into its destination's child multiset (0x4f22c0, 0x4f3ea0), all at the set's priority at that moment.
  - Children sort by priority, highest first; equal priorities keep insertion (enable) order.
  - If any of the set's locations is missing, the set waits on a pending list instead (0xe006e8).
- **Boot order.** `AssembleResources` enables every game-data set (priority 0, archives in list order) and every `constant` main set before any script runs. A boot set therefore beats an equal-priority set that a script enables later.
- **Lookup.** `ResourceFinder::LocateResource` (0x559820) walks depth-first from `<>` (slot 9, 0x4f2d80) in child order; the first location holding the name wins.
- **Discovery** [INF]: the loader (0x4fc7b0) runs `_res*` files in `std::less<String>` order, i.e. byte order. So `_resdesc_50_Shaders.lua` wins the `Shaders` name tie, as we assumed.
- **Visit order is random per launch.** `AssembleResources` walks `pairs(_resourceRegistry)`, and the exe's Lua 5.2.3 seeds its string hash from `time()` and heap addresses.
  - A set that several descriptions share therefore gets a random first member. Its priority and its mapping order change every launch. In S1 these are `JesseMale` ×5, `JesseMale101` ×3, `JesseMale102` ×2, `JesseMaleChores101/102` ×2, `Chinese` ×7 and `Russian` ×6.
  - **Our fixed outcome:** registration order, with a shared set's members together, highest priority first. The set's priority is then its maximum. This is one real launch, chosen because it agrees with the per-description model on every file the launch order doesn't decide.
  - For male Jesse in Ep101, 143 files differ between launches: 69 chores among `PC_P_J101`, `JesseMale101` and `JesseMaleChores101`, and 74 Jesse meshes/textures in the `JesseMale` tree. S2 has no shared setNames [LOCAL].

### Episode boot [LOCAL: S1 scripts + data, plans 2h and 2h review; EXE where noted]

The game plays one episode at a time:
- `SubProject_Boot` / `SubProject_Switch` (`SubProject.lua`) enable {the project's own set} ∪ {the sets its config prop lists under `SubProject - Resource Sets`} ∪ {the caller's list}.
  - The switch path calls `ResetGame(firstScript, sets)`.
  - `Menu_StartEpisode` → `SubProject_StartEpisode(name)` passes no extra sets, and neither does any `Game_EndEpisode` caller.
- The constant sets stay on, including every constant `PC_*` patch set mapped into `<Boot>/<Menu>/<UI>/<Project>/<Minecraft10x>`.
- A set is enabled by its `setName`, which brings every description that joins it. For example, `PC_P_J101` / `PC_DLOG_J101` join `JesseMale101`, `PC_P_JC101` joins `JesseMaleChores101`, and `PC_103/104/105_Male` and `PC_D102_Male` join `JesseMale`.

**Ep101 (S1) enables, in this order** (the order breaks equal-priority ties):

| Set | Why |
|---|---|
| `Minecraft101` | the episode itself |
| `UI`, `Menu` | `Episode.prop` lists `SubProject - Resource Sets` = `["UI","Menu"]`; `Minecraft101.prop` inherits it |
| male Jesse only: `JesseMale`, `JesseMale101`, `JesseMaleChores101` | sticky localization sets that `PlayerChoice.lua` enables for choices 4–6; choices 1–3 (female) are the base data |

**Ep102 (S1) enables** the same shape [LOCAL: `Minecraft102.prop` and the slice's `resource_sets.json`, 2026-10-17]: `Minecraft102` (priority 102), `UI`, `Menu`, and for male Jesse `JesseMale` (125), `JesseMale102` (130), `JesseMaleChores102` (120). `Minecraft102.prop`: `Episode - Number` 102, `Episode - First Script` **PreviouslyOn**, title "Assembly Required". The constant patches into `<Minecraft102>` are `PC_P_M102` (550), `PC_105_M102` (475), `PC_104_M102` (400) and `PC_103_M102` (350).

**Ep103 (S1) enables** the same shape again [LOCAL: `Minecraft103.prop` and the slice's `resource_sets.json`, 2026-10-20]: `Minecraft103` (priority 103), `UI`, `Menu`, and for male Jesse `JesseMale` (125), `JesseMale103` (130), `JesseMaleChores103` (120). `Minecraft103.prop`: `Episode - Number` 103, `Episode - First Script` **PreviouslyOn**, title "The Last Place You Look". Its recap adds six shipped copies named `adv_previouslyOn<Scene>` (SorenInterior twice, TownFairDestroyed, WildernessTile, MagnusInterior or EllieCourtyard by the Ep101 branch, TempleHubDusk). The copies' `obj_*Blocks.prop` agents (Magnus's towers, the Ellie courtyard machines, the gatling gun) name block meshes that ship only in `Minecraft102`, which Ep103 doesn't enable (EpisodeSystem.lua toggles only language and platform sets), so the game loads those agents without meshes: a true absence. `persistent.prop` adds under `Minecraft103` `Episode 102 - Fell into Maze` (a node GUID; generatedLog102B has it, 102A not) and `Episode 101 - Build Choice`, a `Map<String,String>` of value → expression that PersistentLogic.lua walks with the container's `:iterator()` and sets to the first value whose expression holds (101A: `Creeper`, 101B: `Enderman`) [LOCAL].

**Ep105 (S1) enables** the same shape [LOCAL: `Minecraft105.prop` and the slice's `resource_sets.json`, 2026-10-25]: `Minecraft105`, `UI`, `Menu`, and for male Jesse `JesseMale`, `JesseMale105`, `JesseMaleChores105`. `Minecraft105.prop`: `Episode - Number` 105, title "Order Up!", `Episode - First Script` **JungleFortressNight**: Ep105 has **no recap** (no PreviouslyOn scene, no `adv_previouslyOn*` copies). JungleFortressNight.lua calls `PersistentLogic_SetGameLogic()` itself (when not a debug start), so the choice hand-over happens there. Ten 3D scenes in the "Script to Scene Map": adv_jungleFortressNight, adv_jungleFortress, adv_villagePyramidBeacon105, adv_orderHallTreasureRoom, adv_skylandTown, adv_skylandSpeakeasy, adv_skylandThroneRoom, adv_skylandThroneRoomNight, adv_newWorld, adv_skylandTownDestroyed. `persistent.prop` adds under `Minecraft105` `Episode 104 - Lukas Left`, `Lukas Pissed` (two GUIDs, `|`), `Took Cake` and `Armor Choice` (a value → expression Map, "1"…"8"); generatedLog104A has none of the first three and armor "3", 104B all three and armor "3" [LOCAL].

**Starting an episode from the menu** [LOCAL Menu_EpisodeSelect.lua, Menu_Main.lua]: `Menu_StartEpisode(n)` → `SubProject_StartEpisode("Minecraft10" .. n)`. For n > 1 on a slot whose last finished episode is earlier, the menu first asks to randomise choices: `Menu_EpisodeSelect_GenerateChoices` sets the slot's `Episodes Skipped` (",1" for Ep102 on a fresh slot) and `Generated Choices ID` = `RandomInt(1, 2)`. ChoiceStats.lua then reads the skipped episodes' choices from the shipped `generatedLog10<n>A/B.estore` (A for 1, B for 2), and the played ones from the slot's own event log (`_<slot>_id.estore`, tag "Executing Dialog Node", node GUIDs). `persistent.prop` maps each episode's logic keys (e.g. "Episode 101 - Chose Ellie") to expressions over those GUIDs; `PersistentLogic_SetGameLogic` (PreviouslyOn.lua) writes them into the game logic. Note `getLogData` returns early (no choices at all) unless the slot's own `_<slot>_id.estore` exists, which `Menu_StartEpisode`'s `EventLog_Start` makes.
  - The shipped sets [LOCAL, generatedLog101A/B]: A has "Chose Ellie" false, "Traded Sword" false, "Saved Petra", "Entered Portal First" and the three "Crafted …" true; B has "Chose Ellie" and "Traded Sword" true and the rest false.
  - Port: `GameSession.bootEpisode(set, choices:)` runs these menu steps (GenerateChoices unless `save`, CheckSkipped, SetEpisode, Menu_StartEpisode's event-log start and "Begin Episode") in a system script state before the reset. The player's `--choices=random|A|B|save` (and the launcher's New game buttons for a later episode) pick them; the route header's start records the set the game read (`choices`, and `choicesAsked`).

**What male Jesse's sets change in Ep105** [LOCAL catalog; ORACLE 2026-10-28, VM 1 harness, Ep105 "Skyland Throne Room Night" debug start]:
- **Chores retimed to the male recordings.** `JesseMaleChores10x` (and some `JesseMale10x`) carry copies of base chores with `mSynchronizedToLocalization` flags 257 (base copies: 1) whose blocks and control-curve keys were moved so each line's block fits the male take; the animation resources' `Time` curves were squeezed with them, so a chore whose male line is much shorter plays its animations that much faster. The exe plays these copies: with male Jesse `ChoreGetLength` answers `env_skylandThroneRoomNight_cs_saveIsa_1.chore` 1.023 s (female 2.65), `cs_keepMoving_1` 12.854 (14.3), and `cs_isaShowsUp_9` 3.15, the `JesseMale105` copy (priority 134) over `JesseMaleChores105`'s 2.877 and the base 4.93. The copies that win (the episode slices' chores) differ from the base in 476 (Ep101), 35, 41, 778, 586 (Ep105), 513, 535 and 472 (Ep108) chores; shorter than 0.8 of the base: 41, 5, 4, 73, 61, 20, 22, 20; the shortest go to 0.3–0.4 (Ep104 `env_farlandsSwamp_ambient_eat_potato4` 5.37 → 1.62 s, Ep105 `cs_saveIsa_1` "Gotcha!": a 2.0 s run animation in 0.86 s; `cs_partingWays_14` plays `JesseMale105`'s 3.38 s copy, which the exe answers too, over `JesseMaleChores105`'s 1.81 s). The exe plays the squeeze as the data says, frame for frame [ORACLE 2026-10-28, harness, fixed 1/60 and 1/30 s steps at the same chore times as the port]: in `cs_keepMoving_1` Jesse's turn (63° → 132°) runs from chore time 6.52 to 6.78 s in both (20.5° per 1/15 s; the base copy's `skM1_minecraftGM_turnL45` takes 1.0 s, the male copy's 0.426 s), and in `cs_saveIsa_1` Jesse runs 5.44 → 8.05 m in its first 0.25 s in both (exe frames `data/work/coordinator/agents/audio5/exe_saveisa1/`, positions equal to 3 decimals); chore time advances 1:1 with game time in both, and the run's game clock never ran ahead of the wall clock (trace: dt = wall on every frame). Squeezed clips in `cs_keepMoving_1` play at 1.7–2.7× their natural speed, the nested mood-transition faces up to 7×. This is the "sped up" scenes of run 20261027-213511 (dumps 4, 31, 33, 34, 35) as the shipped game plays them.
- **Line texts from another script revision.** The `JesseMale105_dlog` copies of Ep105's `*_english.landb` differ from the base text in 693 lines, for every speaker; both genders' recordings say the base text (vosk transcripts: 367407403 "Bingo" in both copies, landb male "Bingo. Treasure ho, guys."; 367433948 "Poor dead bush. Barely more than a bundle of sticks.", male landb "Poor dead bush."; Ivor's 367457342 "And you didn't say anything?", male landb adds "I was getting ready to punch trees over here!"). The exe shows the male text: playing `env_skylandThroneRoomNight_use_bush_1.chore` with male Jesse, `SubtitleGetText` answers "Poor dead bush." for 367433948. Ep102's male landbs differ in 32 lines, Ep103/104's in none. So with male Jesse the shipped Ep105 subtitles often say more or less than the voice (run 20261027-213511 dumps 5, 6, 22, 30, 33, 54).

**Scenes a dialog plays in** [LOCAL Game.lua, SceneLoader.lua, Ep102 data]: Game.lua's scene dialog is the scene agent's `Scene - Dialog`, so one dialog can serve several scenes (Ep102's `adv_templeHub` and `adv_templeHubDusk` both name `env_templeHub.dlog`; "Dialog to Scene Map" lists only the first). Ep102's recap (`PreviouslyOn.lua` → `SceneLoader_Init`) reads `Preload - Scene for Node Chain` off each "Cutscenes" chain head of `env_previouslyOn.dlog` and adds those scenes one chain at a time over `adv_previouslyOnMC102`, which stays open: `adv_forestStage101`, `adv_townFairHall101`, `adv_wildernessTile101`, `adv_theNetherStation101`, `adv_templeHubNight101`, `adv_templeHubInterior101`, `adv_townFairDestroyed101`, `adv_templeHub101` (copies shipped in Ep102's archives). The episode slice walks all of them as 3D scenes. The copies are only the `.scene` files: 16 chores their agents' props name ("Walk Animation - Idle" AnimOrChore values such as `adv_forestStage_crowdPart1.chore` on `dummy_crowdIdleManager`, `adv_townFairHall_genericMaleA.chore` on the GenericFemaleFair crowd, the `cam_*_drift` cameras' idles) exist only in `Minecraft101` and `JesseMaleChores101` [LOCAL catalog], and neither set is on in Ep102: Minecraft101 isn't in its switch list and `PlayerChoice_Set` disables `JesseMaleChores101`…`108` before enabling `JesseMaleChores102`. So the game can't load them during the recap and those base layers don't play; the slicer lists them as "named, but not in this boot" and the game warns "… not in the slice". A true absence, like Nohr in the Dusk cutscene.

**The main menu after an episode enables Minecraft101** [LOCAL Menu.prop; ORACLE 2026-10-27, VM 1]: `Game_EndEpisode("Menu", "Menu_Main")` → `SubProject_Switch("Menu", …)`, and `Menu.prop`'s `SubProject - Resource Sets` is `["Minecraft101", "UI"]`, so the reset enables Menu, Minecraft101 and UI and disables the episode's own set. The harness read it in the exe: during Ep108's World Chicken Zombie `ResourceSetEnabled("Minecraft101")` is false, `ResourceSetEnabled("Minecraft108")` true and `ResourceExists("adv_townFairHall_genericMaleA.chore")` false; at the main menu that follows, the reverse, and the key art's GenericMaleFair/GenericFemaleFair crowd plays `adv_townFairHall_genericMaleA/B.chore` (their "Walk Animation - Idle"). The key art (adv_keyArt101.scene) names four files only Minecraft101 holds: those two idles, `adv_townFair_genericCharactersStage1.chore` (nested in `adv_townFairUIMenu_backgroundCharacters.chore`, the idle of `dummy_charactersADVManager`: the crowd walking the street from 31 s) and `obj_boothTownFairRainbowBeaconSwitcherBlocks_block.d3dmesh` (the beacon booth's blocks).
  - Port (fix-s1bugs): an episode slice also walks the scenes the Menu set's scripts name in the Menu project's boot and keeps the files of their closure its own boot lacks, listed in the manifest's `setFiles` by the set that makes them loadable (a patch set's: the owner of its destination). `SliceIndex` loads a chore or file listed there only while the session's set is enabled, so Ep102's recap copy of adv_townFairHall, which names the same idles with Minecraft101 off, still plays none. Ep101's slice is unchanged (its boot holds them); Ep102–108 need a reslice.
  - The crowd's idles start at random (WalkAnimator 0x6dd513: "Idle Force Start" −1 and "Idle Scale Range" 0.85–1.15 from module_walk_animator.prop: a random start time and speed per agent), so the key art's crowd stands and walks differently in every launch of the exe too; the key art chore itself (cameras, booths, the posed characters) matches the exe at the same chore time [ORACLE: 12 frames at chore times 9–42 s, data/reference/oracle/s1bugs-menu].

**Ep101's end hands over through the menu, not directly** [LOCAL NextTimeOn.lua]: `NextTimeOn_EndEpisode` → `Menu_EndEpisode("Minecraft101")` (the end-of-episode menu and credits), then `Game_EndEpisode("Menu", "Menu_Main")` → the main menu; Ep102 starts from Episode Select.

**Not enabled:**
- `Boot`, which isn't in the switch list.
- The other episodes' bootable sets and voice sets.
- Platform sets: `resourceSets.prop` "Platforms" lists Android, iOS, consoles and `Win10` (the Windows Store build), and `Project.lua` enables one only for Win10 and consoles. The GOG PC build matches none [INF: we treat the PC build as not-Win10].
- Language sets: the retail path in `_system.lua` enables only a sticky set named after the user's language, and S1 registers no `English` set.
- Unregistered archives.

**The male patches lose to the base patch** [EXE]: `PC_P_M101` is constant and enabled at boot at priority 550. `JesseMale101`'s set is at most 550 and is enabled later, so `PC_P_M101` wins every tie in `<Minecraft101>`.
- So the male dialog and landb patches `PC_P_J101` and `PC_DLOG_J101` never win a file that `PC_P_M101` also holds (122 files in Ep101).
- `PC_P_JC101` (60 files) and `PC_P_JC102` (281) are shadowed completely. The shipped game behaves this way, and the port keeps it.

**Why it matters:** the global "winner" view picks later episodes' copies. For example:
- `env_theEnd.dlog` is 60,827 B globally but 2,194 B in Ep101 (`PC_P_M101`);
- `skM1_jesse.prop` is 1,581 B globally against 1,319 B in Ep101;
- `env_forestTreehouse.dlog` is 110,671 B from `PC_P_M101`.

Slice diffs are in `docs/reports/2026-10-10-sp2h-episode-mount.md`.

`mcsm slice` mounts this profile (`--episode`, inferred from the scene, and `--jesse`, default male).

Observed by the unpacker [LOCAL]:
- `gameDataArchives` is **optional**. Some sets register no game data at all, e.g. S1 `_resdesc_50_Chinese102.lua` (a localization set mapped into `<Minecraft102>`).
- Every archive named by a loose descriptor exists on disk in both seasons.
- Archives on disk that no loose descriptor references:
  - **S1 (3):** `MCSM_pc_DebugMenu_all`, `MCSM_pc_JesseMale107_dlog`, `MCSM_pc_JesseMale108_dlog`.
  - **S2 (20):** all localisation data, including `MC2_{Ar,Ch,De,Es,Fr,Pt,Ru,TC}_Minecraft20{2,3}_*_data`, `MC2_Jp_Minecraft203_Jp_data`, and `MC2_pc_{Arabic,Chinese,Traditional_Chinese}_compressed`.

  These are probably registered at runtime by scripts, or by descriptors inside archives (still to check). The VFS mounts them last, flagged as unregistered.

- **Duplicate set names happen.** In S1, `_resdesc_50_Shaders.lua`, `…Shaders102.lua`, `…Shaders103.lua` and `…Shaders104.lua` all register a set named `Shaders` with `descriptionPriority = 1000`. Shaders105–108 use distinct names.
  - The engine discovers descriptors in byte order [INF from 0x4fc7b0], so the first in sorted filename order wins (`_resdesc_50_Shaders.lua` → `MCSM_pc_Shaders_mem`). The other archives are reported as *unmounted* (superseded), not unregistered.
  - This only matters for D3D shaders, which the port does not use.

Settled [EXE]: archives of one set are searched in list order (game data at priority 0, ties in insertion order).

Not yet known: the meaning of "50" in the filenames.

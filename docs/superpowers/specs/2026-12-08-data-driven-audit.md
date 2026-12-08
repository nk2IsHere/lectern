# Game content in code: the audit for 0.4.0

This audit lists every place in the tool (`tools/mcsm`), the player (`apps/mcsm_player`), the UI kit
(`packages/mcsm_ui`), the mods (`mods/`), `mcsm_setup`, `mcsm_paths`, `mcsm_game`, the converters (`mcsm_convert`)
and the season tables of `telltale` that holds game content, or a game-specific list, name, count, path or label,
in code. It was made on main at 1fc7a24bc by reading the code and by searching it for season and episode literals,
the Jesse choice, scene, texture, sound and set names, counts and season loops. Tests are left out: their fixtures
follow the code. The [design](2026-12-08-data-driven-0.4.0.md) fixes the findings with the owner's decisions; where a
row's kind or fix differs from it, the design holds.

## Kinds

- **A, defined by the game.** The game's own data holds it: its Lua, props, resource sets or archives. The fix reads
  it from there and drops the constant.
- **B, our own choice.** It goes into a declaration that the base game ships and mods extend: which slices exist and
  their purpose, the variants and their labels, the seasons and their install recognition, the menu's look, the
  estimates' measured constants.
- **C, a rule of the exe.** The code reproduces what GameApp.exe or Minecraft2.exe does, mostly with a source tag.
  It stays in code: the one-engine decision keeps the season tables and rule presets as compiled Dart and a mod
  changes the game's data or Lua, not these rules.

## Summary

105 findings: 11 of kind A, 56 of kind B and 38 of kind C. A finding that mixes kinds counts under its main kind
and gives the other in its row.

The ten biggest items:

1. `gameSlices` (T1 to T3): every slice of both seasons, their slicer arguments and the check slices' added scenes.
2. The Jesse choice as male and female in the tool, the catalog, the setup, Settings and More Options (T5, T6, C2,
   J2 to J4, U8, U9).
3. The slicer's command-line arguments in each overlay's `metadata.yml` as `slice:` (T8).
4. The episode counts 8 and 5 in five places, which the game's `ui_episode_info.prop` holds as "Episode Count"
   (S1, U1, U2, U7, L2, K1).
5. The setup's measured constants per season and per Jesse: bytes, minutes and staging (U3, U4).
6. The seasons as code: the lists `['s1', 's2']`, the loops over `const [1, 2]`, the options `--s1` and `--s2`, the
   labels "Season One" and "Season Two" and the setup's season choice (T4, T9, T10, C5, C6, U11, U12, U19).
7. The install recognition by exe name, archive prefix and app bundle name (S2, I1 to I4).
8. The catalog's purpose of an overlay from its name, `^ep\d{3}$`, with the check slices made and shown in every
   build (T1, C1, C4).
9. The menu's music events and its picture lists (K1, K3, C10, U13).
10. The main menu's look per season: `seasonOneDir` and `seasonTwoDir`, `MenuLook`, S1's colour, fonts and art and
    the setup's backdrop (K2, K6 to K8, C8, C9, U14 to U16).

## Checked against the game's data

The kind A rows below were checked on the converted seasons of the Mac's game folder, read only.

- `ui_episode_info.prop` holds "Episode Count" as 8 in S1 and 5 in S2 (the same key, symbol `9a66e3c2a2635daa`). S1's
  `Menu_EpisodeSelect.lua:11` and S2's `Menu_Episodes.lua:11` read it: `PropertyGet("ui_episode_info.prop", "Episode
  Count")`.
- Each episode's set has a config prop (`Minecraft101.prop` to `Minecraft108.prop`, `Minecraft201.prop` to
  `Minecraft205.prop`) with "Episode - Number" and "Episode - First Script", which the slicer reads already
  (`episode_profile.dart:98`, `slice_episode.dart:103`). The installs register one `_resdesc_50_Minecraft<n>.lua`
  per episode.
- S2's key art chore `ui_keyArt.chore` and S1's scene `ui_bgMusic_menuMain.scene` hold their music as
  `SoundEventName` keys with event GUIDs, which the season's `events.json` resolves. `Menu_Main.lua` gives the chore
  and the scene as `kKeyArtChore` (S2) and `kBGMusicScene` (S1).
- S2's season holds `ui_carouselDisplay_imageEpisode<n>_jesse1` for episodes 1, 3 and 4 alone.

## The tool's slice list and game update

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| T1 | `tools/mcsm/lib/src/commands/game_command.dart:44-76` | `gameSlices`: S1's episodes 1 to 8 and S2's 1 to 5 as `ep10$e` and `ep20$e` with `--episode=Minecraft10$e --views`, then the two check slices | B, A for the episodes | The episodes come from each season's data; the check slices and a mod's slices come from `slices.yml` |
| T2 | `game_command.dart:23-37` | `_treehouseUi` and `_treasureRoomUi`: the UI and logic scenes the two check slices add | B | A field of the slice's declaration; a mod's scene slice gives its own |
| T3 | `game_command.dart:52-58` | `--episode=Minecraft101` of the treehouse | A | The slicer finds the episode set that holds a scene (`slice_command.dart:20`) |
| T4 | `game_command.dart:112,125,142,223,233-234,517-518`, `game_update_command.dart:44,103-104,239` | `allowed: ['s1', 's2']`, the options `--s1` and `--s2`, loops over both seasons | B | The allowed values and the install options come from `seasons.yml` |
| T5 | `tools/mcsm/lib/src/game/game_migrate_work.dart:17-53`, `game_command.dart:191-200,269-276` | A female overlay is `<name>_female` sliced with `--jesse=female`; `femaleSlices` | B | A variant record gives the value, the overlay's suffix and the slicer field |
| T6 | `game_update_command.dart:28-54,228-262,436,446,586,692-716` | `--female` and `--no-female`, each episode followed by its `_female` overlay, checks by suffix | B | Generic over the optional variants of `variants.yml` |
| T7 | `game_update_command.dart:332,552,770` | A season is made from its first entry in `gameSlices` | B, A for the default | The season's `base:`, by default its first episode |
| T8 | `tools/mcsm/lib/src/game/game_metadata.dart:57`, `game_remake.dart:256`, `game_migrate_work.dart:26,125` | `metadata.yml`'s `slice:` holds the slicer's command-line arguments; remakes and migrations slice with them | B | The overlay's name leads to its declaration; `slice:` goes (design, "Migration") |
| T9 | `game_migrate.dart:43`, `game_foreign.dart:15`, `game_migrate_work.dart:25` | `const _seasons = ['s1', 's2']` and a test for those two folder names | B | The declared seasons |
| T10 | `tools/mcsm/lib/src/game/install_lookup.dart:76` | The shorthands `s1` and `s2`, `MCSM_S1`, `MCSM_S2` and `$MCSM_INSTALLS/<season>` | B | The declared season ids |
| T11 | `tools/mcsm/lib/src/slice/slice_episode.dart:133-139` | `episodeSliceName`: `ep` and the set's digits, `_female` after it | B | The episode overlays' rule stays; the suffix comes from the variant and a declared slice gives its name |
| T12 | `slice_command.dart:56-60`, `episode_profile.dart:7-8` | `--jesse` with `male` and `female`, `JesseVoice` | C | The voice sets that PlayerChoice.lua enables [SRC]. The declaration's `jesse:` maps to it |
| T13 | `game_migrations.dart:60,103,120` | Migration steps limited to one season | C | Our format's history, code by the production design's "Migrations" |
| T14 | `tools/mcsm/lib/src/commands/cook_command.dart:195` | S1's cook layout | C | A marked season path |
| T15 | `tools/mcsm/lib/mcsm_tool.dart:25` | The tool's description with the game's title | B | Low; the title from the seasons' labels or kept as the app's text |

## The slicer and the cook

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| L1 | `tools/mcsm/lib/src/slice/slice_season.dart:39-49` | The sets `JesseMale`, `JesseMale<n>`, `JesseMaleChores<n>` | C | [SRC PlayerChoice.lua] |
| L2 | `slice_season.dart:50-87` | S2's extra roots: `dialog_system_settings.dss`, `LanguageLookup.llm`, `skM1_jesse201_<part><A-F>`, the carousel's pictures for episodes 1 to 5 and Jesses 1 to 12 | C, A for the 5 | The 5 is "Episode Count"; the 12 is twice `jesseLooks` |
| L3 | `slice_season.dart:88-95` | `Armored1` to `Armored8`, `EllieArmor`, `MagnusArmor`, `TimArmor`, `PremiumArmor` | C | kJesseOutfits of PlayerChoice.lua [SRC]. A later step may read the table from the script's constants |
| L4 | `slice_season.dart:97-100` | `exampleGameSave01` to `99` | C | [SRC Menu_SaveFileCreator.lua] |
| L5 | `slice_season.dart:18-21,108-117` | The choice logs' prefixes `generatedLog10` and `generatedLog20` | C | [SRC ChoiceStats.lua, SaveLoad.lua] |
| L6 | `slice_shaders.dart:22-28` | `shaderPacks`: the five `MC2_pc_Shaders*.t3fxpack` names | A | The install's `*.t3fxpack` files; the rule that `_mem` comes first stays (formats/s2/shaders.md) |
| L7 | `tools/mcsm/lib/src/cook/cook_schedule_flow.dart:18-22` | `engineTextures`: `random_lookup`, `smaa_area_lookup`, `smaa_search_lookup` | C | The engine samples them in every frame (formats/port/slice.md) |
| L8 | `slice_menu.dart:4,8` | `ui_menuMain.scene` and `ui_menu.dlog` | C | [SRC Menu.lua, MenuUtils.lua] |
| L9 | `slice_job.dart:348-356`, `cook_agents.dart:62-68` | `ui_overlay.scene` over every scene | C | UI.lua's init adds it |
| L10 | `packages/mcsm_convert/lib/src/slice/slice_names.dart:183-188`, `packages/mcsm_game/lib/src/ui/style.dart:24-25` | The keys `Style Guide` to `Style Guide5` | C | The engine's Style component (formats walking.md) |
| L11 | `tools/mcsm/lib/src/setup/setup_ui.dart:42-47`, `setup_audio.dart:53-58` | The `Menu` set, `Master Bank.bank`, the bank maps `_project` and `menu` | C | The Menu boot's own files |

## The season tables

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| S1 | `packages/telltale/lib/src/game/profile.dart:46,73` | `episodeCount` 8 and 5 [LOCAL] | A | "Episode Count" of `ui_episode_info.prop` |
| S2 | `profile.dart:46-75` | `title`, `exeName`, `archivePrefix` | B | Install recognition and labels in `seasons.yml` |
| S3 | `profile.dart:44-75` | The Blowfish keys, `enlighten`, the traced builds | C | Format and exe facts the readers need |
| S4 | `packages/mcsm_game/lib/src/scenes/season.dart:94-120` | `exe`, `luaProfile`, `engineRules`, `markupFonts`, `linearUiBlend`, `menuTextScript`, `sharedStore` | C | The one-engine decision |
| S5 | `season.dart:97,110` | `firstEpisodeSet` `Minecraft101` and `Minecraft201` | A | The season's set with the lowest "Episode - Number" |
| S6 | `season.dart:98-100,111-113` | `beginEpisodePrefix`, `newGamePlayerChoice`, `jesseLooks`, `newGameSave` | C | [SRC Menu_Main.lua, PlayerChoice.lua, Menu_SaveFileCreator.lua] |
| S7 | `season.dart:101`, `packages/mcsm_game/lib/src/session/session_boot.dart:39,253-276` | The treehouse slice's start: `ForestTreehouse.lua` and the prologue's exit state (`logic_script`, `logic_game`, `logic_saveload` values) | B | The check slice's declaration gives its start script and seed values; a mod's scene slice gives its own |
| S8 | `packages/mcsm_paths/lib/mcsm_paths.dart:44` | `defaultSeason = 's1'` | B | Low; the first declared season |
| S9 | `apps/mcsm_player/lib/src/app/launch/args.dart:490` | A run without `--slice` plays `ep101` | B | The first play slice of the first season |

## The install detection

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| I1 | `packages/mcsm_setup/lib/src/game_folder.dart:47-66` | A season is recognised by `GameProfile`'s exe name and archive prefix | B | The season's `exe:` and `archives:` fields |
| I2 | `packages/mcsm_setup/lib/src/find_installs.dart:125` | The Mac version's bundle starts with `minecraft` | B | The season's `mac app:` field |
| I3 | `find_installs.dart:131-134` | `$MCSM_INSTALLS` and the checkout hold `s1/` and `s2/` | B | The declared season ids |
| I4 | `packages/mcsm_setup/lib/src/check_install.dart:183-189` | The messages with the title, `GameApp.exe` and `Minecraft2.exe` | B | The seasons' labels and exe names |
| I5 | `check_install.dart:74-80` | `bootDescriptors`, the five `_resdesc_50_*.lua` every boot registers | C | [LOCAL] facts of both installs |
| I6 | `packages/mcsm_setup/lib/src/probes.dart:27` | The type names the probes look for | C | The slicer's needs of the exe |

The stores' folders and registry keys (`find_installs.dart:8-128`) are not game content: they find any game of a
store and the recognition above picks the seasons.

## The catalog and the episode menu

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| C1 | `apps/mcsm_player/lib/src/app/menu/game_catalog.dart:80` | `isEpisode`: an overlay whose name has the form `ep` and three digits | B | The slice's `purpose:` |
| C2 | `game_catalog.dart:18,125,152-170,215` | `male` as the default Jesse and the first of a group | B | The variant's base value |
| C3 | `game_catalog.dart:75-76` | The episode's number from its set's last two digits | A | "Episode - Number", recorded in the manifest |
| C4 | `game_catalog.dart:84-90` | A scene slice's label made from its scene's name | B | The slice's `label:` |
| C5 | `game_catalog.dart:122` | The season's number from the manifest's `s1` | B | The season's place in `seasons.yml` |
| C6 | `episode_pages.dart:30`, `setup/setup_texts.dart:10`, `menu_look.dart:10-11`, `setup/setup_data.dart:323-326` | "Season One" and "Season Two" | B | The season's `label:` |
| C7 | `episode_pages.dart:32-43` | The parser `^ep([12])(\d\d)(_female)?$` and "with the female Jesse" | B | The catalog's entry and the variant's label |
| C8 | `episode_pages.dart:28` | S1's heading colour `#f2a33a` | B | The UI mod's `menu.yml` of S1 |
| C9 | `episode_pages.dart:95-125`, `conversion_status.dart:337-343` | S1's cards take our made art or `ui_seasonPass_seasonOne*`, S2's the display art | B | The UI mod's `menu.yml` per season |
| C10 | `episode_pages.dart:113` | `_jesseArt = {1, 3, 4}`, S2's episodes with a picture per Jesse | A | The picture exists in the season |
| C11 | `episode_pages.dart:157-213,191,428`, `game_menu.dart:412` | S2's first episode imports S1's playthroughs | B | The season's `follows:`; the import itself is S2's Menu_SaveFileCreator (C) |
| C12 | `menu_pages.dart:26-90` | The nodes of `ui_menu.dlog` that the pages draw; `epi_title<n>` in S1 | C | [SRC Menu_Main.lua, Menu_Options.lua] |
| C13 | `menu_pages.dart:92` | `ui_carouselDisplay_imageEpisode<n>` | C | [SRC UI_CarouselElementEpisode.lua] |
| C14 | `credits_data.dart:65-100` | Each season's credits dialog form | C | The shipped dialogs differ |
| C15 | `tab_pages.dart:284` | The note on a line of `about_text` | C | The line's content in S2's text |

## The main menu's kit and look

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| K1 | `menu/menu_kit.dart:34-44` | `menuArt`: the carousel's pictures 1 to 5, `ui_seasonPass_*`, `ui_gamma_image`, `ui_menu_title` | A, C for the names | The count from "Episode Count" |
| K2 | `menu_kit.dart:53-56,71-72,100,146` | `seasonOneDir` and `seasonTwoDir`, S2 as the kit's season | B | The declared seasons and the UI mod's kit season |
| K3 | `menu_kit.dart:241,246` | The music events `MUS_MakeIt_105_Main` and `mus_ivorLight_MainMenu` | A | The sound keys of `ui_keyArt.chore` and `ui_bgMusic_menuMain.scene`; a mod that changes them changes the menu's music |
| K4 | `menu_kit.dart:250-251` | S1's UI sounds' event folder | C | [LOCAL S1 Master Bank.strings.bank]; it may join `mods/ui/s1/ui_sounds.yml` |
| K5 | `menu_kit.dart:59-62,80` | `mods/ui/made` as the player's own kit | B | Low; the UI mod's own field |
| K6 | `menu_look.dart:9-21` | `MenuLook`: one look per season, saved as `s2` and `s1` | B | One look per declared season |
| K7 | `menu_look.dart:49-50` | The still art `episode_art_ep101` and S2's first key art | B | The UI mod's `menu.yml` |
| K8 | `menu_look.dart:54-58` | S1's fonts `mojangBitmap_*` in place of S2's | B | The UI mod's `menu.yml` of S1 |
| K9 | `menu_volumes.dart:40` | The stores of `s2` and `s1` | B | The declared seasons |
| K10 | `apps/mcsm_player/lib/src/app/session/session.dart:198-213` | In play the kit loads from `s2` with `s1` behind it | B | The UI mod's kit season |
| K11 | `main_page_art.dart:74-76` | The logos of prismarine, Telltale and Mojang | B | Low; the app's own pictures |
| K12 | `apps/mcsm_player/lib/src/app/brightness.dart:222-238`, `packages/mcsm_ui/lib/src/menu/loading_screen.dart:12` | `ui_gamma_image`, `ui_menu_title`, `ui_loadingScreenIcon` | C | Shipped screens |
| K13 | `menu_service.dart:139-149` | `prefKeys` | C | [SRC Menu_Options.lua]; a setting that a mod adds comes with its own screen |
| K14 | `menu_service.dart:482-519` | `ui_diagram.scene` and its parents | C | The shipped controls diagram |
| K15 | `apps/mcsm_player/lib/src/app/session/plan_maker.dart:82` | S2's pass set against S1's | C | The look owns the two pass sets |

## The Jesse choice in the menus

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| J1 | `apps/mcsm_player/lib/src/app/menu/jesse_choice.dart:10-76` | The looks, "Female n" and "Male n", the portraits, S2's backdrop, the look carried into S2 | C | [SRC PlayerChoice.lua, Menu_CharacterSelect.lua]; the link from a look to the variant `female` is B |
| J2 | `tab_pages.dart:180-222` | More Options' Jesse row and "Female Jesse is not converted for this episode" | B | The variant's label |
| J3 | `apps/mcsm_player/lib/src/app/setup/game_tab.dart:102-110` | Settings, Game's "Female Jesse" with Add and Remove | B | One row per optional variant |
| J4 | `episode_pages.dart:40,475` | "with the female Jesse", "Jesse:" | B | The variant's label |

## The setup

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| U1 | `apps/mcsm_player/lib/src/app/setup/setup_progress.dart:7-11` | `plannedEpisodes`: `s == 1 ? 8 : 5` and the names `ep<s><nn>` | A, B for the names | The count from the install, the names by the tool's rule |
| U2 | `setup_data.dart:27` | `episodeCountOf` from `GameProfile` | A | The menu's files record the count |
| U3 | `setup_estimate.dart:16-70` | `overlayBytes`, `balancedBytes`, `balanceBytes`, `stagingBytes`, `buildBytes`, `spareBytes` per season and per Jesse | B | `estimates.yml`; a mod's slice gives its own |
| U4 | `setup_data.dart:29-70` | `overlayMinutes`, `firstMinutes`, `balanceMinutes` | B | `estimates.yml` |
| U5 | `setup_estimate.dart:115-123` | `episodesOf`: the names and a female part per episode | B | The variants and the seasons' episodes |
| U6 | `setup_texts.dart:13` | `seasonExe`: `GameApp.exe` and `Minecraft2.exe` | B | The season's `exe:` |
| U7 | `setup_texts.dart:335-340` | `_numberWords = {5: 'five', 8: 'eight'}` | A | The count from the install; number words for any count |
| U8 | `setup_texts.dart:110-200,313,340` | The texts of the female Jesse and "for both Jesses" | B | The variant's labels |
| U9 | `setup_pages.dart:306,643-671` | The rows "Male Jesse" and "Female Jesse" | B | One row per variant value |
| U10 | `setup_conversion.dart:18-34` | `--s<n>`, `--season=s<n>`, `--no-female` | B | Options from the declared seasons and variants |
| U11 | `setup_data.dart:71-81` | `SetupSeasons`: Both, One, Two | B | The declared seasons |
| U12 | `setup_data.dart:323-326` | The Ready checks "Season One opens" and "Season Two opens" | B | One check per declared season |
| U13 | `setup_look.dart:22-30` | `setupTextures` and the backdrop `ui_carouselDisplay_imageEpisode1` | B | The UI mod's `menu.yml` |
| U14 | `setup_look.dart:32-36` | `seasonOneFonts` | B | The UI mod's `menu.yml` of S1 |
| U15 | `setup_look.dart:54-75,88-94` | S2's menu files before S1's | B | The order of the declared seasons' kit |
| U16 | `setup_look.dart:236` | `ownBackdrop = 'episode_art_ep101'` | B | The UI mod's `menu.yml` |
| U17 | `setup_controller.dart:123,139-140,235-241` | `s1` as 1, `s2` as 2; `MCSM_SETUP_ONLY` takes `^ep[12]\d\d$` | B | The declared seasons |
| U18 | `setup_update.dart:59-90`, `setup_import.dart:107,155` | An overlay's episode by dropping `_female`; `ep101` as the first | B | The variant's suffix; the first play slice |
| U19 | `setup_checks.dart:65`, `setup_controller.dart:35,539,699`, `setup_update.dart:321`, `setup_data.dart:304,385`, `setup_pages.dart:153,256,407`, `setup_estimate.dart:204,344`, `setup_look.dart:65,248`, `jesse_choice.dart:50`, `menu_kit.dart:147` | Loops over `const [1, 2]` and `[2, 1]` | B | The declared seasons in their order |
| U20 | `setup_look.dart:107-116` | The list `--textures=…` for `mcsm setup ui` | B | The list's content from data; the call between our two programs stays |

## The UI kit

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| P1 | `packages/mcsm_ui/lib/src/theme/ui_skin.dart:44-150` | The kit's slices of S2's textures with their measures [ORACLE] and `UiSkin.textures` | C | A mod changes a texture's file in its overlay. The list `textures` repeats the slices' names and can be made from them |
| P2 | `packages/mcsm_ui/lib/src/menu/carousel.dart:148-161` | The carousel's textures | C | Shipped screen |
| P3 | `packages/mcsm_ui/lib/src/settings/settings_binding.dart:125-173` | The legend glyphs by button | C | Shipped glyphs |
| P4 | `packages/mcsm_ui/lib/src/theme/ui_sounds.dart:6-32` | S2's UI sound events | C | [SRC S2's banks] |
| P5 | `packages/mcsm_ui/lib/src/menu/list_menu.dart`, `widgets/list_items.dart` | The menus' measures and colours [ORACLE] | C | Shipped look |

## The mods and the game package

| ID | Place | Holds | Kind | Fix and mod use |
| --- | --- | --- | --- | --- |
| M1 | `mods/ui/packages/mcsm_ui_mod_screens/lib/src/play/` (`play_screens.dart`, `menu_screen.dart`, `menu_layout.dart`, `prompt_art.dart`, `reticle_verbs.dart`, `dialog_screen.dart`) | The shipped UI scenes' agents that the screens draw | C | The UI mod reproduces shipped screens; `rfw` screens may replace them later |
| G1 | `packages/mcsm_game/lib/src/input/autopilot.dart:149-150,292-296,390-394,518-533` | The UI agents that the autopilot presses | C | A development tool over shipped screens |
| G2 | `packages/mcsm_game/lib/src/ui/overlay.dart:164,231-276` | `ui_struggle`, `ui_action`, `ui_dialog_timer`, `ui_overlay` | C | Shipped screens |
| G3 | `packages/mcsm_game/lib/src/api/verb_gaps.dart:30-33` | `ui_reticle_icon1` to `4` | C | Shipped reticle |
| G4 | `module_*.prop` across `packages/mcsm_game/lib/src/session/` and `api/` | The engine's module props | C | The engine's components |

The converters in `mcsm_convert` hold format rules alone: mesh slots, texture layouts, Enlighten blocks and the shader
translator's tables, all kind C. The style guides' keys are L10.

## Already read from data

These parts follow the game's data or our data files and need no change: the Debug tab's scenes
(`debug_scenes.dart`, the episode's own `DebugMenu_AddButton` calls), the main menu's backdrop (a session that runs the
season's own menu), the episode's scenes (`logic_game_locations.prop`), the menus' texts (`ui_menu.dlog`), the UI mod's
`mods/ui/s1/ui_sounds.yml` and `menu_texts.yml` and the game folder's mod pointers (`ui.yml`, `hdr.yml`). The two UI
mod files are the model for the new declarations: flat YAML in a mod's folder, one per subject.

# One engine for both seasons

## Goal

The goal "One engine for both seasons" in [goals](../../memory/goals.md) asks for one runtime and one handling path
for both seasons, with S1's data, its UI included, converted to S2's formats where the two differ. The renderer is
shared since 2026-11-29: one builder over each exe's pass set. The runtime and the data are not.

This design lists every place where the two seasons take different paths in the code of 2026-12-04 (`main` at
8352dcaed) and classes each difference as a format, a behaviour of the shipped exes or a leftover of ours. Each
difference gets one target: one converted format, one code path and, where the exes really behave differently, one
named rule with its proof. It then sets the migrations of existing game folders, the checks and the order of work. The
steps are in [the plan](2026-12-04-one-engine-plan.md).

The [one shader set](2026-12-03-one-shader-set-design.md) runs beside this work and owns the shaders, the programs,
the materials and their migrations. The look owns the two pass sets. This design lists their differences for the
count and leaves them to those owners ("The renderer and the shaders", below).

It continues the [season-neutral code design](2026-11-13-season-neutral-code-design.md) of 2026-11-13, which
renamed the code by function, moved every exe difference of the chore engine, the audio bridge and the game into
`EngineRules` and bound S2's engine functions by the exe's list. That design made the differences visible. This one
removes the ones that are ours, converts the data and proves or removes each rule.

## The seasons in the code today

Three tables hold what each season takes from its own exe and scripts and the slice manifest's `season` picks
them:

- `GameProfile` (`packages/telltale/lib/src/game/profile.dart`): the install's facts, its Blowfish key, archive
  prefix, exe name, traced builds and whether the exe holds Enlighten's direction bases.
- `SliceSeason` (`tools/mcsm/lib/src/slice/slice_season.dart`): the slicer's tables from each game's Lua and five
  switches of what a slice carries.
- `GameSeason` (`packages/mcsm_game/lib/src/scenes/season.dart`): the runtime's facts, its exe (`GameExe`), Lua build
  (`LuaProfile`), engine rules (`EngineRules`, `packages/mcsm_chore/lib/src/engine/engine_rules.dart`) and the
  menus' facts.

A session reads `GameSeason.byName(slice.season)` once (`session.dart:155`) and sets `ChoreEngine.rules` from it
(`session_wiring.dart:14`). The Lua bindings follow the exe's own list of engine names in the manifest
(`engineApi`) and a binding traced only in Minecraft2.exe carries `tracedIn: GameExe.minecraft2`
(`api/registry.dart:89`). That much is the target form already: one code path reads a named rule and the season
chooses the rule set once.

## The inventory

Each row is one difference. Kinds:

- **F**, format: the two installs hold a different file format or the converted files of the two seasons differ.
- **E**, exe behaviour: GameApp.exe and Minecraft2.exe (or the games' own scripts) behave differently, with the proof
  given; "not traced" marks a side that no trace or oracle run has settled.
- **L**, leftover: our own difference, with no format or exe reason.
- **D**, ours by a decision in force.

Line numbers are of `main` at 8352dcaed. Paths are shortened: `game/` is `packages/mcsm_game/lib/src/`, `slice/`
is `tools/mcsm/lib/src/slice/`, `chore/` is `packages/mcsm_chore/lib/src/`.

### Reading, converting and slicing

| # | Difference | Code | Kind | Target |
|---|---|---|---|---|
| P1 | Install key, archive prefix, exe name and traced builds per season | `telltale/lib/src/game/profile.dart:33`, `:51` | F | Stays: facts of the input, read by the reader alone |
| P2 | Meta type registries of the two exes (MSV5, MSV6) | `telltale/lib/src/meta/registry.dart:95` | F | Stays |
| P3 | Meshes: D3DMesh v18 and T3MeshData have two converters; their glTF carries extra streams as `_SLOT<n>` (S1) and `_S2_<SEMANTIC>_<set>` (S2) | `slice/slice_rigs.dart:4`, `:83`, `:132`; `mcsm_convert/lib/src/mesh/t3_mesh_streams.dart:28`; `mesh_convert.dart:413` | F | Converters stay; the S2 prefix becomes a name by function in the shader set's material rewrite of each `.glb` (its B2 and B4) |
| P4 | Clips: CSPK and CSPK2 | `telltale/lib/src/assets/animation_data.dart:104` | F | None: both convert to one clip kind already |
| P5 | Textures: S1 writes `textures/<stem>.json` beside its KTX2, which holds the same values in its `telltale.` key-value data; S2 writes the KTX2 alone | `slice/slice_textures.dart:40`–`50`; `mcsm_convert/lib/src/image/texture_convert.dart:63`, `:71` | F | One form: the KTX2 with its values, the PNG and its mips beside it for editing; S1's `.json` goes |
| P6 | The texture description is read from the `.json` first and from the KTX2 head after; S1's PNG path needs the `.json` | `mcsm_look/lib/src/render/texture_file.dart:10`; `mcsm_look_scene/lib/src/render/assets.dart:189` | L | The KTX2 alone for both |
| P7 | Voice: mp3 (S1) and Ogg (S2), each the shipped codec remuxed losslessly | `slice/slice_audio.dart:45`, `:48` | F | Stays: a transcode to one codec loses quality. The two lookups that try both names become one |
| P8 | The voice lookups | `chore/slice/slice_index.dart:729`–`741`; `game/session/session_flow_host.dart:117` | L | One function |
| P9 | FMOD 1.06 and 1.09 rules, keyed on the bank's format version | `mcsm_audio/lib/src/fmod/fmod_model.dart:84`, `:195`, `:354`; `bank.dart:87` | E: the FMOD each exe links [ORACLE fmod] [ORACLE fmod109] | Stays: one path keyed on the data |
| P10 | Font pages written as slice textures for S2 only (S1's text draws read the PNG pages) | `slice/slice_textures.dart:69` | L | Both seasons; the sprite program reads the page texture in both |
| P11 | Particle records list their maps' texel formats for S2 only | `slice/slice_records.dart:123` | L | Both |
| P12 | The walk follows the preload packages for S2 only; an S1 slice records them unwalked | `slice/slice_job.dart:254`; `slice/slice_records.dart:45`; `slice_season.dart` `preloadPackages`, `preloadPackageRecords` | L: S1 ships the packages too; the switch kept the live S1 slices unchanged | Both walk them |
| P13 | Overlays the Lua refers to by name are carried for S2 only; S1 carries those of its prefs | `slice/slice_job.dart:495` | L: kept for the same reason | Both |
| P14 | S2's `.probe` files (TetrahedralMeshData) are not read; S1's LightEnv probes are | the slicer's failed assets (`probe: not MSV5`) | F | A reader when S2's renderer needs the probes (pipeline.md open items); not in this design |
| P15 | Each game's Lua tables: male Jesse's sets, the choice logs' prefix, the files loaded by built names, the previous season's saves | `slice_season.dart:58`–`131`; `slice/episode_profile.dart:150`; `slice/slice_records.dart:67`; `slice/slice_job.dart:529` | E: each game's scripts [LOCAL PlayerChoice.lua, ChoiceStats.lua, SaveLoad.lua, Menu_SaveFileCreator.lua] | Stays in `SliceSeason` |
| P16 | The cook reads the season from the manifest with a regex of its own | `tools/mcsm/lib/src/commands/cook_command.dart:352` | L | One reader |

### The runtime

| # | Difference | Code | Kind | Target |
|---|---|---|---|---|
| R1 | Lua builds: `LuaProfile.gameApp` (float32, the old MSVC CRT) and `minecraft2` (float32Single, x64, the UCRT) | `game/scenes/season.dart:84`, `:95`; `game/session/session_lua.dart:19` | E [the S2 profile's 95,000-case probe, formats/s2/lua.md; formats/telltale/lua-runtime.md] | Stays |
| R2 | Bindings: each exe's list of engine names; at least 56 names are bound with `tracedIn: GameExe.minecraft2` at 29 call sites in `game/api/`, of which 19 are also in GameApp.exe's list (S1 runs stubs for them) | `game/api/registry.dart:89`–`119` | E; GameApp.exe's side of the 19 not traced | The 37 names GameApp.exe lacks stay; the 19 by the census and the oracle (below) |
| R3 | LuaToVector3 turns a number into a vector in Minecraft2.exe, keyed on the Lua profile | `game/api/math.dart:22`, `:78` | E [formats/s2/bindings.md "Numbers as vectors"], keyed on the wrong table | A named rule |
| R4 | A Lua number written into an int or enum key converts with GameApp.exe's profile named in both seasons | `game/lua/objects.dart:801`, `:811` | L: `numberToInt` is `lua_number2int` for every profile (`mcsm_lua/lib/src/profile_numbers.dart:86`), truncation with 0x80000000 outside int32, which x64's conversion gives too [INF] | The session's own profile named; no value changes |
| R5 | `EngineRules`: 37 rules, one table below | `chore/engine/engine_rules.dart` | E: 36; L: 1 | Per rule, below |
| R6 | The joint mixers' slerp form is a global, false by default, which the rule `exactJointSlerp` sets around the chore engine's evaluation (true in both presets) | `chore/mix/joint_ops.dart:81`; `chore/engine/engine_evaluate.dart:11` | L | One form: every mix runs inside the engine's evaluation (`evaluateValues`, `evaluatePoses`, `mixHeld`), which sets the exact slerp; the rule goes and the default holds only for the tests that compare both forms |
| R7 | A new game: S1's through Menu_StartEpisode, S2's through the save file creator | `game/session/session_boot.dart:308`, `:354`, `:402`, `:644`; `session_save_creator.dart:25`, `:177` | E: each game's menus [LOCAL Menu_Main.lua, Menu_SaveFileCreator.lua] | Stays in `GameSeason` |
| R8 | Jesse's looks per gender and the new game's default Player Choice | `game/scenes/season.dart:47`–`59`; `apps/mcsm_player/lib/src/app/menu/jesse_choice.dart:10`, `:21` | E [LOCAL PlayerChoice.lua of both] | Stays |
| R9 | The seed script that a one-scene slice of S1 boots into | `game/scenes/season.dart:69`, `:90`; `apps/.../menu/episode_pages.dart:302` | L: our debug start of S1's scene slices | Stays a `GameSeason` field: S2's scene slices start as the shipped debug menu's buttons, S1's from the prologue's state, which the D1 reference records |
| R10 | Text layouts take `^font:^` markup's fonts | `game/api/misc.dart:178`, `:229` | E [formats/telltale/visual/text.md] | Stays in `GameSeason` |
| R11 | Snapshot sections exist only when a rule or a binding is on | `game/session/session_state.dart:126`–`142`, `:260`–`280`; `game/session/session.dart:417` | L: the state is empty in S1, the layout differs | One layout, at the next snapshot version that another change needs |
| R12 | A manifest without `season` reads as S1's | `chore/slice/slice_index.dart:77`; `game/scenes/season.dart:108`; `apps/.../launch/season_store.dart:39`; `telltale/.../profile.dart:74`; `mcsm_paths/lib/mcsm_paths.dart:43` | L | Refused with its fix; every live manifest holds its season |
| R13 | Particles: one host per exe model | `game/look/runtime_particles.dart:15`; `mcsm_look/lib/src/render/builder/particle_state.dart:110` | E: traced per exe, two hosts decided 2026-11-13 | Stays |
| R14 | The UI scenes blend in linear light in S2 | `apps/mcsm_player/lib/src/app/session/session.dart:185` | E [formats/s2/frame.md] | Stays in `GameSeason` |
| R15 | Text layout arithmetic by exe: `layoutText(minecraft2:)` changes line heights, rounding and glyph texel offsets; S2's UI text draw passes it, Lua's `TextGetExtents` and S1's draws do not | `mcsm_look/lib/src/text/text_layout.dart:244`, `:407`, `:415`, `:425`, `:501`; `render/builder/ui_text.dart:835`; `game/api/misc.dart:173` | E [formats/telltale/visual/text.md]; the extents query of S2 not traced | A `GameSeason` field read by every caller; an oracle check of `TextGetExtents` in Minecraft2.exe |

### The engine rules

Status of GameApp.exe's side: **both** means both exes are traced or the S1 side is a fact of S1's data; **ported**
means Minecraft2.exe was traced against the S1 port, whose behaviour came from GameApp.exe's general traces, not a
trace of this case; **not traced** means a rule's doc says that GameApp.exe is not traced. The census question is
the data feature or call that decides whether S1's data reaches the rule at all.

| Rule | Read at | GameApp.exe | Census question |
|---|---|---|---|
| floatControllerClock | `chore/engine/engine.dart:263`; `game/session/session_frame.dart:115` | ported | every chore: reached |
| controllerPassVisitsAdded | `chore/engine/engine.dart:283` | ported | chores played from end callbacks |
| linesEndWithChore | `chore/engine/engine_roots.dart:10` | ported | reached |
| mirroredAbsoluteMovers | `chore/engine/engine_gather.dart:562` | ported | mirrored resources (mFlags 0x10000) with absolute movers |
| exactJointSlerp | `chore/engine/engine_evaluate.dart:11` | both: true in both presets | none: L, removed in A2 with R6 |
| soundFrame | `mcsm_audio/lib/src/bridge/bridge.dart:296` and nine more | both [formats/telltale/sound-runtime.md] | reached |
| exactParameterSkip | `bridge/bridge_sources.dart:176` | ported | sound parameters with a reserved name as a suffix |
| lineSoundsFollowBlock | `bridge/bridge_chores.dart:90` | ported | reached |
| musicPausesOffBottomScene | `bridge/bridge.dart:165` | both | reached |
| listedPathMovers | `game/session/session_frame.dart:167`; `game/walk/path_mover.dart:125` | ported | reached by every PathTo |
| pathWalkRadius | `game/walk/path_mover.dart:115` | ported | agents with a "Walk Radius" |
| walkBoxesSingle | `game/session/session_resources.dart:24` | ported | reached |
| cameraCutKeyFlush | `game/session/session_frame.dart:189` | both [formats/telltale/engine-api/walking.md] | reached |
| cameraLayerAtNextFlush | `game/session/session_chores.dart:178` | both [formats/telltale/engine-api/scenes.md] | reached |
| blendGraphWalkers | `game/walk/walk_animator.dart:62`; `session_frame.dart:198` | ported | agents with a "Locomotion Blend Graph Manager" |
| hiddenAgentsGetNoForward | `game/walk/walk_animator.dart:139` | ported | hidden walking agents |
| walkSpeedWithoutSource | `game/walk/walk_animator.dart:218` | ported | `AgentGetForwardAnimVelocity` without a source |
| skeletonsMixWhenDrawn | `game/session/session.dart:417`; `game/walk/footsteps.dart:63` | ported | reached |
| disabledTriggersExit | `game/walk/triggers.dart:45` | both [walking.md "Triggers"] | disabled triggers with agents inside |
| mapperNotesPressed | `game/input/input_dispatch.dart:69` | ported | reached |
| styleIdleGuides | `game/ui/style.dart:65` and six more | both: S1's guides are `.style` files | `-IDLES.prop` guides |
| idlesMoveNothing | `game/session/session_chores.dart:43`; `game/ui/style.dart:49` | both [formats/telltale/chore.md] | reached |
| preloadEndCallbacks | `game/api/scenes.dart:54` | ported | none: no S1 script passes the callback; removed in B2 |
| sceneAgentPriorities | `game/session/session_state.dart:127`; `session_wiring.dart:293` | ported | none: every setter binds for Minecraft2.exe only; removed in B2, its snapshot section kept by the binding |
| aspectSetForces | `game/api/boot.dart:258` | ported | `RenderSetAspectRatio` calls |
| textShrinksToFit | `game/api/misc.dart:179` | not traced [formats/telltale/visual/text.md] | texts whose box is smaller than their layout |
| dialogNodeItems | `game/session/session_wiring.dart:62` | both: GameApp.exe has neither string [formats/telltale/dialog-runtime.md] | rule items named by a braced GUID |
| immediateStops | `bridge/bridge.dart:619` | ported | reached |
| attachesInOwnScene | `game/session/session_wiring.dart:296` | not traced | two open scenes with agents of one name |
| keyCallbacksDieWithAgent | `game/session/session_agents.dart:518` | both: drops them too [ORACLE ep101 adv_forestTreehouse] | reached: one path, the callbacks go (B3) |
| voicelessLinesSilent | `bridge/bridge_chores.dart:160` | not traced | dialog lines without a recording |
| nestedPlaysMasterCut | `chore/engine/engine.dart:197` | both [formats/telltale/chore.md "Master cuts"] | reached |
| moverAdditiveMasks | `chore/engine/engine_gather.dart:576` | not traced | additive clips with absolute movers under higher priorities |
| transientUnderPersistent | `chore/engine/engine_evaluate.dart:29` | both [formats/telltale/chore-values.md] | reached |
| cutsTakeOwnerRules | `chore/engine/engine.dart:199` | not traced | master cut agents with an empty enabled rule |
| skeletonsKeepMeshJoints | `chore/engine/engine_finish.dart:297` | ported | reached |
| camelAudioInterfaces | `chore/engine/engine.dart:198` | both: S1's data has only the snake-case prefixes | camel-case audio interface agents |

Counts at the inventory: both 12 (with `exactJointSlerp`), ported 19, not traced 6. Since then `keyCallbacksDieWithAgent` is traced in both.

### The UI mod

| # | Difference | Code | Kind | Target |
|---|---|---|---|---|
| U1 | Module files per season, each over its game's shipped modules | `mods/ui/s1/scripts/`, `mods/ui/s2/scripts/` | E: each game's Lua | Stays |
| U2 | S1's screens drawn at S2's places and sizes from S1's scenes | `mcsm_ui_mod_screens/lib/src/play/look_places.dart:70`, `menu_screen.dart:92`, `reticle_screen.dart:17`, `reticle_verbs.dart:90`; `present/mirror_screen.dart:54`; `play/prompt_art.dart:123` | D: the Flutter UI design's decision 2a | Stays (owner decision 1) |
| U3 | S1's notifications play S2's sounds | `mods/ui/s1/ui_sounds.yml`; `mcsm_ui_mod/lib/src/ui_chore_sounds.dart:57` | D: decision 2a2 | Stays |

### The player

| # | Difference | Code | Kind | Target |
|---|---|---|---|---|
| PL1 | The player reads the season from the manifest head with its own regex | `apps/mcsm_player/lib/src/app/launch/season_store.dart:37` | L | One reader, in `mcsm_paths` |
| PL2 | The menu texts load `Menu.lua` or `MenuUtils.lua` by a bare season test | `apps/.../menu/menu_service.dart:296` | E: each game's menu scripts, in a bare test | A `GameSeason` field |
| PL3 | S1's game keeps the shared store `saves/default`; another season its own folder, by a bare season test | `apps/.../launch/season_store.dart:24` | E: each exe has its own user folder; the bare test is ours | A `GameSeason` field |
| PL4 | The setup's episode counts by bare season tests | `apps/.../setup/setup_pages.dart:370`; `setup_conversion.dart:43`; `setup_texts.dart:215` | L | A `GameProfile` field |
| PL5 | S2's first episode imports S1's save slots | `apps/.../menu/episode_pages.dart:399` | E [LOCAL Menu_SaveFileCreator.lua] | Stays |

### The renderer and the shaders

These differences are counted here and owned elsewhere:

| # | Difference | Code | Kind | Owner |
|---|---|---|---|---|
| X1 | Two pass sets and plan makers chosen by the season | `apps/.../session/plan_maker.dart:83`; `apps/.../debug/slice_replay.dart:36`; `mcsm_look/lib/src/render/builder/` (`EffectPasses`, `LookPasses`) | E: two exe renderers, drawn our own way | The look; no plan yet |
| X2 | Materials: S1's classification in `extras.textures` and S2's `MCSM_telltale_material` records | `mcsm_look/lib/src/materials/`; `slice/slice_materials.dart:140` | F | The one shader set, B |
| X3 | Programs: S2's translated into the slice, S1's cooked from the repository | `slice_season.dart` `shaders`; `commands/cook_command.dart:125`, `:187` | F | The one shader set, C to E |
| X4 | S1's cook packs its geometry and texels as S1's look reads them | `tools/mcsm/lib/src/cook/cook_geometry.dart:71`; `cook_scene.dart:226` | F | The look, with X1 |

### Already one path

Not counted: the dialog executor (S2's two node kinds are a superset of S1's), clips, Enlighten (data that only S2
has; the path is one), god mode and the autopilot (keyed on the game's own property keys and scripts), the overlay
bindings (`OverlayShow` and `OverlayIsShowing` bind for both exes, `game/api/overlays.dart`), Walk Animator priorities
(`WalkAnimatorUsePrioritiesVer2`, set by the game's Lua) and the menus' looks of each season, which are the product's
choice of each season's own art.

### Counts

| | F | E | L | D | All |
|---|---|---|---|---|---|
| Reading, converting, slicing | 7 | 2 | 7 | 0 | 16 |
| Runtime, without the rules | 0 | 9 | 5 | 0 | 14 |
| Engine rules | 0 | 36 | 1 | 0 | 37 |
| UI mod | 0 | 1 | 0 | 2 | 3 |
| Player | 0 | 3 | 2 | 0 | 5 |
| In this design | 7 | 51 | 15 | 2 | 75 |
| Renderer and shaders (elsewhere) | 3 | 1 | 0 | 0 | 4 |

Of the 51 exe differences, eight have a side that is not traced: six rules, R15's extents query and the 19 names of R2 as one row. R15 was found after the first count, while the census looked at `textShrinksToFit`.
Nineteen more rules carry GameApp.exe's side only as the S1 port behaved.

## The target

### Principles

1. **One converted format per kind of file.** A reader keeps one path per input format: the input is the game's and
   the conversion is the place where formats meet. Its output is one form for both seasons, S2's where the two
   differ. A difference that stays (the voice codec) is a property of the file, read the same way in both.
2. **The season is read once.** One function reads the manifest's `season`; nothing else asks for the season. A
   season fact is a field of `GameProfile`, `SliceSeason` or `GameSeason` with its source tag and code reads the
   field.
3. **An exe difference is a named rule with its proof.** Each rule cites the trace or the oracle run on both sides. A
   side without one is an open check.
4. **A rule that no S1 data reaches is not a rule.** Its S2 behaviour is the one path when the census shows that no
   file or script of S1 reaches the case (owner decision 2). It changes nothing that S1 plays by construction.
5. **A rule that S1 reaches and GameApp.exe does the same way goes.** The oracle settles it; the rule then becomes one
   path.

### The census

A tool (`packages/mcsm_game/tool/rule_census.dart`) answers each census question of the rules table and each of R2's
19 names from the converted game folder of both seasons, without a session:

- data features, from the typed JSON records: mirrored resources with absolute movers, "Walk Radius", blend graph
  managers, `-IDLES.prop` guides, braced-GUID rule items, master cut agents with empty rules, dialog lines without a
  recording, camel-case audio interface agents, disabled triggers;
- Lua calls, from each script's constants (the cook's `symbols.json` and the bytecode's call sites):
  `SceneSetAgentPriorities`, `RenderSetAspectRatio`, `ScenePreload` with a callback, `PropertyAddKeyCallback` on an
  agent's props and the 19 names of R2;
- dynamic questions (two open scenes with one agent name, texts that shrink, additive movers under higher priorities)
  from a counter at the rule's read site, behind a flag of the session, over the S1 dump routes of every episode
  headless.

A rule whose answer for S1 is none collapses: its S2 value becomes the only path and the S1 dump routes' fingerprints
stay the same. A rule that S1 reaches goes to the oracle list with the first route moment that reaches it.

### The census's results

`rule_census.dart` over the live game folder of 2026-12-04 (S1: the treehouse and Ep101 to Ep108; S2: the treasure
room and Ep201 to Ep205; `$MCSM_DATA/evidence/oneengine/census.json`), with the read sites of each rule looked at:

| Rule or name | S1 | S2 | Result |
|---|---|---|---|
| preloadEndCallbacks | `ScenePreload` in 3 scripts, none with a callback | 3 scripts | Not reached by S1: one path |
| sceneAgentPriorities | no `SceneSetAgentPriorities`; every setter binds for Minecraft2.exe only | 1 | Not reached by S1: one path, the snapshot section kept by the binding |
| blendGraphWalkers | no "Locomotion Blend Graph Manager" | 2 props | The walkers are not reached, but the rule also places the listed path movers after the Movers and gates two snapshot fields: stays until R11's bump and a split from `listedPathMovers` |
| styleIdleGuides | no `-IDLES.prop` guide | 68 | Reached: the rule also sets the style slots' priorities and the persistent slots' restarts for S1's `.style` guides |
| pathWalkRadius | 34 props with "Walk Radius" | 6 | Reached: oracle list |
| mirroredAbsoluteMovers | 1,750 mirrored resources | 2,867 | Reached: oracle list |
| dialogNodeItems | 7 flows with braced GUIDs | 23 | Reached or not by what the GUIDs are: oracle list |
| camelAudioInterfaces | 26 camel-case interface agents (`audio_listenerInterface_creepyMansionBasement`) | 98 | Reached; GameApp.exe's prefixes are traced: stays |
| aspectSetForces | `RenderSetAspectRatio` in 4 scripts (S1's AspectRatio.lua wraps it) | 4 | Reached: oracle list |
| keyCallbacksDieWithAgent | `PropertyAddKeyCallback` in 46 scripts | 71 | Reached; the oracle settles it: one path (B3) |
| walkSpeedWithoutSource | `AgentGetForwardAnimVelocity` in DirectControl.lua, Game.lua and Trigger.lua, on walking agents | 5 | GameApp.exe's values for the treehouse's agents equal the port's (Jesse 2.7167282, Axel and Olivia 1.6346413, Reuben 0.83541006) [ORACLE ep101 adv_forestTreehouse]; no S1 call site found an agent without a source: stays, ported |
| R2's 19 names | 9 called | 18 called | 8 bind for both exes by the oracle (B5); `DlgNodeGetNextNode` only from ToolDialog.lua and Tools.lua and the 10 names S1 never calls keep `tracedIn` |

`cutsTakeOwnerRules` over S1's 421 master cuts finds one cut agent with an empty enabled rule whose owner's agent has
one: Ep104's `bg_forestChasm_freerunStage2.chore` (its `(speedup)` cut), `obj_tempSquareForestChasm`, enabled in the
owner while a `logic_game` key is true. It stays on the oracle list with that chore as its moment. `textShrinksToFit`
is not reached by S1: no S1 prop or script sets Text Shrink To Fit, while 15 of S2's props set it true.

The rules that the dynamic questions decide (`attachesInOwnScene`, `moverAdditiveMasks`, `voicelessLinesSilent`,
`disabledTriggersExit`, `hiddenAgentsGetNoForward`) and the rules every S1 frame reaches go to the oracle list
unchanged.

### The oracle list

GameApp.exe runs under Wine with the S1 harness ([oracle](../../areas/oracle.md)). Each item on the list gets one
question at the first moment the census found: the six rules not traced, the reached rules of the 19 ported ones and
the reached names of R2. Each answer is a `[ORACLE …]` or `[EXE …]` fact in
`docs/formats/` and one of two changes: the exes agree, the rule goes and the one path is S2's, or they differ, the
rule stays with both sides tagged. A name of R2 that GameApp.exe implements as Minecraft2.exe does binds for both and
loses its `tracedIn`.

Settled so far, at the treehouse's debug start (`$MCSM_DATA/evidence/oneengine/oracle/`):

- R2: GameApp.exe answers `FileExists`, `FileGetExtension`, `GameMode`, `IsUserSignedIn`,
  `NetworkAPICloudCheckLocalSize`, `ResourceSetGetAll`, `SceneGetAgentSceneProps` and `AgentIsAncestor` as the
  port's Minecraft2.exe bindings do ([frame](../../formats/telltale/engine-api/frame.md) "PC retail answers"). S1's
  sessions answered `FileExists` with a constant false. They bind for both exes now. S1's calls in play are
  Combat.lua's `health.prop` check, whose `PropertyAddGlobal` adds a parent that `combatEnemy.prop` already has in every
  S1 overlay and EpisodeBoot.lua's `GameMode()`, whose result is not used; the light composer's calls are in its
  editor commands (`CharLightComposer_AddLightingRig`, `CharLightComposer_GenerateBlockingChore`) and the rest take
  home-directory paths, which both exes answer false.
- `keyCallbacksDieWithAgent`: GameApp.exe drops the callbacks Lua put on an agent's props when the agent goes, as
  Minecraft2.exe does ([s2/bindings](../../formats/s2/bindings.md) "Scene swaps"); the port kept them for S1. The rule
  goes and both seasons drop them.
- `walkSpeedWithoutSource`: the treehouse's agents have a source in both exes and equal speeds (the census table).

### Per difference

- **Textures (P5, P6).** S1's KTX2 carries every value of its `.json` through `textureKtx2(info, sidecar)`,
  checked over every S1 texture of the live folder. The `.json` was also the switch of the runner's texture loads: a
  texture of a draw not in pulled form took the PNG path when its `.json` existed, else the KTX2 path. That PNG path
  already uploaded the KTX2's BC1 and BC3 levels as stored, so moving S1's draws not in pulled form (texts, particles,
  overlays) to the KTX2 path leaves D1 identical. `sliceTextureInfo` reads the KTX2 alone, the slicer writes no S1
  `.json` and the season's go by the rewriter `dropTextureSidecars` (plan, C1).
- **S1's slice parity, measured on every S1 overlay.** Each S1 overlay sliced without the switches against the live
  folder's view (`$MCSM_DATA/evidence/oneengine/c2diffs/`, `scripts/diff_table.py`), the materials of format 2, the
  removed texture `.json` files of C1 and the UI mod's files counted apart:

  | Overlay | Clip files | Voices | Chores | Meshes | Probes | Texture files | Font pages | Records changed | Dialog packages out |
  |---|---|---|---|---|---|---|---|---|---|
  | Treehouse | 3 | 0 | 0 | 0 | 0 | 4 | 10 | 6 | 17 |
  | Ep101 (and its female overlay) | 116 | 21 (20) | 5 | 12 | 2 | 4 | 15 | 56 | 0 |
  | Ep102 | 552 | 8 | 19 | 17 | 0 | 20 | 15 | 52 | 0 |
  | Ep103 | 111 | 0 | 2 | 30 | 0 | 36 | 15 | 45 | 0 |
  | Ep104 | 160 | 15 | 4 | 25 | 8 | 55 | 15 | 62 | 0 |
  | Ep105 | 207 | 29 | 15 | 51 | 0 | 89 | 15 | 48 | 0 |
  | Ep106 | 148 | 0 | 5 | 24 | 0 | 36 | 15 | 46 | 0 |
  | Ep107 | 278 | 3 | 5 | 20 | 0 | 23 | 15 | 51 | 0 |
  | Ep108 | 184 | 0 | 6 | 18 | 0 | 25 | 15 | 59 | 0 |

  Clips, voices, chores, meshes, probes and textures are the files that the walked preload packages bring in (Ep103 to
  Ep108 also Gabriel's skeleton); each episode also gets the two cloud-save overlays with their sprites and textures,
  counted in the textures. The records that change are the particle records (their maps' formats), the scene
  documents (their agents' clip lists take the packages' clips) and the manifest. The treehouse leaves out 17 dialog
  packages whose "Dialog to Scene Map" scene it lacks, as S2's walk does. A clip the walk adds is no refresh part's,
  so the migration is one remake of S1's episodes.
- **Voice (P7, P8).** The shipped codec stays. `SliceIndex.voiceFile` and `hasVoice` are the one lookup and the flow
  host calls `hasVoice`.
- **Font pages, particle maps, preload packages, overlays (P10 to P13).** The four `SliceSeason` switches `shaders`
  (for fonts and particle maps), `preloadPackages`, `preloadPackageRecords` and `overlays` go; the slicer does for S1
  what it does for S2. A census of a scratch S1 slice first lists what each change adds, file by file.
- **The season reader (P16, PL1, R12).** `sliceSeasonName(slice)` in `mcsm_paths` reads the manifest's head once;
  the player and the cook call it. Its default of S1 for a manifest without a season becomes a refusal ("<slice> has
  no season in its manifest. Make it again with mcsm game update.") once every tool reads through it.
- **Bare season tests (PL2, PL3, PL4).** `GameSeason.menuTextScript`, `GameSeason.sharedStore` and
  `GameProfile.episodeCount`.
- **Rules in the wrong place (R3, R6).** `EngineRules.numbersAsVectors` replaces the Lua profile test. Every caller
  of the joint mixers is inside the chore engine's evaluation, which sets the exact slerp. `exactJointSlerp` goes
  with no change of behaviour.
- **Snapshots (R11).** Every section is written in both seasons, empty where a season has no such state, at the next
  `gameSnapshotVersion` bump that another change needs. A bump of its own would refuse the owner's older S1
  snapshots for no gain of play.
- **The UI (U1 to U3).** S1's UI scenes stay S1's own data. The game's Lua clones and hit-tests them by S1's agent
  names and a converted scene would break the scripts. The UI mod draws them in S2's look. The goal's "its UI
  included" is met by the Flutter UI (owner decision 1).
- **The season tables stay code (owner decision 3).** `GameProfile`, `SliceSeason`, `GameSeason` and the rule presets
  are traced facts of each exe with their tags, compiled into the player. A third exe would add a preset. Runtime
  mods carry no Dart (decisions.md "Code in mods, two tiers") and a rule is engine code.

### What stays different

After the work: P1, P2 and P3's converters, P4, P7's codec, P9, P14, P15, R1, R2's names that GameApp.exe lacks, R7,
R8, R10, R13, R14, U1 to U3, PL5 and every rule the oracle proves different. Each is a format of the input, a fact of
each game's scripts or an exe difference with both sides tagged.

## Migrations

The game folder's format moves by the registry of `tools/mcsm/lib/src/game/game_migrations.dart` ([production
design](2026-12-03-production-design.md) "Migrations"). Each change below takes the next format number at its
landing; the shader set's steps take theirs in the same chain.

- **A new kind, `rewrite`.** A named rewriter changes an overlay's files in place from the overlay's own files, with no
  install and no slicer run: the cheapest refresh. Each rewriter has a test that its output on a copy of the treehouse
  and of Ep101 equals what the current slicer writes, byte for byte. A packed overlay takes the rewrite through the
  same fold as a recook (loose files, then the archive written again).
- **S1's texture descriptions (P5).** `rewrite` with `dropTextureSidecars`, S1 only, `breaks: true` (a player of the
  format before needs the `.json` for S1's PNG path). It deletes `textures/*.json` of the season, its episodes and
  their female overlays, about 5,800 files in `s1` alone.
- **S1's slice parity (P10 to P13).** The census of a scratch slice decides the kind. Files only added to the
  records (`json/preloadpackagerts`, `json/overlay`, `json/sprite`, the font page textures, the particle records'
  formats) take `refresh` with the parts `preload` and two new parts, `overlays` and `fonts`. A walk that takes in
  files the slice lacked makes it one `remake` of S1's episodes, at once and in bulk: S1 slices in about five minutes
  an episode, 17 overlays with the treehouse and the female ones. `mcsm game remake --accept-changes` takes the
  intended additions and the check of every other file stays.
- **S2.** No step of its own: the `_S2_` prefix (P3) goes with the shader set's material rewrite of each `.glb`.
- **Code-only steps** (the season reader, the fields, the rules) need no migration.
- **Snapshots** are not part of the game folder: R11's bump refuses older snapshots with the existing message and
  routes still replay from their start.

`mcsm game update --check` lists each plan; the player's Update Game Folder runs them. No step needs the female
overlays to be remade on their own: a female overlay takes its episode's plan with `--jesse=female`.

## Checks

| Change | Proof of the same behaviour |
|---|---|
| The season reader, fields and rules in the right table | The analyzer, the unit tests of each package, the D1 reference and the S1 and S2 route fingerprints unchanged |
| A collapsed rule (census none) | The census result in this spec; the S1 dump routes' fingerprints and D1 unchanged with the rule removed |
| A rule or binding settled by the oracle | The oracle fact in `docs/formats/`; where S1 now plays differently, the expected note of the landing lists each moved fingerprint and the episode check of that episode compares it with the exe |
| Texture descriptions in the KTX2 | The test over every live S1 texture; D1 byte-identical; a headless S1 route's time before and after |
| S1's slice parity | The census of what changes; `mcsm game check`; D1; the S1 dump routes; plan replays at the S1 corpus moments; the S1 episode checks |
| Migrations | Each rewriter's equality test; `mcsm game update` on copies of the treehouse, Ep101 and Ep101's female overlay; `game check --files` |
| The whole effort | The episode checks of both seasons ([testing](../../areas/testing.md)); one corpus run at its end, its expected note listing every intended divergence |

The D1 reference and the route fingerprints stay unchanged unless a step means to move them. A step that moves S1's
picture by rounding only takes D1 again by the renderer's rule for invisible differences.

## Order of work

The steps are in [the plan](2026-12-04-one-engine-plan.md):

1. A1, the season read once (P16, PL1 to PL3); A2, the rules in the right table (R3, R6, PL4). Neither changes data
   or behaviour.
2. B1, the census, its results in this spec; B2, the rules it collapses.
3. B3 to B5, the oracle list in batches: chores and walking, then sound, text and dialogs, then the bindings.
4. C1, the texture descriptions and the first `rewrite` migration; C2, S1's slice parity and its migration; C3, the
   voice lookup.
5. E1, the season required, with the snapshot layout at the next bump; E2, the episode checks of both seasons, one
   corpus run and the docs.

A and B1 change no data. C1 and C2 touch S1's data only and run beside the shader set's B and C; C2 follows C1.
B3 to B5 need the Wine oracle on the workstation and run beside C.

## Decisions

Decided here and recorded: the voice codec stays per season (a transcode loses quality); S1's store keeps its
folder `saves/default` (the owner's saves are not moved); the snapshot layout waits for another bump; the census and
the oracle settle the rules one by one with no change of S1's behaviour that lacks a proof; the two pass sets stay
with the look.

## Product decisions

The owner took each as recommended (2026-12-04).

1. **S1's UI is converted by the Flutter UI, not by its files.** S1's UI scenes stay S1's own data, which its Lua
   clones and hit-tests and the UI mod draws them in S2's look. Recommended: yes; the goal's "its UI included" is
   then met.
2. **A rule that no S1 data reaches becomes S2's one path without a GameApp.exe trace.** The census proves the case
   absent from every S1 file and script. Recommended: yes; S1 plays the same by construction.
3. **The season tables stay compiled code.** `GameProfile`, `SliceSeason`, `GameSeason` and the rule presets stay
   Dart with source tags, not data in the game folder. Recommended: yes; rules are engine code and a runtime mod
   carries none.

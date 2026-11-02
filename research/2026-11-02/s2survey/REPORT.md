# S2 survey (2026-11-02)

Research only; no shipped code changed. Install: `s2/` (GOG, Ep201–205). Evidence: `data/evidence/s2survey/` (info-s2.txt, verify-s2.txt, ls-s2.txt, tex_survey.txt, tex_odd.txt, fmod_inventory_s2.txt; `lua/` engine names, class versions, meta checks, flows, closures; `oracle/` screenshots, DXVK logs, s2wine.sh, xin.py, lua_bindings.py, s2_lua_bindings.tsv). Probe scripts are next to this file.

## Headline

1. **Containers, crypto, Lua and every narrative class already work.** `mcsm verify s2`: 221 archives, 112,350 entries, 0 failures; loose Lua 196 pass. No Oodle data, no new TTARCH version (the exe imports oo2core_5 anyway). All 322 scripts have S1's Lua 5.2 float32 header; mcsm_lua undumps/redumps 322/322 byte-exact. With a generated S2 type registry, chore/dlog/landb/scene/wbox/imap/skl/estore/epage round-trip byte-exact. Today's CLI fails on S2 only because `MetaTypeRegistry.s1` is hard-coded.
2. **The visual side is mostly new.** New readers: T3Texture v9, D3DMesh v45/T3MeshData, CompressedSkeletonPoseKeys2 (Python reference readers exist in research/2026-10-10/visual; the Dart readers are S1-only). New renderer: D3D11 / SM 5.0 DXBC shader packs (~35k shaders each), a node-compiled material system (T3MaterialData in every mesh and 290 props), per-scene lightmap atlases (2D arrays; 13.7 of 14.3 GB of uncompressed texture data), SH volumes and cube probes, Enlighten real-time GI in 30 of 154 scenes, HBAO and Bokeh DOF. Re-tracing the look is the biggest single item.
3. **Oracle works.** Minecraft2.exe under Wine 11 + DXVK 3.1.1 on the workstation (own prefix) played from the title into Ep201 up to its first timed choice. It draws through D3D11, not d3d9, so it needs a new 64-bit harness.
4. **First slice:** `adv_orderHallTreasureRoom201`, intro to the first timed choice: one cutscene then a choice, 1,135 files / 83 MB, lightmapped, no Enlighten. With the new-game recap `adv_previouslyOnMC201` first: 2,092 files / 388 MB.

## 1. Install and exe

| Item | Finding |
|---|---|
| Archives | 221 .ttarch2 (ECTT 183, ZCTT 5, NCTT 33) + 196 .lua, 6.7 GB; 191 resource sets; 73,171 unique files, 112,350 copies; 20 localisation archives unregistered (as in S1) |
| Per episode | 201: 16 archives, 1,337 MB · 202: 23, 1,133 MB · 203: 25, 885 MB · 204: 15, 1,167 MB · 205: 14, 1,178 MB · Project: 34, 365 MB · Menu: 55, 227 MB · Boot: 19, 1 MB |
| Files by type | anm 20,751 · d3dmesh 17,224 · wav 11,499 · chore 9,889 · d3dtx 6,284 · prop 4,734 · landb 770 · preloadpackage rts/rtd 331/165 · lua 322 · skl 268 · sprite/particle 161 each · scene 154 · epage 102 · dlog 77 · estore 56 · wbox 49 · imap 33 · enl 30 · font 20 · probe 18 · bank 14 · t3fxpack 5 · tmap 4 · bgh 3 · bgm 1; no .style or .ambience |
| Minecraft2.exe | PE32+ x64, linked 2017-06-29, FileVersion 2017.6.29.321, branch `2017_03_Minecraft2`, DllCharacteristics 0x8160. Static imports: d3d11 (no d3d9/d3dx/d3dcompiler), DINPUT8, WININET, MFPlat, oo2core_5_win64, fmod64, fmodstudio64. Delay-loaded: TTMediaEngine64, steam_api64, Galaxy64. Lua 5.2.3 static. Enlighten SDK compiled in |
| Libraries | FMOD 1.9.4 build 86084 (Studio 1.09.04); Galaxy 1.100.2.0; TTMediaEngine64 = 17 KB IMFMediaEngine wrapper used only by Menu_VideoPlayer for HLS videos streamed from Telltale's servers; no video ships |
| Debug menu | None shipped (F1, backtick, F2–F12 do nothing). DebugMenu.lua, DebugHUD.lua, Debug.imap, Cheat.imap still ship; Episode.lua still calls DebugMenu_AddButton per scene. Only S1's DebugLoader.lua is missing |

## 2. Archives and crypto

All work with the S1 stack: containers, TTA4 tables, CRC-64 names, the MC2 Blowfish key, encrypted Lua and resdescs (incl. the one bytecode resdesc), GameVfs resource-set mounting. Slicing note: the winning Episode.lua is Ep205's patch, so a slice must mount the episode's own sets (as SP2h does for S1). Effort S.

## 3. Formats

**Registry — no today.** `mcsm json s2 --check` reports `Dlg: file 0x181c7fd1, descriptor 0xa9817ccf` on every file; hard-coded at tools/mcsm/lib/src/meta_json_job.dart:24, slice_job.dart:29/432/528, convert_job.dart:33. Fix is generated: gen_meta_types on TTK's S2 vdb (648 types) plus version picks from S2's own class tables (61,326 meta files, 370 classes, 0 unnamed). TTK has wrong CRCs for DlgLineCollection, DlgLine, LogicGroup::LogicItem and the Enlighten classes. Effort S.

| Class | Reads today | What's new | Effort |
|---|---|---|---|
| Chore | yes, 9,886/9,889 | AutoActStatus (9,842), StyleIdleTransitionsRes (3,323), new KV<Vector2/ScriptEnum/Quaternion/Handle<SoundData>/CompressedPathInfoKey>, procedural IK keys; 3 failures are SoundEventName<2>::Sample and ParticleInverseKinematics | S codec, M engine |
| Scene | yes, 153/154 | adv_prisonMaze: odd T3LightSceneInternalData version | S |
| Prop | partly, 4,444/4,734 | 290 embed T3MaterialData/T3MaterialCompiledData | M |
| Dlog | yes, 77/77 | dlogToFlow 72/77; 5 need DlgNodeCancelChoices (4 dlogs) and DlgNodeStoryBoard (env_rivalTown) | S |
| Landb / llm | landb 770/770; llm no | llm fails on DlgIDSet TRange | S |
| Wbox, imap, skl, sprite, overlay, amap, soundeventbankmap, estore, epage | exact | – | – |
| bgm, tmap, bgh | bgm, tmap exact; bgh trailing bytes | BlendGraph = Jesse's free-walk locomotion; TransitionMap = emotions | S codec, M runtime |
| .dss, preload packages | no | small codec differences | S |

| Visual subsystem | Reads today | What's new | Effort |
|---|---|---|---|
| Textures | no (codecs.dart:531, S1 v5 only) | T3Texture v9; Python tex_s2.py reads the layout | M |
| Fonts, particles | no | embed v9 textures | S after textures |
| Meshes | no (codecs.dart:497, S1 v18 only) | D3DMesh v45/T3MeshData; Python mesh_s2.py 401/401 (2026-10-10) | M |
| Skeletons | yes | same layout | – |
| Animations | partly | CSPK2 in 548/600 sampled clips; decoder traced from 0x14068acc0, Python 271/271 exact, not in Dart; 362/401 sampled clips fail today | M |
| Materials/shaders | no | 5 ZCTT packs; header 0x844ff3c8 v157; 86,439 programs, 35,320 shaders, DXBC vs/ps_5_0 (S1: D3D9 SM3); look must be re-traced | L |
| Lighting | no | lightmap atlas → mesh mapping (MeshSceneLightmapData) undecoded; 18 .probe with TetrahedralMeshData; SH volumes; Enlighten .enl (244 MB, opaque Geomerics) in 30 scenes | lightmaps M, Enlighten XL |

Texture sweep (6,284 headers): DXT5 3,021, RGBA8 2,228, DXT1 993, A8 24, ARGB8 14, one each RG8/R32/L8/RGBA16F; no BC4–BC7. 2D 4,284; cube 11 (type-35 probes); 3D 3 (type 36, `adv_*_sv_{mq,lq}`); 2D array 1,986 (1,984 type-37 lightmap atlases, 3 slices). Ep201 Enlighten scenes: beaconTownOutskirts, caveWonders(Tunnels), seaTempleInterior(Center), three previouslyOn copies; not the treasure room.

| Subsystem | Reads today | What's new | Effort |
|---|---|---|---|
| Lua | yes, 322/322 redump, unluac 322/322 | exe is MSVC 2015 x64/UCRT: S1's x87/CRT number/text quirks must be re-checked | S + M exe profile |
| Banks | yes, 14/14 byte-exact | DSP 33 channelmix (6 buses), 35 objectpan (7 Ep205 crowd events), 36 multiband EQ (15 events), timelocked multi instruments (197 uses / 150 events); mcsm_audio and the Rust mixer model 1.06's set only | M |
| Voice | yes | lossless Ogg remux | – |
| Video | n/a | none shipped | – |
| Saves/prefs | mostly (registry) | MSV6 .prop, .bundle, .estore, .epage under Documents/Telltale Games/s2 | S–M |

S1 → S2 choices: SaveFileImporter/CrossTitleSaveManager read S1's `_saveslot<n>_id.estore` via cross_title_saves.prop with QueryEventLog; otherwise the shipped generatedLog20x. Ep201 reads S1 logic like "Episode 103 - Chose Magnus".

## 4. Engine and runtime differences

S2 scripts read 805 external globals; 653 exist in the exe, 420 of those already bound in mcsm_game. **114 new**: scene/agent (AgentFindInScene 77 sites, AgentExistsInScene 64, ChoreGoToPauseAndKill 24, SceneAddWithOptions, SceneRemoveAsync/RemoveAll, SceneGetSceneCamera, agent priorities, AgentEnableMover, AgentRotateToWorld, AgentSetRunning, ControllerFind, AnimationGetLength, PhysicsMoveAgent, SetFreewalkEnabled, Get/SetTimeScale); dialog (DlgInsertNode, DlgSetObjUserPropsValue, DlgSetTimeCondition, DlgPreSelectChoice, DlgEvaluateGetNextChore); ~15 Localization*; render (RenderSetScale, RenderEffectPreload*, ResourceSetReconfigure); input (InputMapperKeyPressed/KeyValue/GetAllEvents, InputHasMouse); Movie*; 10 TellNet* (Crowd Play); Facebook*/Http*/NetworkAPI*; sound (SoundPlayEventByGuid, SoundGetGuidFromProperty, ReloadMasterAudioBus). **119 more** are called by S1 scripts too but were never bound (e.g. InputMapperAddEvent, 622 sites). All bindings register through 0x14015b5e0; scanning its callers gives 1,425 names with C addresses (`oracle/s2_lua_bindings.tsv`).

131 classes have no S1 descriptor; runtime-relevant: AutoActStatus, StyleIdleTransitionsRes, BlendGraph, TransitionMap, T3Material*, T3MeshData, Enlighten*, HBAO/DOF/Bokeh enums, Scene::AgentQualitySettings.

Dialog UI: GameDialog.lua replaced by DialogChoices.lua + DialogInstanceManager.lua; new MultiQTE and StruggleQTE. Menus: a widget framework (MenuStack, ListButton/Toggle/Slider, Carousel, CascadingList, Popup, Tooltip …); screens Main, Episodes, Saves, Options, Audio, Graphics, Gameplay, Controls, Languages, Accounts, CrowdPlay, Stats, Extras, Video, Pause, EndEpisode; Graphics has Texture Quality, Render Quality (low/high), HBAO preset, DOF Quality, Bokeh Quality. This is goal-s2-menus; it is Lua and data.

## 5. Oracle

Wine 11 + DXVK 3.1.1 (native d3d11/dxgi) on the RTX 4060 Ti; own prefix `/mnt/storagelinux/mcsm/agents/s2survey/prefix`; exe sha256 `cbd6cc97…12c4ba` = the Mac's; own Xvfb `:91`; no audio device; no redists. Logos → title → main menu → Episodes → New/Continue (S1 import) → Jesse picker (12 looks) → episode select → brightness → recap → treasure room → first timed choice ~105 s in ("Anything for a good story." / "Better to be truthful." / "It's your call, Lukas." / "...", `oracle/ep13.png`). No crashes; menu ~29.8 fps (internal cap). D3D11 FL 11_1, swapchain 1280×800 B8G8R8A8; RenderDoc 1.46 captures it.

An S2 harness needs: (1) a 64-bit Rust dxgi.dll/d3d11.dll proxy (x86_64-pc-windows-gnu) loading DXVK by full path under another name; frames from the back buffer (Present, vtable 8); (2) a game-loop hook, not Present, because of the RenderThread — still to trace: the loop, the fixed-dt float, the main lua_State global, input enqueue, agent/string layouts (MSVC 2015 x64); (3) Lua through the binding table: DoString 0x1404c2ad0, LoadScript 0x1404c2420, ChorePlay 0x1404ae860, DialogRun 0x1404b5820 (lapi guesses near 0x14095b000 unconfirmed); (4) fixed addresses come free under Wine (loads at 0x140000000; on Windows clear DYNAMIC_BASE in a copy); (5) scene starts from the shipped DebugMenu Lua; (6) a fourth winelock slot with its own display; (7) for audio, the 64-bit FMOD 1.09.04.

## 6. First slice proposal

Opening path: `PreviouslyOnMC201()` → PersistentLogic_SetGameLogic → opens `adv_previouslyOnMC201` (the S1 recap), adds `adv_orderHallTreasureRoom201` and `ui_fryingPan` → the treasure room's `env_orderHallTreasureRoom_intro.dlog` from cs_Enter2: logic → Checkpoint() → exchange `env_orderHallTreasureRoom_intro_cs_Enter_1.chore` → Notification_ShowTutorial ("You have a limited time to choose!") → idle `bg_orderHallTreasureRoom_intro_Enter_blocker2.chore` → the choices. The oracle reached exactly this choice.

| Scope | Files | MB | Breakdown |
|---|---|---|---|
| Treasure room alone | 1,135 | 83 | 177 d3dtx (62 MB), 260 meshes, 337 anm, 119 chores, 223 props, 8 skl |
| With the recap | 2,092 | 388 | 500 d3dtx (338 MB, mostly 42 lightmap atlases), 713 meshes, 343 anm, 142 chores |

Suggested order: S2a readers (registry as a season parameter, T3Texture v9, D3DMesh v45, CSPK2, T3MaterialData, CancelChoices/StoryBoard in the flow format; slice the treasure room) → S2b the S2 harness → S2c playback (bindings, S2 dialog UI, Lua exe profile) → S2d the look (lightmap atlases, SM5 materials) → the recap, then the whole episode; Enlighten when a scene needs it (beaconTownOutskirts is next in Ep201).

## Open questions for the user

1. Enlighten (30 scenes incl. Ep201's beaconTownOutskirts, caveWonders): (a) re-implement its runtime solver from the exe (XL), (b) bake its output per scene from the oracle (smaller, not dynamic), (c) treat as static probe/lightmap lighting?
2. Online features (TellNet/Crowd Play, HLS Extras videos, Facebook/accounts): leave out and hide their menu entries, as S1's offline decision?
3. S1 → S2 save import: from the port's own S1 save store (its event log), from the shipped generatedLog20x presets, or both as the exe's Continue/New does?
4. Jesse: S2 offers 12 looks — default look for the first slice?
5. Slice start: include the recap (388 MB, the real new-game path) or start at the treasure room (83 MB, debug-style)?

## Notes for the refactor (season as a parameter)

- `MetaTypeRegistry.s1` hard-coded in meta_json_job.dart:24, slice_job.dart:29/432/528, convert_job.dart:33, tools/oracle/setpref.dart.
- S2 registry recipe: `make_s2_registry.sh` (gen_meta_types prefix s2, picks in `data/evidence/s2survey/lua/s2_pick.txt`, S1 fallback for nested types).
- telltale `codecs.dart:497/531` gate mesh/texture readers on S1 versions.
- 13 non-test Dart files mention `'s1'` or `converted/s1`.

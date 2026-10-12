# SP4d-2: the game session in the player (2026-10-12)

`apps/mcsm_player` plays the treehouse on S1's own Lua (`mcsm_game`'s GameSession) instead of SP3's D1 driver, with mouse and keyboard through the exe's input path, an overlay drawn from the game's UI scenes and input scripts for capture runs. Plan: `docs/superpowers/plans/2026-10-12-sp4d2-player-session.md`; research: `research/2026-10-12/sp4d2/REPORT-input.md`; status: `docs/memory/status-sp4d2.md`.

## Result

- **Input:** keys as Windows VKs, mouse buttons as the WndProc's platform codes with the pick, the wheel, move/leave, the focus gate, dispatch at frame step 6 with rollover, one thread per mapping — tested against REPORT-input's semantics. Choices are clicked (`ui_dialog_mouseN` → `DoString("Dialog_ActivateChoice( N );")`).
- **Overlay:** the shown UI scenes' text agents (choices on their boxes, subtitles, "Paused"), the dialog timer, the fade, a drawn cursor.
- **One node per agent** (chore movers and Lua setters), the scene camera (a chore's Active Camera, else the Lua layer; "Camera Push"), camera-change callbacks on chore cuts.
- **Regression:** the headless picked D1 (a click on "Chicken-sized zombies.") matches SP3f's choice and every line through cs_treeHouse_7 within a frame; the player's capture registers 20 of 22 frames against the footage at s = 1.000 ± 0.005 (as 3g; 7.05/8.55 s are 3g's crane offset), in `/Volumes/external/mcsm-data/reports/4d2/accept`.
- **Census:** 232 engine names called over 300 s, all bound.
- **Tests:** mcsm_game 194, mcsm_runtime 44, mcsm_player 37 (toolchain), tools/mcsm 60, and the other packages green on `main` after the merge.
- **Open for 4e:** walk boxes and pathing; the reticle's LookHere node; frame cost (median 25 ms, p95 42 ms with the Lua); double clicks; pad input.

## Final review

A fresh reviewer (Opus) read the branch: no Critical findings, five Important ones, all fixed (four with tests that failed first; the fifth was this report).

- I1 Lua cursor warps undone by the resample — input_test "a Lua cursor warp survives…" RED→GREEN, mcsm_game 194/194
- I2 button state lost over the bars and I4 mouse buttons missing from InputPCIsVKeyPressed — input_map_test ButtonTracker/vkOfButton, player 37/37
- I3 emptied Active Camera fell back to the layer for a frame; camera events now from GameScene.camera — nodes_test "an empty Active Camera holds…" RED→GREEN, suite 194/194
- (re-graded up) malformed imap records fail soft with a named dev line — input_test RED (no named line)→GREEN; docs: Camera Push pop and the click latency tagged INFERRED/[SIM]

## Rulings (in the order made)

Each: what was decided — why — what it costs if wrong.

- Task 1: Ruling: slice_input_data_test checks the re-sliced output on the drive (gamedata tag, skips without it) instead of running the 75 s slice job in the test; added scenes are records + manifest scenes (only the game scene gets an .fscene), so the test checks those — cost if wrong: none
- Task 1: Ruling: Lua-named .anm files convert as prop clips only (their one S1 caller, QuickTimeEvent_UI, plays them on skeleton-less agents) — cost if wrong: a skeletal PlayAnimation finds no clip (nil)
- Task 1: Ruling: readLights keeps the game scene's lights only (agents without a 'scene' field); ui_menuPause's two lights would otherwise light the treehouse — cost if wrong: none for the 3D scene; UI-scene lighting is the overlay's concern
- Task 1: Ruling: ui_reticle.scene now activates at boot (Reticle.lua adds it, as the game does); boot_data_test's set grows by it — cost if wrong: none
- Task 2: Ruling: a closed Lua state's cached input handlers are dropped at shutdown (dropHandlers; the exe's refs index the old registry) — cost if wrong: none (a new state re-resolves)
- Task 2: Ruling: a non-function handler global is logged (ScriptOutput) and not called, where the exe caches it and the call fails silently — same observable — cost if wrong: none
- Task 2: Ruling: CursorSetPos takes a normalized Vector (x, y) like CursorGetPos returns (not in the dossier; its one S1 use pairs with CursorGetPos) and notifies the host through onCursorSet to warp — cost if wrong: a script passing pixels lands off-screen
- Task 2: Ruling: AgentIsParentProperty re-read at 0x784e10: IsMyParent(handle, 1) on the agent props — recursive, true for the set itself; ours already matches (REPORT-input open 7 closed)
- Task 3: Ruling: a never-driven agent's anchor is its session node (initialised from the scene transform), equal to sceneLocal until something moves it — cost if wrong: none observed (compare_d1 40/42 unchanged)
- Task 3: Ruling: AgentGetWorldPos(Jesse, "LookHere") finds no node (no slice skeleton has the LookHere CRC 70b3908f91f2d5b4): ScriptError + nil per the dossier, now every frame at free walk via ReticleCameraControl — where the exe's player gets that node is open for 4e — cost if wrong: the reticle camera's proxy position is unavailable headless until 4e
- Task 4: Ruling: the deferred minor #12 (Lua reset dropping engine key callbacks) is fixed now because the Camera Push callback depends on it: clearCallbacks(keep:) keeps EngineKeyCallbacks — cost if wrong: none
- Task 4: Ruling: overlay texts are the shown ui_* scenes' agents with a non-empty "Text String" and Runtime: Visible not false, placed by their world origin (text alignment/size not modelled; the player draws plain widgets) — cost if wrong: text placement differs from the game's glyph layout
- Task 5: Ruling: InputScript and its runner live in mcsm_game (pure Dart, testable headless; Task 6's d1_test uses them), not the player — cost if wrong: none
- Task 5: Ruling: the player renders the game scene's camera (GameScene.camera: a chore's Active Camera, else the Lua layer) with cameraFov (FOV × scale, kept current by CameraLens.lua); SP3's director keeps running for the event log's camera events — cost if wrong: a lens zoom the Lua doesn't mirror into Field of View renders at the wrong FOV
- Task 5: Ruling: the OS pointer is hidden and a virtual cursor is drawn: the pointer moves it, Lua's CursorSetPos/CenterScreen moves it (offset re-based), since Flutter can't warp the OS pointer — cost if wrong: none for logic; feel differs from the OS cursor
- Task 5: Ruling: double clicks (0x304, CS_DBLCLKS) are not emulated: every click is press + release — cost if wrong: a fast second click posts a 0x330 Begin the exe would not (REPORT-input open 2)
- Task 5: Ruling: DoString had no Lua binding (the census never reached it: only button commands call it); bound over ScriptManager.doString — found by the scripted click
- Task 6: Ruling: the D1 driver leaves the player (--entry/--choice removed) but stays in mcsm_runtime as the regression harness of its own D1, look-at and the audio bridge's data tests (mcsm_runtime cannot depend on mcsm_game) — cost if wrong: a dead-ish driver to maintain until those tests move to mcsm_game
- Task 6: Ruling: the picked D1 clicks two frames before D1's modelled selection time — the game's click latency (dispatch → ActivateChoice's Yield → DlgSelectChoice → the next dialog update); the player capture's script uses after = 6.56 s so the selection lands on D1's frame (24.65 = 24.6 + the 0.05 s boot lead) — cost if wrong: none (D1's time is a model of the footage)
- Task 6: Ruling: the picked run's first test had a 2-frame tolerance; tightened to the plan's one frame (it passes)
- Final: Ruling: an emptied (still runtime-set) "Active Camera" holds the last chore camera, as SP3's footage-accepted director did; only Camera.lua's PropertyRemove falls back to the layer (INFERRED) — cost if wrong: a chore-ended cut shows the held camera where the exe shows the layer top
- Final: Ruling: compare_d1 now sees the Lua layer's cameras at scene start (cam_fx, cam_cutsceneChoreSpin, Game_NewScene's push of cam_cutsceneChore one frame before the chore's key): 39/42 within a frame + 1 off (the same camera agent a frame early, via the layer) + the 2 explained missing — D1 never modelled the layer; the log now records what renders — cost if wrong: none
- Final: Ruling: the footage capture was not re-run after the camera-hold fix — it changes only chore-to-chore transition frames, none of which is a sampled frame (19.05, 21.05, 26.05, 43.05 fall inside chores) — cost if wrong: a registration differs from 20/22

## Deferred minors

- Active Camera precedence vs a Lua CameraPush while a chore camera is set (Camera.lua's PropertyRemove path) needs a test before 4e relies on it
- the scenes.dart GetCamera doc comment sits on the choreCameraOf field
- the overlay fade treats an unset Runtime: Visible as shown and ignores ui_overlay being hidden (SP3's rule required true)
- InputScriptRunner rescans the event log every tick (quadratic over long captures)
- CursorGetPos ignores its idx; _lastCamera/_choreCamera never pruned; Camera Push closures pile up on re-setup (idempotent)

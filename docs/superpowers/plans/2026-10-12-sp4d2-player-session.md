# SP4d-2: the game session in the player — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `apps/mcsm_player` plays the treehouse from S1's own Lua (`GameSession`, 4d-1) instead of SP3's D1 driver: real mouse and keyboard input through the exe's input path, an overlay drawn from the session's UI scenes, capture runs driven by an input script, and the D1 footage and event-log regression passing on the new path.

**Architecture:** Five layers, bottom up. (1) The slice gains what input needs: every `.imap` of the mount, `ui_reticle.scene`, the pause-menu scenes and the animations Lua names. (2) `mcsm_game` gets the exe's input path — event queue, platform remap, dispatch at frame step 6 with rollover, `HandleEvent` starting one ScriptThread per matching mapping — and a session cursor. (3) One node per agent: `mcsm_runtime`'s `AgentWorld` keeps its anchors in a node store the session backs with its `GameAgent` nodes, so chore movers and Lua setters move the same node. (4) An overlay model reads the visible text agents of the shown UI scenes, the dialog timer and the fade. (5) The player wraps a `GameSession`, maps Flutter events to engine events, draws the overlay as plain widgets and feeds capture runs from an input script.

**Tech Stack:** Dart 3.10 (pure-Dart packages), Flutter ≥ 3.47 with flutter_scene 0.24.3 (the player), our Lua 5.2 VM (`mcsm_lua`), `mcsm_flow`, `mcsm_runtime`, `mcsm_chore`.

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md` (sections "Input", "Overlay model", "`apps/mcsm_player`", plan row 4d). Research: `research/2026-10-12/sp4d2/REPORT-input.md` (the input path; cited below as RI), `research/2026-10-12/sp4d/REPORT-api-rest.md` (picking, cursor; RAR).

## Global Constraints

- Data output goes only under `/Volumes/external/mcsm-data/`; never touch other files on that drive.
- Never commit game files or anything extracted or derived from them (captures, renders, slices, imap dumps, footage pairs).
- Flutter builds and tests run only on the APFS toolchain image `/Volumes/mcsm-toolchain`; pure-Dart packages run `dart test` in the repo.
- Pure-Dart packages stay free of Flutter.
- Fidelity to GameApp.exe beats convenience; every engine behaviour cites its `[EXE 0x…]`/REPORT source, and every deviation is a ledgered ruling.
- Lua sees the exe's silent failures (nil, `""`, nothing); we see a dev-log line; no Dart exception leaves a binding or the frame.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; stage explicit paths; merge locally, no PRs.
- Approved by the user (2026-10-12): the slice additions — `.imap` maps, `ui_reticle.scene`, the pause-menu scenes (`ui_menuPause.scene`, `ui_bgMusic_menuPause.scene`), the Lua-named animations.

## Review Focus

1. **A handler deactivates its own mapper mid-dispatch** (`Dialog_ActivateChoice` → `EnableInput(false)`): later mappings of that mapper and later mappers miss the event; nothing crashes (RI Q3 step 6). Tested in Task 2.
2. **A click where nothing selectable is under the cursor:** handlers get `agent = nil`, `agentName = ""`; rollover sends one roll-off for the old agent. Tested in Task 2.
3. **The player loses focus:** the input gate closes, queued events are dropped at dispatch, nothing is enqueued; regaining focus resumes (RI headline 8). Tested in Task 2 (gate) and Task 5 (focus wiring).
4. **Real-time dt spikes** (a slow frame, a debugger pause): the session clamps dt as the exe does (0 above 5 s, at most 0.1) so a hitch doesn't skip timers or choices. Tested in Task 5.
5. **A window that isn't 16:9 or is resized:** event x, y and the overlay use the 16:9 render area inside the letterbox, not the window; the cursor maps through the same rectangle. Tested in Task 5.

---

### Task 1: Slice additions — input maps, reticle and pause-menu scenes, Lua-named animations

**Files:**
- Modify: `tools/mcsm/lib/src/slice_job.dart` (records, `luaNamedFiles`, imap roots)
- Modify: `tools/mcsm/test/lua_named_files_test.dart`
- Create: `tools/mcsm/test/slice_input_data_test.dart` (tag `gamedata`)
- Re-slice: `/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse`

**Interfaces:**
- Produces: `json/imap/<Name>.imap.json` (typed mirror: `root.mName`, `root.mMappedEvents[]` of `{mInputCode, mEvent, mScriptFunction, mControllerIndexOverride}`) for every `.imap` the Ep101 mount resolves (28); `scenes/ui_reticle.fscene`, `ui_menuPause`, `ui_bgMusic_menuPause` with their records; prop clips `animations/_props/<stem>.json` for Lua-named `.anm` files.

- [ ] **Step 1: Write the failing tests.** In `lua_named_files_test.dart`: `luaNamedFiles(['ui_action_arrowCurved.anm', 'Dialog', 'x.imap'], exists)` includes `ui_action_arrowCurved.anm` and `Dialog.imap` when they exist. In `slice_input_data_test.dart` (gamedata, skips without `s1/`): run the slice job for the treehouse into a temp dir under the drive with `addedScenes: ['logic.scene', 'ui_dialog.scene', 'ui_inventory.scene', 'ui_subtitle.scene', 'ui_reticle.scene', 'ui_menuPause.scene', 'ui_bgMusic_menuPause.scene']` and assert: 28 `json/imap/*.imap.json`; `Dialog.imap.json` maps `816/1 → Dialog_OnMouseL`; `scenes/ui_reticle.fscene` exists; `animations/_props/ui_action_arrowCurved.json` exists with a positive `length`.
- [ ] **Step 2: Run** `cd tools/mcsm && dart test test/lua_named_files_test.dart test/slice_input_data_test.dart` — Expected: FAIL (no `.anm`/`.imap` handling, no imap records).
- [ ] **Step 3: Implement.**
  - `luaNamedFiles`: extensions `.prop .chore .dlog .anm .imap`.
  - Roots: every mount file ending `.imap` (they're named only from Lua strings, RI headline 6), as `_agents.amap` is added now.
  - Records: add `'imap'` to the typed-JSON record list.
  - A Lua-named `.anm` without a binding agent is converted as a prop clip (the existing `convertPropAnimationS1` path at `animations/_props/`).
- [ ] **Step 4: Run** the tests — Expected: PASS. Re-slice the treehouse with the seven added scenes (`dart run tools/mcsm/bin/mcsm.dart slice …`); expected `0 failed`. Re-run every `slicedata` suite (`mcsm_runtime`, `mcsm_chore`, `mcsm_look`, `mcsm_game`, `mcsm_flow`); re-baseline counts that move only because the slice grew, each with a comment citing 4d-2.
- [ ] **Step 5: Commit** `sp4d2: slice — input maps, ui_reticle and the pause-menu scenes, Lua-named animations`.

### Task 2: The input path in `mcsm_game` — maps, queue, dispatch, cursor, rollover

**Files:**
- Modify: `packages/mcsm_game/lib/src/input.dart` (maps from the slice, `InputEvent`, queue, dispatch)
- Modify: `packages/mcsm_game/lib/src/session.dart` (step 6 `input` phase; `focused`; `cursor`)
- Modify: `packages/mcsm_game/lib/src/api/rest.dart` (cursor and rollover bindings; replace the `CursorGetPos`/`CursorGetAgent` constants)
- Modify: `packages/mcsm_game/lib/src/api/selectable.dart` (expose `pick` as `GameSession.pick`)
- Test: `packages/mcsm_game/test/input_test.dart`, `test/support/session_fixture.dart` (fixture imaps)

**Interfaces:**
- Produces:
  - `class InputEvent { InputEvent(this.code, this.type, {this.x = 0, this.y = 0, this.controller = -1, this.agent, this.targets}); final int code, type; final double x, y; final int controller; final GameAgent? agent; final Set<String>? targets; }`
  - `GameSession.post(InputEvent e)` — enqueue 0x56f820: codes with `& 0x1000` fan out through the platform remap (0x1080 → 0x330, 0x300; 0x1081 → 0x331, 0x301; the pad table RI Q2); dropped while `!focused`.
  - `GameSession.focused` (bool, default false — the exe's gate starts closed; the player sets it on focus), `GameSession.cursor` (`({double x, double y})`, normalized render-area coordinates, top-left origin), `GameSession.rollover` (`GameAgent?`).
  - `GameAgent? GameSession.pick(double x, double y, {bool selectableOnly = true, GameScene? scene})` (moved from `selectable.dart`'s closure).
- Consumes: the slice's `json/imap/*.imap.json` (Task 1).

- [ ] **Step 1: Write the failing tests** (fixture: `json/imap/test.imap.json` mapping `0x330/1 → OnClick`, `0x41/0 → OnA`, `0x41/0 → OnA2`, `0x320/0 → OnRollOn`, `0x320/1 → OnRollOff`; a second `other.imap.json` mapping `0x41/0 → OnOther`):
  1. `InputMapperActivate("test")`, focus on, `post(InputEvent(0x41, 0))`, tick → `OnA` then `OnA2` ran in that frame, each with `event.code == 65`, `event.type == 0`, `event.agentName == ""`; handlers are threads (a `Yield()` inside resumes in the same frame's walk).
  2. A handler that calls `InputMapperDeactivate("test")` stops `OnA2` and keeps `OnOther` (in `other`, activated after `test`) from seeing the event.
  3. `post(InputEvent(0x1080, 1, x: .5, y: .5, agent: Other))` → `OnClick` sees code `0x330`, `agentName == "Other"`; no handler for `0x300` runs nothing.
  4. Rollover: cursor over `Other` (cam1, FOV 60, Other at (0,0,5)) → one `OnRollOn` with `Other`; cursor moved off → one `OnRollOff`; `RolloverResetStatus()` then a frame with the cursor still on `Other` → a fresh `OnRollOn`.
  5. Gate: `focused = false` → posted events never run; queued events are dropped at the next dispatch.
  6. A nil handler global is re-resolved: define `OnA` after the first event; the second event runs it.
  7. `CursorGetPos()` returns the cursor set before the frame; `CursorSetPos(Vector(.25,.75,0))` reads back at once; `CursorGetAgent()` is the pick under the cursor.
  8. dt ≤ 0: queued events wait (no dispatch).
- [ ] **Step 2: Run** `cd packages/mcsm_game && dart test test/input_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** per RI Q3 exactly:
  - Maps load lazily from `json/imap/<name>.imap.json`, keyed by lower-cased file name with `.imap` (`"Dialog"`, `"Button.imap"` both resolve).
  - Dispatch at step 6 (only when dt > 0): resample the cursor (the host's value, set by the player before the tick); gate (closed → drop all); merge pending with a targeted `0x320/0` for a live rollover agent; the rollover pick (`0x320/1` old, `0x320/0` new, `0x320/1` when nothing is hit); the event loop (count re-read per event; head → tail; `next` taken after each mapper; a mapper deactivated during its own walk ends that event's walk).
  - `HandleEvent`: skip inactive; target filter; match code and type; resolve with `rawget(globals, name)` each time the cached ref is nil; the event table built in key order `code, type, x, y, controller, agent, agentName`; `controller` = override ≠ −1 ? override : event's; `lua.sm.start(fn, [table])` (resumed now); stop the mapping loop when the mapper goes inactive.
  - Cursor: `CursorGetPos` (Vector3 x, y, 0), `CursorSetPos`/`CursorSetAtScreenCenter` (store now), `CursorGetAgent` (pick), `RolloverResetStatus` (drop the rollover agent, no event). `CursorHide` stays a visibility-only no-op.
  - `AgentIsParentProperty`: re-check its default recursion against 0x… in RAR/RI open item 7 and fix if it differs (ledger the finding either way).
- [ ] **Step 4: Run** the tests — Expected: PASS; `dart test` (whole package) green; census on the re-slice: every called name bound.
- [ ] **Step 5: Commit** `sp4d2: the input path — imap maps, the event queue and remap, dispatch with rollover, the session cursor`.

### Task 3: One node per agent — chore movers and Lua setters share it

**Files:**
- Modify: `packages/mcsm_runtime/lib/src/world.dart` (`AgentNodes` store; default in-memory)
- Modify: `packages/mcsm_runtime/lib/src/runtime.dart` (constructor takes an optional `AgentNodes`)
- Modify: `packages/mcsm_game/lib/src/session.dart` (`_SessionNodes` over `GameAgent`)
- Test: `packages/mcsm_runtime/test/world_nodes_test.dart`, `packages/mcsm_game/test/nodes_test.dart`

**Interfaces:**
- Produces: `abstract interface class AgentNodes { JointValue? anchor(String agent); void setAnchor(String agent, JointValue v); }` and `class MapAgentNodes implements AgentNodes` (today's behaviour); `Runtime(SliceIndex slice, {AgentNodes? nodes})`; `AgentWorld(SliceIndex slice, {AgentNodes? nodes})`.
- Consumes: `GameAgent.localPos` / `localQuat` (Telltale frame, float32 `Vec`/`Quat`).

- [ ] **Step 1: Write the failing tests.**
  - `world_nodes_test`: an `AgentWorld` over a custom `AgentNodes` writes a mover's result through `setAnchor` and `local(agent)` reads `anchor(agent)` back.
  - `nodes_test` (session fixture with a mover chore `walk.chore` moving Hero +1 x over 1 s): after `ChorePlay("walk")` and 1.1 s of ticks, `AgentGetPos("Hero").x` has grown by 1 (± 1e-4); `AgentSetPos("Hero", Vector(5,0,0))` makes `session.runtime.world.local("Hero").translation.x == 5`.
- [ ] **Step 2: Run** both — Expected: FAIL.
- [ ] **Step 3: Implement.** `AgentWorld` keeps anchors only through its `AgentNodes`; the session's store maps `anchor(name)` to the live `GameAgent`'s local transform (null for an agent with no live node) and `setAnchor` to its `localPos`/`localQuat` (converted to float32). The 4d-1 attachment handler keeps re-parenting `GameAgent`s; `AgentWorld`'s own `_location` map stays for the binding. Ruling to ledger: a never-driven agent's anchor is its node (initialised from the scene's transform), which equals `sceneLocal` until something moves it.
- [ ] **Step 4: Run** both packages' suites, plus `mcsm_runtime`'s `slicedata` D1 test (the D1 driver uses `MapAgentNodes`) — Expected: PASS; census and `compare_d1` unchanged (40/42).
- [ ] **Step 5: Commit** `sp4d2: one node per agent — AgentWorld anchors live in the session's nodes`.

### Task 4: The overlay model

**Files:**
- Create: `packages/mcsm_game/lib/src/overlay.dart`
- Test: `packages/mcsm_game/test/overlay_test.dart`, `packages/mcsm_game/test/overlay_data_test.dart` (slicedata)

**Interfaces:**
- Produces:
  - `class OverlayText { final String agent, scene; final String text; final ({double left, double top, double right, double bottom})? box; final double sx, sy; final List<double>? color; final bool selected; }` — screen values normalized to the 16:9 render area.
  - `class OverlayModel { final List<OverlayText> texts; final double? timer; final List<double>? fade; final bool paused; }` — `timer` is `1 − time/length` of the controller playing `ui_dialog_timer.chore` (null when none); `fade` is `ui_overlay`'s fade colour (the SP3 `overlayColor` rule); `paused` is `ui_overlay_textPaused` visible.
  - `OverlayModel GameSession.overlay()` — the visible agents with a non-empty "Text String" in the active, unhidden scenes whose name starts with `ui_`, in render-priority order; position = the agent's world origin through its scene's camera; box = its Selectable box's projected corners' bounds; `selected` = it is the rollover agent.
- Consumes: `worldToScreen`, `selectableBox`, `worldCorners` (4d-1), `GameSession.rollover` (Task 2).

- [ ] **Step 1: Write the failing tests.**
  - `overlay_test` (fixture): an agent in a `ui_test.scene` with "Text String" `"Hi"` appears once; hidden (AgentHide) → gone; scene hidden (SceneHide) → gone; empty text → gone; its box brackets its screen position.
  - `overlay_data_test` (slicedata): boot the treehouse with dt 1/30; at the first choices (the 'choices' event) + 1 s the overlay holds texts "Huh?", "Chicken-sized zombies.", "Zombie-sized chickens.", "..." from `ui_dialog_mouse1..4`, top to bottom, with boxes inside the render area, and `timer` in (0, 1); at a voice line the subtitle text equals `SubtitleGetText` of the live subtitle.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement** `overlay.dart` (no Flutter).
- [ ] **Step 4: Run** — Expected: PASS; whole package green.
- [ ] **Step 5: Commit** `sp4d2: the overlay model — UI text agents, the dialog timer, the fade`.

### Task 5: The player on `GameSession` — input, overlay, input scripts

**Files:**
- Modify: `apps/mcsm_player/lib/src/app/session.dart` (wrap a `GameSession`; `--entry=boot|d1`)
- Modify: `apps/mcsm_player/lib/src/app/args.dart` (`--entry`, `--input=<script.json>`, `--seed`)
- Modify: `apps/mcsm_player/lib/src/app/realtime_mode.dart` (Flutter events → engine events; focus → gate; dt clamp)
- Modify: `apps/mcsm_player/lib/src/app/capture_mode.dart` (input script)
- Create: `apps/mcsm_player/lib/src/app/input_map.dart` (Flutter logical keys → Windows VKs; pointer → engine events)
- Create: `apps/mcsm_player/lib/src/app/input_script.dart`
- Create: `apps/mcsm_player/lib/src/binding/overlay_view.dart` (plain widgets from `OverlayModel`)
- Modify: `apps/mcsm_player/pubspec.yaml` (`mcsm_game`, `mcsm_flow`, `mcsm_lua` path deps)
- Tests: `apps/mcsm_player/test/app/input_map_test.dart`, `test/app/input_script_test.dart`, `test/app/args_test.dart`, `test/binding/overlay_view_test.dart`

**Interfaces:**
- Consumes: `GameSession` (`tick`, `post`, `focused`, `cursor`, `overlay()`, `pick`, `runtime`), `InputEvent`, `OverlayModel` (Tasks 2–4).
- Produces:
  - `int? vkOf(LogicalKeyboardKey k)` — letters and digits as ASCII uppercase; arrows 0x25–0x28; Enter 0x0d; Esc 0x1b; Space 0x20; Shift (either) 0x10; Tab 0x09; F1–F12 0x70–0x7b; '.' 0xbe; else null.
  - `List<InputEvent> pointerEvents(PointerEvent e, Rect renderArea, GameSession s)` — left 0x1080, right 0x1081, middle 0x302 (0 down, 1 up, x, y normalized to `renderArea`, agent = `s.pick`); move `(0x310, 0)` (no agent); exit `(0x310, 1)`; wheel `0x321`/`0x322` type 1 only.
  - `class InputScript` — JSON list of `{"at": <s>}` or `{"on": "choices", "n": <k>, "after": <s>}` triggers with actions `{"click": "<agent>"}` (cursor to the agent's screen box centre, then 0x1080 0/1 one frame apart) or `{"key": "<VK>"}` (0/1 one frame apart).
- Behaviour:
  - `--entry=boot` (default) boots the slice through `GameSession.boot()` and renders the session's game scene; `--entry=d1` keeps SP3's driver until Task 6.
  - Real-time dt: the exe's frame rule — 0 above 5 s, at most 0.1 (RI/REPORT-engine Q1 step 1) — before `GameSession.tick`.
  - Focus: `WidgetsBindingObserver.didChangeAppLifecycleState` / the window's focus → `session.focused`.
  - The overlay paints each `OverlayText` at its box in the letterboxed 16:9 area (selected ones highlighted), the timer bar, the fade and "Paused".
  - Capture runs set `focused = true`, fix the RNG seed (`--seed`, default 0) and the clock (`time: () => 0`), and write the event log (`events.jsonl`) and the coverage report with the frames.
- [ ] **Step 1: Write the failing tests:** `vkOf` table rows; `pointerEvents` for a left click inside and outside the letterbox (outside → no events); `InputScript.parse` and its trigger timing ("on the 1st choices, click ui_dialog_mouse2 after 1.5 s" fires at choices.t + 1.5 and posts down/up on consecutive frames); args `--entry`, `--input`, `--seed`; overlay view paints one text widget per `OverlayText` (widget test with a fake model); a 0.5 s frame is clamped to 0.1.
- [ ] **Step 2: Run** on the toolchain image: `cd apps/mcsm_player && flutter test` — Expected: FAIL.
- [ ] **Step 3: Implement** the files above.
- [ ] **Step 4: Run** `flutter test` — Expected: PASS. Then a real-time smoke run (`flutter run -d macos --dart-define … --slice=<slice>`): the opening plays, hovering a choice highlights it, clicking "Chicken-sized zombies." plays `cs_treeHouse_2`; Esc opens the pause menu's texts in the overlay; the dev log has no Lua runtime errors.
- [ ] **Step 5: Commit** `sp4d2: the player runs the game session — input, overlay, input scripts`.

### Task 6: D1 regression on the new path; the D1 driver goes

**Files:**
- Create: `/Volumes/external/mcsm-data/reports/4d2/d1_input.json` (input script: on the 1st choices, click `ui_dialog_mouse2` at D1's pick time)
- Modify: `packages/mcsm_game/test/d1_test.dart` (the picked path: the first pick → `cs_treeHouse_2`'s lines in D1's order and times)
- Delete: `packages/mcsm_runtime/lib/d1.dart`, `packages/mcsm_runtime/lib/src/d1/`, D1-only tests; `--entry=d1` and `--choice` in the player
- Modify: `apps/mcsm_player` tests that used the driver

**Interfaces:**
- Consumes: Tasks 1–5.

- [ ] **Step 1: Write the failing test:** `d1_test` gains the picked run: an `InputScript` equivalent posts the click on `ui_dialog_mouse2` (Task 2's events) so the session takes choice 2 (`cs_treeHouse_2`) at D1's pick time ± 1 frame; the lines through `cs_treeHouse_7`'s end match SP3f's baseline order and times (± 1 frame, aligned on `cs_treeHouse_1`'s start).
- [ ] **Step 2: Run** — Expected: FAIL until the click path works end to end.
- [ ] **Step 3: Implement** whatever the run shows (fix, or ledger a traced difference).
- [ ] **Step 4: Run** the footage regression on the toolchain image: capture `--entry=boot --input=d1_input.json --at=<SP3f's 22 frame times + the session's boot offset>`; `python -I research/2026-10-11/sp3f/accept.py <footage> <capture> /Volumes/external/mcsm-data/reports/4d2/accept <offset> <vfov> <times>`. Expected: ≥ 20/22 frames at s = 1.000 ± 0.005, as SP3f/3g; `compare_d1` on the capture's `events.jsonl` with every difference explained. Then delete the D1 driver and its tests; every suite green.
- [ ] **Step 5: Commit** `sp4d2: D1 regression on the game session (footage + event log); the D1 driver goes`.

### Task 7: Docs and memory

**Files:** `docs/formats/engine-api.md` (input path, cursor, rollover, codes), `docs/memory/status-sp4d2.md`, `CLAUDE.md` index, `docs/reports/2026-10-12-sp4d2-player-session.md` (result, rulings, deferred minors).

- [ ] **Step 1:** Write the input facts confirmed in 4d-2 with their tags (RI Q1–Q7), and correct REPORT-engine's "a nil handler is cached and never re-resolved".
- [ ] **Step 2:** Status memory: what runs in the player, the regression numbers, the open items for 4e.
- [ ] **Step 3: Commit** `sp4d2: docs and status for the player on the game session`.

# SP4d-2 research: how input reaches the Lua (S1 GameApp.exe)

Scope: OS event → engine event queue → InputMapper → Lua handler, plus the cursor, rollover and picking, the treehouse path's maps and handlers, the UI cameras, and what an overlay can read.

Tags: `[EXE 0x…]` is an address in S1 GOG GameApp.exe (PROVEN = read in code, INFERRED = deduced). `[LOCAL file:line]` refers to the decompiled views in `/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/scripts/view/` or to slice JSON. `[SIM]` is an observation from our own headless `GameSession` (a read-only probe).

Scratch output (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4d2/` — `imap/*.imap.json` (the 28 Ep101-mount imaps as typed JSON), `imap_mappings.tsv`, `codenames.tsv`, `probe_imap_timeline.txt` with `probe.dart`/`probe2.dart`, `scene/ui_reticle.scene.json`, `scene/ui_main.scene.json`.

## Headlines

1. **Keyboard codes are Windows VKs.** Mouse buttons are platform codes that get remapped.
   - Keys: `code = VK` for every standard key (letters, digits, arrows, Enter 0x0d, Esc 0x1b, Space 0x20, Shift 0x10, F-keys) [EXE 0x838a20 PROVEN].
   - Left button: posted as 0x1080, then remapped into **two** events in this order: 0x330 "Mouse Left Button", then 0x300 "Abstract Confirm".
   - Right button: 0x1081 → 0x331, then 0x301 "Abstract Cancel" [EXE 0x56faa0, 0x56ffd0 PROVEN].
   - Event `type`: 0 = Begin (press), 1 = End (release). Type 2 appears only on touch-move mappings.
   - The wheel posts **End (1) only**. Mouse move is 0x310 type 0; mouse-leave is 0x310 type 1.
   - Key auto-repeat is dropped [EXE 0x9f1b72 PROVEN].
2. **PC has no keyboard choice selection.**
   - Dialog.imap maps only 0x330 End (mouse up), gamepad A/B/X/Y (0x200–0x203) and rollover on/off. No imap maps keys 1–4 [LOCAL imap dumps].
   - A choice is picked by **clicking the button `ui_dialog_mouseN`**. Its `Button - Command` is `"Dialog_ActivateChoice( N );"` [LOCAL json/scene/ui_dialog.scene.json].
3. **The engine tells Lua what was clicked through `event.agent`.**
   - Every mouse-button message picks the selectable agent under the cursor.
   - Every dispatch frame, the engine also picks at the cursor and synthesizes rollover events: 0x320 Begin for the new agent, 0x320 End for the old one. Mouse motion is not needed for this [EXE 0x9f1c70, 0x9f1d40, 0x574827–0x574997 PROVEN].
4. **Handler calls.**
   - Each matching mapping starts **its own ScriptThread, resumed at once**, with one plain event table `{code, type, x, y, controller, agent, agentName}`.
   - The return value is ignored, and there is no consumption.
   - A **nil global is re-resolved on every matching event**. This corrects REPORT-engine's "cached as nil and never re-resolved".
   - A handler that deactivates its own mapper ends that event's walk over the mappers: unlinking nulls `next` [EXE 0x5136a0, 0x51b2b0, 0x5749e3–0x5749f0, 0x65d4a0 PROVEN].
5. **Correction (blocked clicks): `PropertyHasGlobal` is recursive by default.**
   - It also returns true when set == parent [EXE 0x748af1/0x748b1c (flag defaults to 1), 0x428c6b PROVEN].
   - REPORT-boot ("direct parents only") was wrong, and our binding followed it. **Fixed in 4d-1's review pass.**
   - Effect before the fix [SIM]: `PropertyHasGlobal(ui_dialog_mouse1.mProps, "ui_button.prop")` was false, so Button.lua:77 never registered the dialog buttons and `SceneFind("ui_dialog").mButtons` was nil.
   - Many other agent-setup paths (Look, Mouth, DirectControl, CameraLens, …) also call it.
6. **Gaps in the slice for 4d-2.**
   - It carries no `.imap` data. `.imap` files are named only from Lua strings, so the closure walk misses them.
   - It lacks **`ui_reticle.scene`**. In the real game `Callback_OnGameSceneOpen` → `SceneAdd("ui_reticle", "Reticle_OnSceneAdd")` [LOCAL Reticle.lua:725–728] activates Reticle.imap, which is the free-walk mouse interaction.
   - It lacks the **pause-menu scene** that Esc opens (`UI_OnButtonMenu` → `Menu_Open`) [LOCAL UI.lua:320–332, Menu_Pause.lua:177–192].
7. **UI cameras are perspective; the engine has no orthographic camera.**
   - The Camera class has no ortho field: its members are mHFOV, mHFOVScale, mNearClip, mFarClip, DOF and FX. No "ortho" string exists anywhere in the exe [EXE strings 0xc36ef0–0xc36f14, INFERRED from absence].
   - `cam_ui_*` sits at z = 41 facing the origin with FOV 20 (FOV scale 1.0), so the projection shows exactly y ∈ ±5.398 and x ∈ ±9.596 (16:9) at z = 0. `ui_main_pinRight` sits at x = 9.596008, which confirms it.
   - Our WorldToScreen applies unchanged.
8. **Input needs window focus.**
   - The gate `[0xdd3d3f]` (BSS, starts at 0) is set by the window activate/deactivate virtuals.
   - While it is closed, the queue is dropped at dispatch and enqueue refuses new events [EXE 0x9f19f0/0x9f1a00/0x9f1a90/0x9f1ab0, 0x56f8b9, 0x5746d7 PROVEN].

## Q1. The .imap format

**Serialized classes** [LOCAL catalog: InputMapper version crc `bd665286`, EventMapping `fa3f4c4b`] [EXE MCD registration 0x575d60 PROVEN: member names stored at 0x575dbd/0x575e3b/0x575eae/0x575f1a; `mMappedEvents` referenced at 0x75b6ba]:

```
InputMapper               { mName: String, mMappedEvents: DCArray<InputMapper::EventMapping> }
InputMapper::EventMapping { mInputCode: int32 (flag 0x40), mEvent: int32 (flag 0x40),
                            mScriptFunction: String, mControllerIndexOverride: int32 }
```
- The 0x40 flag marks enum-as-int members (`InputMapper::EventType` is in the type list).
- PlatformInputMapper (`.pimap`, `{mPlatformInputCode, mInputCode}`) [EXE 0x574e70] exists, but no `.pimap` ships. The PC remap table is built in code instead (Q2).

**In memory** [EXE 0x5742a0, 0x570450 PROVEN]:
- InputMapper: +0x10/+0x14 handler-table tree and its count (`InputMapperAddHandler`; unused in S1); +0x38 active; +0x40 mapping count; +0x48 mapping array, stride 0x30; +0x4c resource handle.
- Mapping: +0 code; +4 type; +8 handler String; +0x24 cached Lua ref; +0x28 C++ callbacks; +0x2c controller override.

**Our reader.** `MetaTypeRegistry.s1` already parses `.imap`; `research/2026-10-12/sp4/ep101_json.dart` exported all 28 Ep101-mount imaps without error. The typed JSON looks like:
```json
{"$type":"InputMapper","mName":"Dialog.imap","mMappedEvents":[
  {"$type":"InputMapper::EventMapping","mInputCode":816,"mEvent":1,
   "mScriptFunction":"Dialog_OnMouseL","mControllerIndexOverride":-1}, …]}
```

**The Ep101 mount (28 imaps, winning copy).**

| Set | Imaps |
|---|---|
| PC_108_Proj | AppleTVTouchPad, Combat, Crafting, Credits, Death, Dialog, Input, MainMenuBackButton, Navigate, Peek, QuickTimeEvent, Reticle, ReticleController, Station, Struggle, UI, VirtualStick |
| Project | Archery, Button, Debug, DialogBox, Drag, Inventory, Subtitle, TriggerInput |
| PC_107_Menu | WidgetInputHandler |
| DebugMenu | DebugLoader |
| Minecraft101 | Wilderness |

- Patch-set copies differ from the Project copies (Input.imap is 1,696 bytes in PC_108 and 1,427 in Project), so resolve through the Ep101 mount, not the global catalog winner. In the global catalog, Combat's winner is Minecraft108, which is not mounted.

**Activated on the treehouse path** [SIM, `probe_imap_timeline.txt`; Lua sources in Q5]:

| From | Imaps |
|---|---|
| Boot | Input, TriggerInput, Button, WidgetInputHandler, then UI |
| Dialog lines | Subtitle (on/off with each subtitle sequence) |
| Each choice round | Dialog (on about 0.5 s after the choices appear, off at the pick) |
| Free walk (t ≈ 159.2 s) | Navigate, VirtualStick, Inventory |
| Real game only | Reticle and ReticleController, through ui_reticle.scene (headline 6) |

- Names are passed with or without `.imap` and in mixed case (`"Dialog"`, `"Button.imap"`, `"credits.imap"`). The engine resolves them as case-insensitive resource names (handle template 0x75b780; INFERRED from the symbol CRC). Key our maps by the lower-cased file name.

**Mappings of the treehouse maps** (code, type → handler; controller −1 everywhere):

| Map | Mappings |
|---|---|
| Input | 0x330/0, 0x331/0, 0x321/1, 0x322/1, 0x302/0 → `Input_OnMouseEvent`; 0x310/0 → `Input_OnMouseMove`; Up/Down/Left/Right, W/S/A/D, Q, E, Enter (all /0) → `Input_OnKeyboardEvent`; 0x200–0x20f, 0x400, 0x401 /0 → `Input_OnGamepadEvent`; 0x602–0x607 (touch) |
| TriggerInput | 0x402/0 → `Input_OnGamepadTrigger` |
| Button | 0x330/0 and 0x330/1 → `Button_OnMouseL` |
| WidgetInputHandler | 0x330/0 `…OnMouseLDown`, 0x330/1 `…OnMouseLUp`, 0x331/0/1, 0x320/0 `…OnRollOn`, 0x320/1 `…OnRollOff`, arrows/dpad/swipes, A/B/X/Y/L/R, 0x321/0 and 0x322/0 (wheel Begin: never posted on PC, so dead), LT/RT |
| UI | 0x330/0/1 → `UI_OnMouseL`; F1 0x70, F2 0x71, '.' 0xbe, Tab 0x09 (debug, tool-build only); **Esc 0x1b/0 → `UI_OnButtonMenu`**; Start 0x207 → same; **Space 0x20/0 → `UI_OnButtonPause`**; 0x92 / 0x601 Android back |
| Subtitle | **0x331/1 (right-button up) → `Subtitle_OnAdvance`**; 0x201/0 (B) → same |
| Dialog | **0x330/1 → `Dialog_OnMouseL`**; 0x200/0x201/0x202/0x203 /0 → `Dialog_OnButtonA/B/X/Y`; **0x320/0 → `Dialog_OnRollOn`; 0x320/1 → `Dialog_OnRollOff`** |
| Navigate | 0x330/0 → `Navigate_OnMouseL`; **Up/W 0x26/0x57, Down/S 0x28/0x53, Left/A 0x25/0x41, Right/D 0x27/0x44, each /0 and /1** → `Navigate_OnButtonUp/Down/Left/Right`; dpad the same; **Shift 0x10/0/1 → `Navigate_OnButtonRun`**; R 0x205 → same; **T 0x54/0/1 → `Navigate_OnButtonShowTokens`**; L 0x204 → same; touch 0x607; 0x400 → `…OnLeftStick`; 0x402 → `…OnTrigger` |
| VirtualStick | 0x330/0/1 → `VirtualStick_OnMouseL` (→ `VirtualStick_Activate/Deactivate`, VirtualStick.lua:179–188); touch 0x607 |
| Inventory | 0x321/1 and 0x322/1 → `Inventory_OnWheelUp/Down`; 0x20c/0x20d; 0x330/0 → `Inventory_OnMouseL` |
| Reticle (real game) | 0x321/1, 0x322/1 (no-ops), face buttons → `Reticle_OnButtonNorth/South/East/West`, triggers, **0x330/0 → `Reticle_OnMouseLDown`, 0x310/0 → `Reticle_OnMouseMove`**, touch |

**Proposed slice JSON.** Keep the typed-JSON mirror like every other record: `json/imap/<Name>.imap.json` written with `record(n, 'imap')`. The closure walk does not reach imaps, so add **all imaps of the mount** explicitly, as `_agents.amap` already is in `slice_job.dart` (28 small files). The session reads `root.mMappedEvents[]` into `{code, type, handler, controller}` keyed by lower-case `mName`; the mirror stays round-trippable for the editor.

## Q2. Codes

**OS → engine (the WndProc message map 0x9f2600)** [EXE PROVEN]. All messages call enqueue 0x56f820 with `(code, type, x, y, agent, controller = −1, targets = none)`.

| Message | Handler | Event posted |
|---|---|---|
| WM_KEYDOWN 0x100 | 0x9f1b50 | `VK→code(wParam)`, type 0, x = y = 0, no agent. **Skipped if lParam bit 30 is set (auto-repeat)** |
| WM_KEYUP 0x101 | 0x9f1be0 | `VK→code`, type 1 |
| WM_LBUTTONDOWN 0x201 | 0x9f1c70 | 0x1080, type 0. x, y = cursor-0 logical (0x5675a0). agent = pick at the cursor-0 pixel, selectable-only, no scene filter (0x654f10) |
| WM_LBUTTONUP 0x202 | 0x9f1d40 | 0x1080, type 1. x, y = current OS cursor / window size (0x654cc0). agent = pick there |
| WM_LBUTTONDBLCLK 0x203 | 0x9f1e50 | **0x304, type 1** (no 0x1080 press) |
| WM_RBUTTONDOWN/UP 0x204/0x205 | 0x9f2180 / 0x9f2290 | 0x1081, type 0 / 1, picked agent |
| WM_MBUTTONDOWN/UP 0x207/0x208 | 0x9f1f60 / 0x9f2070 | 0x302, type 0 / 1, picked agent (not remapped) |
| WM_MOUSEWHEEL 0x20a | 0x9f23a0 | 0x321 if HIWORD(wParam) < 0x7fff (up), else 0x322. **Type 1 only.** Picked agent |
| WM_MOUSEMOVE 0x200 | 0x9f24c0 | Only if the renderer reports the window active (vfunc +0x10): **0x310, type 0**, x, y = lParam pixel / window size (0x654a80). No agent. Then TrackMouseEvent(TME_LEAVE) |
| WM_MOUSELEAVE 0x2a3 | 0x9f25a0 | **0x310, type 1**, x = y = 0 |
| WM_INPUT 0xff | — | raw input, only in multi-cursor mode (below) |
| WM_ACTIVATE 6 | — | 0x654c60 |

- WM_SYSKEYDOWN and WM_CHAR are not handled, so Alt and F10 post nothing (INFERRED: absent from the map).
- Mouse handlers do nothing when `[0xdf8894]` (CursorEnableMultiple 0x766130) is set, which selects the raw-input multi-cursor path 0x5775c0 / 0x577cd0. S1 Lua never calls CursorEnableMultiple [LOCAL grep].
- The double-click row matters only if the window class has CS_DBLCLKS (INFERRED likely: the game handles 0x203). If so, a fast second click posts no 0x330 Begin, but its 0x330 End still arrives.

**VK → code 0x838a20** [EXE PROVEN] is the identity for VK 0x08–0xde, except: VK_LBUTTON 1 → 0x1080; VK_RBUTTON 2 → 0x1081; VK_MBUTTON 4 → 0x302; numpad * + − . / (0x6a–0x6f) → 0; unassigned VKs → 0; 0xdf (OEM_8) → 0xc0. The inverse 0x839090 is used only by `InputPCIsVKeyPressed`.

**Platform remap** (`[0xdd8cac]`, built by 0x56faa0; applied by enqueue when `code & 0x1000`) [EXE PROVEN]. Each platform code fans out to every entry with a matching code, in table order; each copy keeps the type, x, y, agent and controller:
- 0x1080 → 0x330, then 0x300; 0x1081 → 0x331, then 0x301;
- 0x1100 → 0x200, then 0x300; 0x1101 → 0x201, then 0x301;
- 0x1102 → 0x202; 0x1103 → 0x203; 0x1104 → 0x204; 0x1105 → 0x205;
- 0x1109 → 0x206; 0x1108 → 0x207; 0x1106 → 0x208; 0x1107 → 0x209; 0x110a → 0x20a; 0x110b → 0x20b;
- 0x110c → 0x20f; 0x110d → 0x20e; 0x110e → 0x20c; 0x110f → 0x20d.
- A second bitset of supported abstract codes backs `InputPlatformSupportsEvent` (REPORT-api-rest D1).
- **Gamepad:** DirectInput8 only (no XInput import). Buttons are posted as 0x1100 + n. The poll 0x576370 posts the sticks 0x400/0x401 and the trigger 0x402 with x, y; it can also drive a virtual cursor (0x310 from 0x576930) when 0x576130 is set (not traced).

**Code names** (`InputGetInputCodeName` table, 0x572dc0; full list in the scratch `codenames.tsv`):

| Range | Meaning |
|---|---|
| 0x08–0xde | keyboard, named like the VKs |
| 0x200–0x20b | "Button 0–11" (A, B, X, Y, L, R, Back, Start, LT, RT, L3, R3 by Assets.lua's constants) |
| 0x20c–0x20f | D-Pad Up, Down, Right, Left |
| 0x300 / 0x301 | Abstract Confirm / Cancel |
| 0x302 / 0x303 | Mouse Middle / X |
| 0x304 | Mouse Double Left |
| 0x310 | Mouse Move |
| 0x320 | Mouse Rollover |
| 0x321 / 0x322 | Wheel Up / Down |
| 0x330 / 0x331 | Mouse Left / Right |
| 0x400 / 0x401 / 0x402 | Left stick, Right stick, Trigger move |
| 0x500–0x519 | touch gestures |

- 0x600–0x607 have no name (touch and Apple TV). The Lua names some codes in Assets.lua:41–84 [LOCAL], including `kEventBegin = 0` and `kEventEnd = 1`.

**Event types.** 0 = Begin, 1 = End [LOCAL Assets.lua:83–84; `Input_IsBegin` is `event.type == 0`, Input.lua:155–157]. Type 2 appears only on 0x607 touch-move mappings. On PC: keys and buttons 0 and 1; wheel 1 only; move 0 (inside), 1 (leave); rollover 0 (on), 1 (off).

## Q3. Dispatch to Lua

**The queue.** `[0xdd8c9c]` holds the count and `[0xdd8ca4]` the array, stride 0x24. RawEvent: +0 code, +4 type, +8 x (float), +0xc y (float), +0x10 controller, +0x14 target list (count) / +0x1c (data), +0x20 agent (weak ref). Enqueue 0x56f820 sends platform codes through the remapper; otherwise the event is dropped unless `[0xdd3d3f]` is set, else appended. The WndProc runs during the message pump, before the frame, so its events are dispatched at the next frame's step 6 (INFERRED: pump placement not traced).

**Dispatch 0x5746a0** (frame step 6, only when dt > 0, so queued events wait out dt = 0 frames) [EXE PROVEN]:
1. Poll the pad (0x576370) and the multi-cursors (0x577cd0).
2. **Update each enabled cursor's position from the OS** (0x567650 → renderer vfunc +0x20 = GetCursorPos + ScreenToClient, 0x67ee00; stored + letterbox offset). This needs cursor flag +0xe ("enabled", `CursorEnable` 0x766840). `CursorHide` sets +0xd and does not stop it.
3. **If the input gate `[0xdd3d3f]` is 0:** free every queued event, set count 0 and return.
4. **Merge the pending mappers:** pop them FIFO and append each at the active tail. For each merged mapper, if a rollover agent `[0xdd8ca8]` is alive, post **0x320 type 0 for that agent, targeted at that mapper only**; x, y come from the cursor-0 pixel / window size.
5. **Rollover:** pick at the cursor-0 pixel (selectable-only, no scene filter; 0x654f10). If the hit A ≠ the current R: post 0x320 type 1 (roll-off) for R if alive, set R = A, post 0x320 type 0 (roll-on) for A. If there is no hit and R is alive: post 0x320 type 1 for R and clear R. This runs every dispatch, whether or not the mouse moved or the cursor is hidden.
6. **Event loop:** for each event in turn (the count is re-read after every event, so events posted by handlers run in the same pass), walk the active list head → tail (head `[0xdd8c84]`, next +4; `next` re-read after each call), running `HandleEvent` 0x5742a0 per mapper. If a handler deactivates the mapper being walked, its `next` is nulled (0x65d4a0), so **later mappers miss that event**.
7. Free all events and set the count to 0.

**`InputMapper::HandleEvent` 0x5742a0** [EXE PROVEN]:
1. Return if the mapper is inactive (+0x38).
2. If the event has a target list, return unless this mapper is on it (only merge-time rollovers carry one).
3. For each mapping in order where `mapping.code == event.code && mapping.type == event.type` (the controller is **not** compared):
   - If the event has an agent and the handler name contains `<AGENT>`, the agent name replaces it (no S1 imap uses it).
   - **Resolve** (handler-table count 0 and cached ref 0): 0x5136a0 does `rawget(globals, name)`. A non-function value logs to ScriptOutput (silent in retail). `luaL_ref` stores the value; **nil gives LUA_REFNIL, stored as 0**, so the name is re-resolved at the next matching event. A non-nil non-function is cached and then fails when called (INFERRED: silent).
   - If the ref is 0, skip the call.
   - `controller = mapping.override ≠ −1 ? override : event.controller`. WndProc events carry −1; `InputMapperQueueEvent` events carry 4.
   - **Call** 0x51b2b0 (L, ref, code, type, x, y, agent, controller): push the function and build `T = {}` with, in order, `code` (int), `type` (int), `x`, `y` (number), `controller` (int), `agent` (agent table or nil), `agentName` (name or "") [key strings from registry refs 0xd954a8…, 0x51c700–0x51c905]. Because `[0xd892a3]` = 1 in .data, `ScriptThread_start` 0x512ab0 starts **a new thread resumed immediately** with `(T)`; the main-state `lua_pcallk` branch is dead. A yield resumes in the same frame's thread walk.
   - Run the mapping's C++ callbacks (+0x28; none in S1).
   - **If the mapper is now inactive, stop.**
4. The return value is never read: **no consumption**. WidgetInputHandler.lua emulates consumption in Lua (`WidgetInputHandler_ConsumeEvent`, lines 69–76).

**Activation** as before (REPORT-api-engine D, REPORT-api-rest D1), re-checked [EXE 0x570450 PROVEN]: any state change unrefs every cached handler; on: unlink from active, stay put if already pending, else append to the pending tail; off: unlink from both lists; `InputMapperIsActive` is the +0x38 flag, so true while pending.

## Q4. The mouse and cursor

**Cursor position** [EXE PROVEN 0x567650, 0x67ee00, 0x67eed0]:
- The cursor's window pixel is resampled from the OS **once per frame at dispatch start**, so `CursorGetPos` during a frame returns the position at that frame's step 6.
- **Exception:** `CursorSetPos` / `CursorSetAtScreenCenter` (Cursor::SetPos 0x566ee0) store immediately and warp the OS cursor (ClientToScreen + SetCursorPos); the warp then produces a real WM_MOUSEMOVE (a 0x310 event).
- `CursorGetPos` = `(px − offX)/W_w` (REPORT-api-rest D0/D2), i.e. pixel / window size when the render size equals the window.
- `CursorHide` changes only rendering (+0xd); Lua wraps it with a refcount (Cursor.lua:33–35).
- **Event x, y** are window-normalized, origin top-left: from the lParam pixel (move), the cursor (button down) or the OS cursor at message time (button up / wheel).

**`CursorGetAgent`** (0x7674b0) uses the same pick: cursor-0 pixel, selectable-only, no scene filter. Button.lua:90 and :340 use it.

**Rollover.** When: Q3 step 5, per frame, plus the merge-time targeted roll-on. `event.agent` is the agent table and `agentName` its name. **`RolloverResetStatus`** (0x73f200) drops R **without** a roll-off (also clears per-cursor state, 0x567460), so the agent still under the cursor gets a fresh roll-on next dispatch; GameDialog relies on this right after enabling input [LOCAL GameDialog.lua:999–1001, 478–480; Navigate.lua:197; UI.lua:192; Input.lua:76]. Lua path: `Dialog_OnRollOn(event)` → `Buttons_OnRollOn(event, mScene)` → `event.agent:OnRollOn()` → `Select(true)`, which plays `Button - Chore Select` = `ui_dialog_mouseSelect.chore` [LOCAL GameDialog.lua:1135–1146; Button.lua:706–721, 611–628, 392–451; ui_dialog_mouse.prop].

**Clicking a dialog choice on PC** (keyboard and mouse, `Use Cursor` = true [SIM], so `mbCursorMode` is true and the buttons are `ui_dialog_mouse1..4`):
1. Mouse up posts 0x1080/1 with `agent` = the picked `ui_dialog_mouseN`; the remap turns it into 0x330/1, then 0x300/1.
2. In mapper order: `Button_OnMouseL` sets module `mbPressed = false` (Button.lua:752–754); `WidgetInputHandler_OnMouseLUp` scans widgets (none in-game [SIM]); `UI_OnMouseL` returns (`mScene` is nil off-touch, UI.lua:294–297); then **`Dialog_OnMouseL`**: the guard needs cursor selection with an agent, cursor mode and `eModeDialog` (GameDialog.lua:1097–1100); `Buttons_OnPress(event, mScene)` → `Buttons_GetSelected` returns `event.agent` if it is in `ui_dialog.mButtons` (Button.lua:636–655, 671–678) → `button:OnPress()` (566–595); `Buttons_OnRelease` → `button:OnRelease()` → `Execute()` → `DoString(mProps["Button - Command"])` (596–610, 529–541).
3. `"Dialog_ActivateChoice( N );"` → `Dialog_ActivateChoice` (GameDialog.lua:629–659) → `ActivateChoice` (218–350): `EnableInput(false)` deactivates Dialog.imap at once (ending the event's mapper walk, Q3); it kills the timer; `ThreadStart(DeactivateChoices)` runs the unpress/press/hide chores; it waits while the current subtitle belongs to this dialog and the choice is not `mbInterrupt` (341–345); then `DlgSelectChoice(mDialogID, choice["Choice ID"])` (347).
4. 0x300/1: Death.imap would take it; nothing active on this path maps it.

**What the pick needs for UI agents:** the agent visible and its scene shown (GameDialog: `SceneHide(mScene, false)` at 990; `AgentHide(choice, dlgChoice == nil, true)` at 415); `Game Selectable` true [SIM]; a Selectable box (`ui_dialog_mouse.prop` Extents ±2.75 × ±0.27 × 0 [LOCAL json/prop]); the camera of the agent's scene (the pick core calls Agent::GetCamera 0x4ec240 per candidate [EXE 0x81cc9a]; the per-scene ray and the priority rule 0x4941c0 stay open). For the button to act, it must be in `scene.mButtons`, which Button.lua's agent-setup callback does only if `PropertyHasGlobal(agent.mProps, "ui_button.prop")` (Button.lua:76–86) — hence headline 5. The dialog buttons inherit `ui_button.prop` two levels up: `ui_dialog_mouse1.prop` → `ui_dialog_mouse.prop` → `ui_button.prop`.

## Q5. The treehouse path concretely

**Timeline** [SIM, dt = 1/30; "pending" because the session never dispatched yet]:

| t (s) | Event | Maps |
|---|---|---|
| 0.03 | boot | Input, TriggerInput, Button, WidgetInputHandler |
| 0.10 | | + UI |
| 2.5 → 6.4 | each subtitle sequence | Subtitle on, then off (Subtitle.lua:133–142) |
| 18.13 | choices #1 | — |
| 18.67 | | + Dialog (`EnableInput(true)` after `ui_dialog_mouseShow`; GameDialog.lua:997–999) |
| 25.23 | default pick | − Dialog |
| 55.23–62.33, 73.13–80.23, 107.03–114.13, 131.30–138.40 | four more rounds (the treehouse dlog has five Choices rounds) | Dialog on/off as above |
| 159.24 | free walk | + Navigate, VirtualStick (Navigate.lua:194–212, `Navigate_EnableInput`) |
| 159.51 | | + Inventory |

Order in the real active list: Input, TriggerInput, Button, WidgetInputHandler, UI, then Subtitle and Dialog in whichever order they were last activated, then Navigate, VirtualStick, Inventory (plus Reticle/ReticleController in the game).

**What each input does** (handlers in that order):

| Input | During the dialog | At free walk |
|---|---|---|
| Keys 1–4 | nothing: no mapping | nothing |
| Mouse move | `Input_OnMouseMove`: switches to cursor mode only if not already in it (Input.lua:183–197). Rollover per frame highlights the button under the cursor | `Input_OnMouseMove`; the game also runs `Reticle_OnMouseMove`, and per frame `ReticleController` moves the reticle by the cursor delta and **re-centres the OS cursor** (`CursorSetAtScreenCenter`, ReticleController.lua:92–130, 138–139) |
| Left click | the choice path in Q4 | `Input_OnMouseEvent`, `Button_OnMouseL`, `WidgetInputHandler…`, `UI_OnMouseL`, `Navigate_OnMouseL` (stops pathing, Navigate.lua:305–310), `VirtualStick_OnMouseL` (VirtualStick.lua:179–188), `Inventory_OnMouseL`. Game only: `Reticle_OnMouseLDown`, which on PC acts only when the **reticle** is over a verb icon (Reticle.lua:924–941) |
| Right-button up | `Subtitle_OnAdvance`: `TextAdvancePage` if the pref "Enable Subtitle Advance" is set and the mode is `eModeCutscene` (Subtitle.lua:168–172) | same |
| Esc | `UI_OnButtonMenu` → `Menu_Open()`, the pause menu (UI.lua:320–332); needs the Menu_Pause scene, not in the slice | same |
| Space | `UI_OnButtonPause`: push/pop `eModePaused`, show/hide `ui_overlay_textPaused` (UI.lua:356–367) | same |
| WASD / arrows | `Input_OnKeyboardEvent`: `SetInputMode(true)`, a no-op in cursor mode; `WidgetInputHandler_OnKey*` on arrows (no widgets) | `Navigate_OnButtonUp/Down/Left/Right`: Begin sets the axis ±1, End sets it 0, then `DirectControl_SetDPadDirection(mDiscreteDir)` (Navigate.lua:311–338, 159–171). Releasing either key of a pair zeroes the axis even if the other is held |
| Shift | — | `Navigate_OnButtonRun`: Begin runs, End walks (339–350) |
| T | — | `Navigate_OnButtonShowTokens` (351–362) |
| E, Q, Enter | `Input_OnKeyboardEvent` only | same. **No "use" key on PC**: interaction is the reticle (hover, then left-click a verb icon; game only, needs ui_reticle) |
| Gamepad A/B/X/Y | `Dialog_OnButtonA..Y` → `Dialog_ActivateChoice(1..4)`; `Input_OnGamepadEvent` also switches to controller mode, which swaps the dialog UI (`OnSetInputMode` → `SwitchDialogUI`, GameDialog.lua:447–492) | |

**Choice pick, hop by hop** (mouse): WndProc 0x9f1d40 → enqueue 0x56f820 → remap 0x56ffd0 → dispatch 0x5746a0 → HandleEvent 0x5742a0 → thread 0x51b2b0 → `Dialog_OnMouseL` (GameDialog.lua:1097) → `Buttons_OnPress` (Button.lua:671) → `button:OnPress` (566) → `Buttons_OnRelease` (Button.lua:679) → `button:OnRelease` (596) → `button:Execute` (529) → `DoString("Dialog_ActivateChoice( N );")` → `Dialog_ActivateChoice` (GameDialog.lua:629) → `ActivateChoice` (218) → `DlgSelectChoice` (347).

`N` indexes `mMappedChoices`: with 4 visible choices the default `"..."` stays at slot 4 (`SetChoices`, GameDialog.lua:369–420); with 2 choices in cursor mode they move to slots 2 and 3 (382). The default/timeout path is `Timer` → `Dialog_ActivateDefaultChoice(false, true)` (1010–1047, 679–684).

## Q6. UI scene cameras

- **The exe has no orthographic camera.** The Camera members are `mpAgent, mHFOV, mHFOVScale, mNearClip, mFarClip` plus DOF and FX [EXE strings 0xc36d60–0xc36f1c]. The only projection is Camera::WorldToScreen 0x5f8430 / WorldToLogical 0x5f87a0 / inverse 0x5f8b20 (REPORT-api-rest D0 item 2). "Orthographic" never appears in the exe (INFERRED from absence).
- **`cam_ui.prop`** [LOCAL json/prop/cam_ui.prop.json]: `Field of View` = 20; `Camera Push` = true; `Camera - Non-TV Field Of View Scale` = 1.0 (key a8c4435f619feb05); parent `module_camera.prop` (`Aspect Ratio` 0). `UICamera.lua:13–23` copies the Non-TV scale into `Field of View Scale` at agent setup (PC is not TV).
- **Placement.** `cam_ui_dialog` and `cam_ui_subtitle` sit at (0, 0, 41), rotated 180° about Y [LOCAL json/scene]. With `f = (H/2)/tan(0.5·20·0.75°)` the visible half-height at z = 0 is 41·tan 7.5° = **5.398**; at 16:9 the half-width is **9.596** (`ui_main_pinRight` x = 9.596008, UI.lua:54). So a UI point (x, y, 0) maps to `sx = 0.5 + x/19.19`, `sy = 0.5 − y/10.80`. Example: `ui_dialog_mouse1` at y = −3.183 + 0.55 = −2.633 before `SetParentPosition` → sy ≈ 0.744; its box ±2.75 → sx 0.357–0.643. `ui_subtitle_text` y = −5.4 → bottom edge.
- Our perspective WorldToScreen is right for UI scenes too; use each agent's own scene camera, also for picking.
- **`SetParentPosition`** moves `ui_dialog_parent` at run time (`AgentRestore` first; −`AgentGetSelectionSize("ui_dialog_timerBar","y")` without an exchange timer; + the subtitle height when subtitles are on) [LOCAL GameDialog.lua:137–148], so positions must come from the session, not the scene file.

## Q7. What the overlay can read

**Choice texts and layout.**
- At `Dialog_OnChoicesAvailable`, `SetupButtons` binds `mChoices[i] = AgentFind("ui_dialog_mouse"..i)` in cursor mode (GameDialog.lua:421–446).
- `SetChoices` writes each choice's text to **`choice.mProps["Text String"]`** (`kText`, Constants.lua:12) and hides empty slots with `AgentHide(choice, dlgChoice == nil, true)` (GameDialog.lua:402–419). The text is `Choice Display Text`, else `"..."` for the default, else the First Line (`GetChoiceText`, 351–368).
- [SIM] at t = 19.5: slots 1–4 = "Huh?", "Chicken-sized zombies.", "Zombie-sized chickens.", "..."; all visible; Game Selectable true.
- The UI is shown when `ui_dialog` is unhidden (`SceneHide(mScene, false)`, 990) and gone at `SceneHide(mScene, true)` (315); input is live while Dialog.imap is active.
- The overlay can draw one widget per visible `ui_dialog_mouseN` with its "Text String", placed at the agent's screen box (Q6), highlighted from `button.mbSelected` or the rollover agent we keep. A click is fed back as an engine-level 0x330 event whose agent is that button — never a direct `Dialog_ActivateChoice` call, which would skip the press chores and the Button state.

**Timer bar.** When the Choices node has a timer (`Choices - Timer`, 1088–1091) or the exchange's idle controller has time left (1002–1004), `mTimerLength` is set; then `ui_dialog_timerShow` plays (1049), a thread plays **`ui_dialog_timer`** (chore length 15.5 s) with `ControllerSetTimeScale(choreLength / mTimerLength)` (1010–1017), and when it ends it picks the default (1033–1047). The chore animates `ui_dialog_timerBar` "Render Diffuse Color" green → yellow → red and `ui_dialog_timerMask1/2` "Render Axis Scale" over the bar [LOCAL json/chore/ui_dialog_timer.chore.json]. The overlay can show `1 − time/length` of the controller playing `ui_dialog_timer.chore`; it ends with `ui_dialog_timerHide` (269) or a kill at the pick (230–241).

**Subtitle.** Agent `ui_subtitle_text` in `ui_subtitle`. `Subtitle_OnCreate` sets **"Text String"** = `SubtitleGetText(id)` and **"Text Color"** = the speaker's `Speaker - Subtitle Color` (or white), and unhides it if subtitles are enabled; `Subtitle_OnDestroy` hides it [LOCAL Subtitle.lua:143–167]. The session already models subtitles (`lib/src/subtitles.dart`); the overlay can read the agent's "Text String" + `Runtime: Visible`, or the session's current `Subtitle`.

## Implementation checklist (Dart)

**Slice (tools/mcsm)**
- [ ] Export every `.imap` of the episode mount as `json/imap/<Name>.imap.json` (typed mirror).
- [ ] Add `ui_reticle.scene` (with its props and chores) for free-walk interaction; add the pause-menu scene if Esc is in scope, else rule Esc out.
- [ ] Lua-named `.anm` files (e.g. `ui_action_arrowCurved.anm`, which QuickTimeEvent_UI plays every frame until it loads).

**Input maps (`mcsm_game/input.dart`)**
- [ ] Load mappings from the slice, keyed by lower-cased name with `.imap`; keep the pending → tail merge and SetActive's unref.

**Event queue and dispatch**
- [ ] The queue holds `{code, type, x, y, controller, agent, targets}`; gate on window focus; apply the platform remap (0x1080 → 0x330 + 0x300, 0x1081 → 0x331 + 0x301; the pad table if pads are in scope).
- [ ] Dispatch at frame step 6, only when dt > 0: cursor resample; gate (drop everything if closed); merge pending with a targeted 0x320/0 for the live rollover agent; rollover pick (0x320/1 old, 0x320/0 new; 0x320/1 when nothing is hit); the event loop (count re-read per event, head → tail, `next` read after each call, a self-deactivated mapper ends the walk).

**HandleEvent**
- [ ] Skip inactive mappers; apply the target filter; match on code + type; resolve with rawget (nil stays unresolved and is retried); `controller` = override ≠ −1 ? override : event controller; table keys in the order `code, type, x, y, controller, agent, agentName`; a new ScriptThread resumed now; ignore the result; stop the mapping loop if the mapper went inactive.

**Player → events**
- [ ] Key down without repeat `(VK, 0)`, key up `(VK, 1)`, x = y = 0, no agent, controller −1. Flutter logical keys → Windows VKs: letters and digits ASCII uppercase; arrows 0x25–0x28; Enter 0x0d; Esc 0x1b; Space 0x20; Shift 0x10 (not 0xa0/0xa1); Tab 0x09; F1–F12 0x70–0x7b; '.' 0xbe.
- [ ] Left button `(0x1080, 0/1)` with x, y normalized to the window and agent = `pick(cursor, selectableOnly: true, scene: any)`; right 0x1081; middle 0x302; wheel 0x321 (up) / 0x322 (down), **type 1 only**, with the picked agent; move `(0x310, 0)` with x, y and no agent; leave `(0x310, 1)`; double click `(0x304, 1)` replacing the second press if we emulate CS_DBLCLKS.

**Cursor bindings**
- [ ] `CursorGetPos` / `CursorGetAgent` / `CursorSetPos` / `CursorSetAtScreenCenter` over a session cursor (pixel + render size), resampled from the host at dispatch start; setters move the virtual cursor now. Free walk needs relative mouse motion (pointer lock or a virtual cursor), because the reticle re-centres each frame.
- [ ] `RolloverResetStatus` clears the rollover agent with no event; `CursorHide` affects visibility only.

**Pick**
- [ ] Per agent, its scene's camera; box = Selectable Extents; respect hidden agents and scenes; the higher "Scene Render Priority" wins overlaps (INFERRED; 0x4941c0 open).

**Overlay (player)**
- [ ] Choices from `ui_dialog_mouseN` ("Text String", visible, screen box); the timer from the `ui_dialog_timer.chore` controller's time/length; the subtitle from `ui_subtitle_text` or the session subtitle; "Paused" from `ui_overlay_textPaused` visibility. Feed clicks as engine events, never as direct Lua calls.

## Open

1. **Pick internals** 0x81cc30: ray per scene camera, box vs mesh, the scene-priority rule 0x4941c0 (carried from REPORT-api-rest group 4 item 1). Matters only when UI boxes overlap 3D selectables.
2. **CS_DBLCLKS** on the game window class (the ATL class-info style was not read; INFERRED from the 0x203 handler).
3. **Message-pump placement** relative to the frame (0x655f90); INFERRED before the frame.
4. **Default of cursor flag +0xe** (enabled), which gates the per-frame resample; INFERRED true (no S1 Lua calls `CursorEnable`; the cursor constructor was not read).
5. **The free-walk reticle on PC:** hover, verb icons and click through ReticleUpdate / ReticleSelection / ReticleVerbs; only the input entry points are traced (Reticle.lua:924–989, ReticleController.lua:92–146). Needs ui_reticle in the slice.
6. **Pad path** 0x576370 (axis scaling, dead zones, the joystick-driven virtual cursor 0x576130); not traced.
7. **`AgentIsParentProperty`** (GameDialog.lua:316, UICamera.lua:19): its default recursion was not re-checked against our binding.
8. **Esc / pause menu:** whether 4d-2 carries the Menu_Pause scene, or rules Esc out.

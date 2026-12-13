# Engine API: input

How S1's exe turns the mouse, keyboard and game pad into input codes, queues them and dispatches them to the game's Lua through input maps, and how it draws the cursor.
Dispatch is step 6 of the frame (see [frame](frame.md) "The frame").

## Input maps [EXE 0x5746a0, 0x5742a0, 0x56f820]

- Maps (`.imap`, InputMapper `{mName, mMappedEvents[]}`, each EventMapping `{mInputCode, mEvent, mScriptFunction, mControllerIndexOverride}`) are resolved case-insensitively, with or without `.imap`.
- Activation appends the map to a pending list, and `InputMapperIsActive` is true at once.
- `InputMapperActivate(m, false)` deactivates; `InputMapperDeactivateAll` leaves pending maps alone.
- Every activation change drops the map's cached handlers.
- `InputMapperQueueEvent(code, type [, agent [, n]])` queues the event only for 1 ≤ code ≤ 0x402, at cursor 0's position, with controller 4. [EXE 0x75a640]
- `InputMapperClear` destroys every mapping of the map and leaves its active state unchanged. [EXE 0x759bd0]
- `InputPCIsVKeyPressed(vk)` answers the host's key state for that Windows VK. [EXE 0x759040]
- The pending maps join the active list's tail when the dispatch merges them. [EXE 0x57475e]

### Across a Lua reset [EXE 0x518130, 0x7593a0, 0x5700b0, 0x570450]

- ScriptManager_Shutdown runs `DoString("InputMapperDeactivateAll()")` (the string at 0xc3d220). [EXE 0x518130, 0xc3d220]
- That binding (0x7593a0) calls `SetActive(false)` on the active list's head until the list is empty, leaving pending maps untouched. [EXE 0x7593a0]
- Then 0x5700b0 walks the active list (now empty) and the pending list (`[0xdd8c90]`, next at +4), and only unrefs and clears each map's handler-table set (+0xc, from `InputMapperAddHandler`, which no S1 script calls). [EXE 0x5700b0, 0xdd8c90]
- So a map still pending at a reset stays pending, `InputMapperIsActive` stays true, and it merges at the first dispatch after the reset.
  Its cached handler refs (+0x24 per mapping) are 0, because activation cleared them and only active maps are dispatched, so its handler names resolve in the new Lua state.
- Only engine shutdown (0x5705e0, called from 0x4089b2) turns off the pending list too. [EXE 0x5705e0, 0x4089b2]

## Input codes [EXE]

- Keys are their Windows VK codes; auto-repeat is dropped. [EXE 0x838a20]
- The WndProc (0x9f1b50) queues them through the enqueue 0x56f820 (cdecl: code, type, x, y, agent*, controller −1, targets); the last argument is a by-value one-dword target list the callee destroys (0 = none). [EXE 0x9f1b50, 0x56f820]
- `InputMapperQueueEvent` (0x75a640: code, type, agent) queues at cursor 0 with controller 4, where the window's path gives −1. [EXE 0x75a640]
- The left mouse button posts platform code 0x1080 and the right 0x1081, which the enqueue remap fans out to 0x330 then 0x300 (0x331 then 0x301).
- The middle button posts 0x302.
- The wheel posts 0x321 up and 0x322 down, with type 1 only; WM_MOUSEWHEEL posts one per notch.
- A mouse move posts 0x310 type 0, and the mouse leaving posts 0x310 type 1; rollover is 0x320.
- Types: 0 = Begin, 1 = End.
- Mouse buttons and the wheel carry the selectable agent under the cursor.
- The enqueue's platform remap passes every code of 0x1000 and up through its table, posting each target code in order; the targets form a bitset that `InputPlatformSupportsEvent` reads. [EXE 0x56ffd0, 0x56faa0, 0x56f6a0]
- The OS mouse buttons map to platform codes VK_LBUTTON 1 → 0x1080, VK_RBUTTON 2 → 0x1081, VK_MBUTTON 4 → 0x302; `InputPCIsVKeyPressed` reads the VKs. [EXE 0x838a20]
- The window procedure drops a key's auto-repeat messages. [EXE 0x9f1b72]

## The gate [EXE]

- The gate `[0xdd3d3f]` follows the window's focus: while it is closed nothing is queued and dispatch drops the queue. [EXE 0xdd3d3f]

## Dispatch [EXE]

- Dispatch runs at frame step 6, only when dt > 0.
- It first resamples the cursor, then checks the gate.
- It merges the pending maps at the active tail, with a roll-on targeted at each merged map for a live rollover agent.
- It does the rollover pick at the cursor every frame: a roll-off for the old agent and a roll-on for the new, or a roll-off when nothing is hit.
- Then it walks each queued event head → tail over the active maps, re-reading the count so that events posted by handlers run in the same pass.
  It reads `next` after each map, and a map deactivated during its own walk ends that event's walk.
- The queued events wait in a RawEvent array. [EXE 0xdd8ca4]
- Deactivating a map nulls its `next`, which is how a map deactivated during its own walk ends that event's walk. [EXE 0x65d4a0]

### HandleEvent [EXE]

- Each mapping matching code and type (not the controller), in order, resolves its handler with `rawget(globals, name)`.
  A nil global is looked up again at the next match; it is not cached as nil.
- The handler starts as a new ScriptThread resumed at once with `{code, type, x, y, controller, agent, agentName}`.
  The controller is the mapping's override when it is not −1, else the event's: −1 from the OS, 4 from `InputMapperQueueEvent`.
- The return value is ignored, so a handler never consumes an event.
- The loop stops if the map went inactive.

## Cursor [EXE 0x472bf0]

- The cursor is an engine overlay, not a scene agent.
- `CursorSet(name)` points cursor 0 at `<name>.prop` (cursor_default or Cursor_Highlight, whose parents are cursor.prop → module_cursor.prop).
- The quad is "Cursor Size"² window (device) pixels with its top-left at (mouse x + "Cursor Offset X", mouse y − "Cursor Offset Y"). [EXE 0x472bf0]
  cursor.prop has −16, +16 and 32, so the quad is centred on the mouse. [LOCAL cursor.prop]
- It is drawn with texture "Cursor Texture" (51c25e409538692a), tinted by "Cursor Color", alpha blended, without depth, after every scene, and is not scaled by resolution or letterbox.
- In the oracle's 1024 × 768 window, whose 16:9 picture has bars 96 pixels high, the cursor's cross covers the 28
  pixels from the mouse − 14 to the mouse + 13 in both directions, white with cursor_default and pale yellow
  (255, 255, 153) with cursor_highlight, which the first frame over a choice button already shows.
  [ORACLE ep101 adv_forestTreehouse first choice; `$MCSM_DATA/evidence/exechk/oracle/cursor.log`]
- `CursorHide` stops only the drawing.
- S1's Lua sets cursor_default at boot. [LOCAL]
- `CursorGetPos` is cursor 0, resampled at dispatch, as a fraction of the whole window, bars included.
  `CursorSetPos(Vector(0.25, 0.30, 0))` in that window puts the mouse at window pixel (256, 230), 134 rows into the
  picture, where the cross is drawn and the rollover picks; `CursorGetPos` then reads (0.25, 230/768).
  [ORACLE ep101 adv_forestTreehouse first choice]
  Without bars the window and the render area are the same.
- `CursorSetPos` and `CursorSetAtScreenCenter` set it at once and warp the pointer.
- `CursorGetAgent` is the selectable pick under the cursor.
- `RolloverResetStatus` drops the rollover agent without a roll-off.
- `ScreenToViewport` truncates to render pixels.
- `Cursor::SetPos` stores the position at once, so `CursorGetPos` sees it in the same call. [EXE 0x566ee0]
- `CursorSetAtScreenCenter` sets (trunc(w·0.5), trunc(h·0.5)) of the render rect. [EXE 0x766450]
- `CursorGetAgent` (0x7674b0) is selectable-only; `RolloverResetStatus` is bound at 0x73f200; `ScreenToViewport` at 0x74f7c0. [EXE 0x7674b0, 0x73f200, 0x74f7c0]
- The rollover agent is the global `[0xdd8ca8]`. [EXE 0xdd8ca8]
- `ScreenToViewport` is the identity when the screen has no bars. [EXE 0x74f7c0]

## Choices on PC [LOCAL GameDialog.lua, ui_dialog.scene]

- On PC choices are clicked: no map binds keys 1–4.
- `ui_dialog_mouseN`'s `Button - Command` (`Dialog_ActivateChoice( N );`) runs through `DoString` on the button's release.
- `ActivateChoice` yields before it calls `DlgSelectChoice`, and it waits while the current subtitle belongs to the running dialog (GameDialog.lua:341–345); see [dialog](dialog.md) "The dialog instance of a line".

## Game pads [EXE 0x576370, 0x5761b0, 0x576f20, 0x759470]

What the engine does with a pad; how a host reads the pad is outside the exe.

### The device [EXE 0x577300, 0x576f20]

- The exe uses DirectInput 8 only and enumerates devices once at boot; there is no hot-plug.
- It takes the first game controller whose product name has "XBOX 360 For Windows" or "XUSB Gamepad" (Xbox), or that is a gamepad-type device (or "Logitech").
- `[0xdf8fa2]` is found, `[0xdf8fa0]` Xbox, and `[0xdf8fa1]` the Logitech button order. [EXE 0xdf8fa2, 0xdf8fa0, 0xdf8fa1]
  The enumeration sets them at 0x577264–0x577271. [EXE 0x577264–0x577271]
- The poll reads the device pointer `[0xdf8f9c]` and returns at once while it is null, as with no pad; of the device it calls only `Acquire` (vtable +0x1c), `GetDeviceState` (+0x24, 0x110 bytes) and `Poll` (+0x64). [EXE 0xdf8f9c, 0x57639e]
- The PC build ships only Xbox button art. [LOCAL]

### The poll [EXE 0x576370]

- The poll runs first in the input dispatch (frame step 6, dt > 0), before the cursor resample and the gate.
  A closed gate drops what it posts, but its last values still move on.
- It reads a DIJOYSTATE2 with axes 0–65535.
- Axis value = `((raw >> 8) · f32(1/255) − 0.5) · 2` in float32 (the trigger `· −2`).
- The dead zone is per axis, not radial: `v > dz → (v − dz)/(1 − dz)`, `v < −dz → (v + dz)/(1 − dz)`, else 0.
  dz = 9000/32767 (`[0xd9917c]`, `[0xd99180]`, data). [EXE 0xd9917c, 0xd99180]
  Their setter 0x576140 has no caller. [EXE 0x576140]
- The trigger code 0x402 comes first: both triggers share lZ (left trigger up), x = the −2-scaled value (left trigger −1, right +1, rest +0.003922), y = 0.
  It is posted when it changed; the last value starts at 0, so the first poll posts the rest value.
  Input.lua's `Input_OnGamepadTrigger` turns |x| > 0.75 into 520/521 with `InputMapperQueueEvent` (controller 4). [LOCAL Input.lua]
- With the joystick enabled (`[0xd99178]`, initially 1), the sticks post 0x400 (lX, −lY) and 0x401 (lRx, −lRy) after the dead zone, type 0, no agent, each when either axis changed. [EXE 0xd99178]
  y is negated with a sign flip, so a centred y is −0.
- With the joystick disabled (`InputEnableJoystick(false)`), the left stick moves a cursor of its own instead and posts 0x310 in pixels.
  That cursor starts at 640, 480, adds value · 8 per poll, and is clamped to `InputSetCursorLimits` (default 0–1280 × 0–960).
  No S1 script disables the joystick. [LOCAL]
- The poll keeps its previous values in statics: the buttons at `[0xdf8eb8 + n]`, the hat at `[0xdf8ea8]` (0 in the BSS), the trigger at `[0xdf8fb4]` and the stick axes at `[0xdf8fa4]`–`[0xdf8fb0]`. [EXE 0xdf8eb8, 0xdf8ea8, 0xdf8fb4, 0xdf8fa4, 0xdf8fb0]
- The disabled joystick's cursor is at `[0xd99170]`, `[0xd99174]`, and the position it last posted at `[0xdf8fc0]`, `[0xdf8fc4]`; the poll's statics span 0xdf8ea8–0xdf8fc4 and the joystick settings 0xd99170–0xd9918c. [EXE 0xd99170, 0xd99174, 0xdf8fc0, 0xdf8fc4, 0xd9918c]
- An axis is read with the float32 constant 1/255 `[0xc64e60]`, and the dead zone applied per axis. [EXE 0x5764bc, 0xc64e60, 0x5765c8]

### Buttons [EXE 0x5761b0]

- Each button change posts platform code 0x1100 + n through the remap, type 0 pressed and 1 released, with x, y = cursor 0 and agent = the selectable pick there.
- Xbox order: 0 A 0x1100 (→ 0x200 + 0x300 Confirm), 1 B 0x1101 (→ 0x201 + 0x301 Cancel), 2 X, 3 Y, 4 LB, 5 RB, 6 Back 0x1109 (→ 0x206), 7 Start 0x1108 (→ 0x207), 8 and 9 the stick presses 0x110a and 0x110b.
- LT and RT post as buttons (0x1106/0x1107 → 0x208/0x209) only from buttons 64 and 65, which an Xbox pad never has.
- A pressed twice within 0.35 s (`[0xdd3cf8]` total time against `[0xd9918c]`) makes the second press post 0x304 "mouse double left" type 1 instead of A. [EXE 0xdd3cf8, 0xd9918c]
  Nothing maps 0x304, and the time resets, so mashing A faster than 0.35 s apart counts every other press.
- The hat reports as four d-pad buttons, checked in this order like buttons:
  up {0, 4500, 31500} 0x110e → 0x20c; down {18000, 13500, 22500} 0x110f → 0x20d; right {9000, 4500, 13500} 0x110d → 0x20e; left {27000, 22500, 31500} 0x110c → 0x20f.
  The last hat value starts at 0 (up), so the first poll releases up.
- The buttons are walked in the XUSB order, then the hat's four directions. [EXE 0x576a36, 0x576b14]
- The double-press test is a `comiss` of the time since the last A against 0.35 `[0xc414d8]`. [EXE 0x57621e, 0xc414d8]

### What the Lua sees from a pad

- Input.lua sees 402 0.003922 when a pad attaches. [ORACLE harness pad]
- A, then A 0.067 s later (dropped), then A again (counted). [ORACLE harness pad]
- 400 (1, 1) at full deflection and (0, −0) centred. [ORACLE harness pad]
- lX 50000 / lY 20000 gives (0.351211, 0.156574), and lRy 16383 gives 0.318772. [ORACLE harness pad]
- LT gives −1 then 520 (controller 4), and RT +1 then 521. [ORACLE harness pad]
- Hat 4500 gives 20c and 20e. [ORACLE harness pad]

### Bindings [EXE 0x759210, 0x5a6560, 0x759010, 0x576010]

- `InputHasJoystick` (0x759210 → 0x5a6560) is found; `IsJoystickXbox` (0x759010 → 0x576010) is found and Xbox.
- `InputSupportsJoystick` is true; `InputEnableJoystick(b)` and `InputIsJoystickEnabled` set and read the flag.
- `InputSetJoystickDeadzone` and `InputSetVibration` read their arguments and do nothing, so the PC game never rumbles.
- `InputSetCursorLimits` clamps each argument to 0–1 and scales it by a size 0x47f7f0 returns. [EXE 0x47f7f0]
  That size is the render size. [INF]
- With no pad, HasJoystick, IsJoystickXbox, SupportsJoystick and IsJoystickEnabled give `false false true true`. [ORACLE harness]
- With a stand-in pad, HasJoystick and IsJoystickXbox give `true true`. [ORACLE harness pad]
- `InputSupportsJoystick` is bound at 0x759250; `InputEnableJoystick(b)` (0x6fa190 → 0x576120) switches the poll's left stick between posting 0x400 (on) and moving its own cursor (off), returning nothing; `InputIsJoystickEnabled` (0x6fa1d0 → 0x576130) reads the flag. [EXE 0x759250, 0x6fa190, 0x576120, 0x6fa1d0, 0x576130]
- `InputSetJoystickDeadzone` (0x6fa200) and `InputSetVibration` (0x759120) leave the dead zones at the data's 9000/32767. [EXE 0x6fa200, 0x759120]
- `InputSetCursorLimits(minX, minY, maxX, maxY)` sets the disabled joystick's cursor limits. [EXE 0x6fa6e0, 0x5760e0]

### InputPlatformSupportsEvent [EXE 0x759470]

- `InputPlatformSupportsEvent(c)` supports a remap target (0x200–0x20f, 0x300, 0x301, 0x330, 0x331), but the pad's 0x200–0x20f only with a pad found; touch 0x500–0x519 never.
- Anything else is supported only for 0x400–0x402 with a pad, and for 0x310.
- So `Input_HasLeftStick()` means a pad was found.
- With no pad it answers 1024 false, 512 false, 0x310 true, 0x300 true, 65 false. [ORACLE harness]
- Minecraft2.exe asks the platform about each pad code as well (vtable +0x158 of `Platform_PC`): 0x208 and 0x209, the
  triggers as buttons, are supported only when the enumeration took a pad by the name "Logitech", and every other pad
  code with any pad found. [EXE2 0x1404bcf90, 0x14029fa60, 0x14029fced]
  An Xbox pad's triggers therefore stay on the shared lZ axis (0x402), and S2's Input.lua activates its TriggerInput map,
  which turns that axis into 520 and 521 [LOCAL S2 Input.lua Init, TriggerInput.imap].
  S1's Input.lua activates TriggerInput on every PC without asking. [LOCAL S1 Input.lua]

### Pad mode [LOCAL Input.lua, GameDialog.lua, Struggle.lua]

- Pad mode belongs to the Lua: Input.lua's `Input_OnGamepadEvent` (0x200–0x20f, 0x400, 0x401 Begin) sets "Use Cursor" false, which hides the cursor through `Callback_OnSetInputMode`.
- Mouse buttons, the wheel, a mouse move over 0.001 or the mapped keys set it back.
- The prefs keep "Use Cursor", so a game quit in pad mode starts in pad mode.
- In pad mode GameDialog shows the controller layout (A/B/X/Y = choices 1–4), struggles show the face-button finishing move (random B, X or Y), QTEs show the `ui_action_promptFacebutton*` meshes, and texts show the pad lines (`<ui_notification_faceButton*.d3dtx>`).
  All of it is the game's data.
- Pressing A every 0.4 s through a stand-in pad, the struggles show the green A glyph and play `ui_struggle_mashFinishB`/`X`/`Y`, the QTEs show `ui_action_promptShowFacebuttonLeft` (a blue X), and the game stays in pad mode. [ORACLE ep101 Treehouse Montage]
- A struggle keeps the prompt it started with: Struggle.lua's `Display` picks `ui_struggle_mashShow` (the prop's A mesh), `…ShowKeyboard` (its chore keys "D3D Mesh" to `ui_action_promptKeyboardQ`) or `…ShowTouch`, and the matching progress fill, once, by `Input_UseCursor()` when the struggle starts. [LOCAL Struggle.lua]
  Nothing listens for a mode change, so a struggle begun in cursor mode shows Q to its end however the pad is pressed. [ORACLE ep101 Treehouse Montage]
  The next struggle, begun in pad mode, shows the green A again: the keyboard chore's "D3D Mesh" is gone and the prop's mesh is back. [ORACLE ep101 Treehouse Montage]
- In cursor mode the press that switches GameDialog to its controller layout picks nothing: the switch turns the Dialog map off while `ui_dialog_controller4Small` and `ui_dialog_transitionMouseController` play (0.5 s). [ORACLE ep101 adv_forestTreehouse first choice]
  The next A picks choice 1 ("Huh?": three `ui_dialog_controllerUnpress`, one `ui_dialog_controllerPress`). [ORACLE ep101 adv_forestTreehouse first choice]
- The controller layout puts A bottom (choice 1), B right, X left and Y top (the default "..."), with the timer bar under them. [ORACLE ep101 adv_forestTreehouse first choice]

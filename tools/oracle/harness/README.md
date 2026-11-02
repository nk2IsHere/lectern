# The exe harness

Reads and controls the real S1 GameApp.exe in the Windows VM by script: Lua on the game's main thread, state, pause/step at a fixed dt, the game's own frames, input, an event stream. No clicks at screen coordinates, no desktop screenshots, no debugger.

Design: `docs/superpowers/specs/2026-10-23-exe-harness-design.md`. Oracle overview: `docs/areas/oracle.md`.

## Pieces

- `native/` — a Rust `cdylib` built as **`d3d9.dll`**, placed next to the VM copy's `GameApp.exe` (`C:\mcsm\oracle\s1`). The game loads it instead of the system d3d9 (which it forwards to) and creates its D3D9Ex device through it. Inside the game it hooks:
  - the message pump (runs commands between frames) and the frame (pause/step);
  - `CreateDevice(Ex)`, `BeginScene`, `Present(Ex)` by vtable (frames from the back buffer, on the game's render thread);
  - `Agent::SetVisible`, `Chore::Play`, `PlaybackController::Stop` / `Kill`, the FMOD `getEventByID` call, the FMOD event thunks and `StopChannel` (events).
  It listens on `127.0.0.1:7878` inside the VM and writes `C:\mcsm\oracle\harness\harness.log`.
- `native/src/harness.lua` — the helper library loaded into the game's Lua (JSON, state, dialog, choices, debug menu, Lua-side events). Most new reads are a new `H.<name>` function here.
- `exes/<exe>-<TimeDateStamp>-<SizeOfImage>.json` — the per-exe data files: every address the harness hooks, calls or reads, and the bytes expected at the hook sites, by name (see "Exe data files").
- `../harness.dart` — the Mac client. `../harness_compare.dart` — agent transforms, exe vs the player's `state.json`.
- `build.sh` (Mac cross-build), `deploy.sh` (into VM 1's game folder; `--remove` takes it out), `start.sh` (start the game, wait for the harness), `scripts/` (example sessions).

## Build and deploy

```
rustup target add i686-pc-windows-gnu      # once
brew install mingw-w64                     # once (i686-w64-mingw32-gcc)
tools/oracle/harness/deploy.sh             # builds, kills the VM's GameApp, copies d3d9.dll in
tools/oracle/harness/start.sh              # starts the game (no clicks) and waits for the harness
```

`MCSM_VM=2|3` picks another VM, as for the other oracle tools. The harness stays in that VM's game folder until `deploy.sh --remove`; the old tools (`boot.sh`, `do.sh`, `run.sh`, `peek.sh`, `dt.sh`, cdb breakpoint scripts) work with it in place, also breakpoints on the addresses it hooks (they fire before its jump; `u` there shows `e9 …`).

## Exe data files

The DLLs hold no exe addresses: both embed `exes/*.json` at build time (`native/build.rs`) and, at start, read the loaded exe's PE header (image base, TimeDateStamp, SizeOfImage).
The file with the same exe name, TimeDateStamp and SizeOfImage supplies the addresses; its `base` must equal the image base (a copy with ASLR on is refused), and the hook sites must hold the file's `bytes`.
With no matching file the harness hooks nothing, logs `exe hooks off: no exe data file for this GameApp.exe (base …, TimeDateStamp …, SizeOfImage …)` and answers every main-thread command with that reason; `status`, `ping` and `help` still answer.

A file is `{"exe", "timestamp", "image_size", "base", "addresses": {name: "0x…"}, "bytes": {site: "55 8b ec …"}}`, all numbers as `0x` hex strings; it carries names and values only, and the facts behind them are in `docs/formats/` (S1: `telltale/engine-api/frame.md`, `input.md`, `lua-runtime.md`, `sound-runtime.md`, `chore.md`; S2: `s2/exe.md`).
To support another build of an exe, copy its file under the new identity, re-trace each address, and rebuild.

The cdb and gdb scripts (`../vm/*.cdb`, `../wine/gdb/*.gdb`) and the scripts that write cdb (`../dt.sh`, `../chain.sh`, `../findagent.sh`) name addresses as `{{name}}`; `../put.sh`, `../wine/gdb.sh` and `../wine/deploy.sh` expand them from S1's data file with `../exe_names.py` before they reach the VM or the workstation (`exe_names.py GameApp.exe --get <name>` prints one).

## Two oracles: the VM or Wine

`MCSM_VM=1|2|3` (default 1) picks a Windows VM. `MCSM_ORACLE=wine` (or
`--oracle=wine`) picks the Wine oracle instead: the same no-ASLR GameApp.exe
with this DLL, under Wine 11 + DXVK on the workstation's RTX, in a headless
Xvfb (`tools/oracle/wine/README.md`). It starts in ~2 s, so `restart` and
`recover` are cheap; it listens on 7879; `fetch` copies from the prefix's
C: drive; `deploy.sh`/`start.sh`/`stop.sh`/`recover.sh`/`gdb.sh` live in
`tools/oracle/wine/`. Logic and state match VM 1 at the same fixed dt (see
`docs/areas/oracle.md`); its frames come from DXVK on the RTX, not WARP.

The DLL is the same file for both. It forwards to the d3d9 named by
`MCSM_HARNESS_REAL_D3D9` when that is set (else system32's, as before); a
vtable patch that WriteProcessMemory refuses falls back to VirtualProtect.
Under Wine only (ntdll exports `wine_get_version`) it also holds back
`D3DPERF_*` forwarding until the game's own Direct3DCreate9(Ex) and ends
winedbg's broken WoW64 break-in thread. In the VM nothing changes.

## S2: Minecraft2.exe (`season2/`)

The same harness for S2's 64-bit D3D11 exe, under Wine only (design: `docs/superpowers/specs/2026-11-02-s2-harness-design.md`; addresses: `exes/Minecraft2-*.json`, their facts in `docs/formats/s2/exe.md`).

- `season2/native/` — a Rust `cdylib` built as **`d3d11.dll`** (x86_64-pc-windows-gnu), in the S2 prefix's game folder `C:\mcsm\s2`. It forwards `D3D11CreateDevice` to DXVK's d3d11 loaded by full path (`MCSM_HARNESS_REAL_D3D11`), hooks from DllMain the pump and the frame, Chore::Play, PlaybackController Stop/Kill, the RNG Seed/Step, and at device creation the DXGI factory → swap chain Present and the immediate context's first calls; the FMOD Studio import slots on `fmod {on: true}`. It shares `native/src/server.rs`, `log.rs`, `trace.rs`, `exe_data.rs`, `native/build.rs` and `harness.lua` with S1 (`#[path]`, `include_str!`); `season2/native/src/harness_s2.lua` is the overlay for what S2's Lua changed (debug menu, DialogChoices.lua, click codes). Port 7890.
- `season2/build.sh` builds it (`rustup target add x86_64-pc-windows-gnu`; Homebrew mingw-w64's `x86_64-w64-mingw32-gcc`); `tools/oracle/wine/season2/deploy.sh` builds and copies it in.
- Client: `MCSM_SEASON=2 dart tools/oracle/harness.dart …` (or `--season=2`; implies the Wine oracle). Agents take the slot with `data/work/coordinator/winelock.sh --s2 <name> <cmd…>`, which exports it.
- Differences from S1: `debug-start` applies the S1 choices before pressing (`PersistentLogic_SetGameLogic`); `capture {renders=2}` saves the second render begun after each frame (the first can still be the previous one); `seed`, `rng`, `every` and `fmod` are S2-only commands (pinned clock seeds, draw counts, Lua after every frame, the FMOD import hooks for `sound` events — off by default, as they shift a load-timing race); no `pad` yet; events: `chore_start`/`chore_end`, `sound` (with `fmod`), `line_*`, `scene_*`, `seed`; no `visible` event yet.
- Example sessions: `season2/scripts/` (`treasure-frames.txt`, `treasure-state.txt`, `treasure-choice.txt`, `sync-test.txt`).

## Using it

```
H="dart tools/oracle/harness.dart"
$H status                                   # frame, time, dt, fixed dt, input gate, capture
$H debug-start Minecraft104 "Biome Montage" # the debug menu's own Lua: SubProject_Switch, then the button
$H wait "SceneIsActive('adv_biomeMontage.scene')" 120
$H pause
$H capture 'C:\mcsm\oracle\harness\run1' 1 - "return H.controller_time('Jesse', 'montage')"  # every frame, with a chore's time
$H step 90 0.033333335                      # 90 frames at 1/30 s, each saved
$H capture-stop; $H resume 0
$H fetch 'C:\mcsm\oracle\harness\run1' /tmp/run1
$H lua 'return AgentGetWorldPos("Jesse"), GetFrameNumber()'
$H state Jesse                              # scenes, camera, dialog, agents matching "Jesse", chores
$H --slice=$MCSM_DATA/converted/s1/slices/ep101 dialog   # dialog, node (named from the slice), choices on screen
$H choose 2                                 # the button's own DoString("Dialog_ActivateChoice( 2 );")
$H click ui_dialog_mouse3                   # or a mouse click on the button agent (InputMapperQueueEvent)
$H input w down; $H waitframes 60; $H input w up         # keys through the engine's input queue
$H events 20 /tmp/events.jsonl              # visible, chore_start/end, sound, line_start/end, scene_open/close
$H seek "H.controller_time('Jesse', 'montage_choices')" 8.805829   # step to an exact chore time
$H help                                     # the DLL's command list
```

`dart tools/oracle/harness.dart run <file>` runs a script of these lines over one connection (`#` comments, `${NAME}` from the environment, `<command> > file` saves a result). `restart` restarts the game and reconnects. See `scripts/biome-montage.txt` (frames), `scripts/treehouse-choice.txt` (dialog and choices), `scripts/biome-state.txt` (state at a dump's moment).

## Hangs: timeouts, detection and `recover`

Nothing waits forever. The client gives every request a deadline (`--timeout=<s>`, default 30 s; `step`/`seek` add 2 s a frame, `wait` its own timeout + 30 s, `shot` 60 s, a debug-menu press 300 s) and sends it to the DLL as `server_timeout`. In the DLL a watchdog thread answers a main-thread command with an error when the main thread hasn't taken it, or hasn't returned from it, by then (a late answer is dropped, a command given up on is not run late); commands that answer later by design (`step`, `wait`, `shot`) return at once and are timed by their own limits. `status` (any thread, so it answers while the main thread is stuck) reports `stalled_s` (seconds since the frame counter last moved) and `hung` (stalled > 5 s while not paused). After a timeout the client reads `status` twice ~3 s apart: an unmoved frame while not paused prints `GAME HUNG at frame N (time T): run `recover`` and exits 3; otherwise it says the command was only slow.

`recover` (or `tools/oracle/recover.sh`, `MCSM_VM` picks the VM) unpauses a paused container, then, if the VM's SSH answers within 60 s, kills the VM's GameApp, starts it (no clicks) and waits up to 10 min for the harness to show an advancing frame. If SSH is silent (or the game won't come back) it `docker restart -t 90`s that VM's container, but first logs the workstation's `free -g` and refuses unless the container's RAM_SIZE + 2 GB is available (a VM boot takes its whole RAM at once; with memory short it can kill another VM's QEMU), then polls SSH every 15 s for up to 10 min (a boot takes ~6 min) and starts the game.

## A stand-in game pad (`pad`)

The VM has no game pad, so the exe's pad poll has no device and does nothing. `pad attach=true` puts a small stand-in DirectInput device in the exe's device pointer and marks a pad found (as an Xbox pad); `pad buttons=<mask> pov=<hundredths|-1> lx= ly= rx= ry= z=` (DirectInput values, 0–65535, 32767 at rest) sets its state, which the exe's own poll then reads every frame and turns into its events (dead zone, the double-A rule, the hat, the trigger axis). `pad detach=true` takes the device out again.

These memory writes exist only to drive the real exe for comparisons inside the VM. Nothing like them is in the port: the player reads real pads (every pad SDL supports, by button position) and the game's pad state, `InputHasJoystick` and `IsJoystickXbox` come from that (docs/formats/telltale/engine-api/input.md "Game pads"). Examples: `scripts/pad-poll.txt` (the events Input.lua sees for a set of pad states), `scripts/pad-choice.txt` (the treehouse's first choice taken with A, frames).

## Protocol 1

One JSON object per line, UTF-8, over the socket (the client reaches it with `ssh $MCSM_WS_HOST ssh -p 2222 -W 127.0.0.1:7878 $MCSM_VM_USER@127.0.0.1`).

- On connect: `{"harness":"mcsm","protocol":1,"build":"0.1.0+<commit>","pid":…,"conn":…,"commands":[…]}`.
- Request: `{"id":<int>,"cmd":"<name>", "server_timeout"?: <s>, …arguments}` (`server_timeout`, default 30: a main-thread command not taken or not returned by then is answered with an error). Reply: `{"id":…,"ok":true,"result":…}` or `{"id":…,"ok":false,"error":"…"}`. Replies may come out of order (`step`, `wait`, `shot` answer when done).
- After `events.subscribe`, `{"ev":{"type":…,"frame":…,"t":…,…}}` lines arrive between replies.

| command | runs on | arguments → result |
|---|---|---|
| `ping`, `help`, `status`, `trace` | any thread | — (`status`: frame, time, dt, fixed dt, gate, paused, presents, capture, `stalled_s`, `hung`) |
| `lua` | main | `code` → the returned values (JSON; float32 exact with 9 digits). pcall on the main state between frames; `H` is the helper library. No `Yield` there. |
| `lua.thread` | main | `code` → its returned values as strings, run as the game's `DoString` does (a script thread: `Yield`, `Sleep`, `*AndWait` work) |
| `h` | main | `fn`, `args` → `H[fn](args…)` (state, scenes, agents, agent, chores, dialog, choices, choose, click, controller_time, debug_buttons, debug_press, switch, project, upvalue, get, emit) |
| `pause` / `resume` | main | `dt?` → frame info. Paused, the frame isn't run; the window, commands and the render thread keep going |
| `step` | main | `n`, `dt?`, `flush?` → frame info after the n-th frame (and its capture) |
| `dt` | main | `value` → old/new fixed dt (0 = wall clock) |
| `wait` | main | `lua` (expression or chunk) and/or `frames`, `timeout` (wall s) → frame info + value |
| `capture` / `capture.stop` / `capture.flush` | main | `dir`, `every`, `count?`, `prefix?`, `meta?` (Lua run at each saved frame), `append?` → PNGs `<dir>/f<frame>.png` + `frames.jsonl` (frame, game time, dt, meta) |
| `shot` | main | `path` → the PNG of the current frame (works while paused) |
| `input` | main | `key` (name, `0x..` VK) or `code`, `action` press/down/up, `x`, `y` → whether the gate let it in |
| `gate` | main | `open?` → the input gate (window-active flag); closed drops input |
| `mem.read` / `mem.write` | any / main | `addr`, `len` / `hex` |
| `events.subscribe` / `events.unsubscribe` / `events.log` | any | `path?` for a log file in the VM |

### Adding a command

- **A read or action Lua can do:** add `function H.<name>(…)` to `native/src/harness.lua`; call it with `h <name> [json args]`. It runs on the main state between frames; return any Lua value.
- **Native:** write `fn my_cmd(req: &Value, r: Reply)` in a module, add one `Command { name, on: On::Main | On::Any, help, run }` line to `COMMANDS` in `native/src/commands.rs`. `On::Main` runs between frames on the game's main thread. Answer with `r.ok(json)`/`r.err(text)`, now or later (keep the `Reply`).
- **An event:** a `JmpBack` hook in `native/src/events.rs` (registers and stack, like a cdb breakpoint script) calling `emit(json!({...}))`, or `H.emit{...}` from Lua.
- A new traced address goes in the exe's data file under a name (and the `Addrs` field in `native/src/exe.rs` that reads it), its fact in `docs/formats/` with its tag.

## Facts the harness relies on (and found)

- The game creates its device with **D3D9Ex**; `Direct3DCreate9` is the fallback (docs/formats/telltale/engine-api/frame.md "The main loop and the render thread").
- **The frame returns true to keep the main loop going**; false makes the loop quit (same section). A held frame returns true.
- **Rendering is on its own thread**, which presents on its own clock (about 16 a second under WARP, also while the main thread is held), not once per game frame. A frame-exact capture waits, after game frame N, for a Present whose rendering began (first `BeginScene` after the previous Present) after frame N ended.
- `AgentGetName` on anything but an agent (a dialog handle) crashes the game. Agents are `{__ScriptObject}` tables with no metatable and an `mProps`; handles have a metatable.
- `debug.traceback` returns `""`; `error` doesn't raise (docs/formats/telltale/lua-runtime.md). The harness lists frames itself.
- GameDialog.lua's choices are file locals; the harness reads them as upvalues of its `Dialog_*` functions (`mMappedChoices`, `mDefaultChoice`, `mChoices`, `mScene`, `mChoiceIndex`).
- Fixed dt overrides the tick's "window inactive → dt 0" test (frame.md "The frame dt"), so a game with a fixed dt runs without focus. The **input gate** still follows focus.

## Limits and next

- `input` sends what the WndProc sends but has no agent; a click on an agent goes through the game's own `InputMapperQueueEvent` (`click <agent>`: 0x330/0x300 at cursor 0 with controller 4, where OS input has −1). Clicking `ui_dialog_mouse3` picked the treehouse's third choice.
- `chore_end` comes from `Stop`/`Kill` of a controller `Chore::Play` started (`how`: stop/kill); a chore that runs out and is never stopped or killed has none yet. Sounds carry the FMOD event GUID (name them with the slice's `events.json`, as `fmodcalls.py` does), not the port's event symbol.
- Capturing while running free waits for the render thread each saved frame, so the game runs slower meanwhile; captures are exact either way.
- A native fault inside an engine binding called from `lua` kills the game (no guard yet); `restart` brings it back.

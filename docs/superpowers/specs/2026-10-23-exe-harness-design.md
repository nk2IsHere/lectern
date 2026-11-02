# Exe harness: read and control the real S1 GameApp.exe by script — design

> Status 2026-10-23: built on branch `fix-harness` (user: "we need a good extendable harness first"). Rulings below were made by the agent under feedback-autonomy; none needed the user.

## Why

The exe oracle (docs/memory/reference-exe-oracle.md) drives GameApp.exe in the Windows VM with clicks at fixed desktop coordinates (`do.sh`), desktop screenshots about every 2.4 s (Defender quarantines a faster loop), cdb breakpoints and memory patches. Agents can't ask the game which scene, dialog node or choices are current, frames come at wall-clock moments, and some debug starts stall. Every later fix agent needs the original game as a scriptable reference.

## Goal

A module inside the VM's copy of GameApp.exe that a Mac-side CLI talks to:

- run Lua on the game's main thread and get results or errors back;
- read state (scenes, dialog node, visible choices, agents with world transforms, playing chores, frame and time);
- pause, step N frames at a fixed dt, resume;
- save the game's own rendered frames (the back buffer), every frame or every Nth;
- send input the way the game reads it, without window coordinates;
- stream an event log comparable with the player's `events.jsonl`;
- coexist with cdb and leave the old tools working.

Not in scope: anything on the Mac side of the game (s1/ stays untouched), audio capture (the VM runs with sound off), a GUI.

## Rulings

### R1. Loading: a `d3d9.dll` proxy in the VM's game folder

GameApp.exe imports only `Direct3DCreate9` from d3d9.dll (`objdump -p`), and d3d9.dll is not a KnownDLL, so a `d3d9.dll` next to `GameApp.exe` in `C:\mcsm\oracle\s1` is loaded instead of the system one, before the game's first line of code runs.

- **Why this one:** no launcher, no remote-thread injection (the classic pattern scanners flag), no change to the exe file beyond the ASLR flag already cleared, and the device the game creates goes through our `Direct3DCreate9`, which is where we need to be for the back buffer anyway. Removing (or renaming) the file turns the harness off.
- **Alternatives rejected:** a `version.dll`/`dinput8.dll` proxy (would still need to find the device separately); a launcher with `CreateRemoteThread(LoadLibrary)` (another exe to run; looks like malware to scanners); adding an import descriptor to the exe (rewrites the PE).
- The proxy exports `Direct3DCreate9`, `Direct3DCreate9Ex` and the `D3DPERF_*` set, each forwarding to the real `%SystemRoot%\SysWOW64\d3d9.dll` (loaded by full path).
- *Found while building:* the game asks for **D3D9Ex** first, by `LoadLibrary("d3d9.dll")` + `GetProcAddress("Direct3DCreate9Ex")` [EXE 0x47cc40]; the module name finds our proxy, so the harness initialises in either export and hooks `CreateDeviceEx` (IDirect3D9Ex slot 20) and `PresentEx` (device slot 121) as well.
- Only in the VM copy; the install on the Mac and the workstation copy never get it.

### R2. Rust, cross-built on the Mac for `i686-pc-windows-gnu`

- Native code is Rust (decision-native-rust). The crate is `tools/oracle/harness/native` (cdylib named `d3d9`).
- Built on the Mac with `rustup target add i686-pc-windows-gnu` and Homebrew's `mingw-w64` (`i686-w64-mingw32-gcc` as linker): `tools/oracle/harness/build.sh`. No VM toolchain needed, and the build is reproducible from the repo. `panic = "abort"`; static libgcc so the DLL needs nothing beside it.
- Libraries (feedback-use-libraries): `windows` (Win32 + Direct3D 9 COM bindings), `ilhook` (x86 inline hooks on iced-x86, pure Rust: function hooks and cdb-breakpoint-like mid-function hooks with the registers), `png`, `serde`/`serde_json`, `crossbeam-channel`. Our own code is only the game-specific part: the traced addresses, the frame control and the command set.
- `unsafe` stays at the edges (calls into the exe, COM, the hooks), each block with a `// SAFETY:` comment; `clippy::undocumented_unsafe_blocks` is denied as in the other crates.

### R3. Where the game is driven: two hooks on the main thread

- **The message pump 0x4438c0** (PeekMessage loop, called once per main-loop turn, after the frame [EXE 0x443e04]) runs the command queue. It runs whether or not the frame ran, so commands still work while the harness holds the game paused. Nothing of the game's Lua is running there (`[0xdd3d34]` = 0).
- **The frame 0x655f90** (`FrameFn`, cdecl, returns a bool in al [EXE 0x443c4c, 0x6563f6]) is replaced by a function hook: while paused it returns true without running the frame (true while the window exists; **false makes the main loop quit**: 0x443c62 sets `[0xdd3cbe]`, which 0x443e4a tests — the first build returned 0 and the game exited cleanly); when stepping, it calls the original N times and then pauses again. The frame tick (0x5ab110, called inside the frame) increments the frame counter `[0xdd3ce8]`, so paused turns don't count frames.
- **Fixed dt** is the engine's own: the float at 0xdd3d00, read by the tick instead of the wall time when > 0 [EXE 0x5ab335]. It also overrides the tick's "window inactive → dt 0" test (0x5ab322), so a game with a fixed dt keeps running when a console window takes the focus.

### R4. Lua: the exe's own API at its traced addresses

- The main state is `[0xdf5598]` (0x5119d0). It is replaced on every `ResetGame`/`LoadScript` (ScriptManager_Init), so the harness checks the pointer on every call.
- `lua` compiles the text with `luaL_loadbufferx` (0xa0ebb0) and runs it with `lua_pcallk` (0xa0d3b0) on the main state; errors come back as the message. Results are serialized to JSON by the harness's Lua helper library (`harness.lua`, embedded in the DLL and loaded into each new state under the registry key `mcsm.harness`, never as a global: the game's state errors on global creation). Floats print with `%.9g`, exact for float32.
- `lua.thread` runs the text as a ScriptThread through the game's own `ThreadStart` (so `Yield`, `Sleep`, `*AndWait` work, as in `DoString`), and its returned values are kept for `lua.result`.
- The helper library is the main extension point: most state commands are Lua functions over the game's own bindings (`SceneGetActiveSceneNames`, `SceneGetAgentNames`, `AgentGetWorldPos`, `AgentGetWorldRotQuat`, `AgentGetControllers`, `Controller*`, `Dialog_GetCurrentID`, `DlgGetCurrentNode`, GameDialog.lua's `mMappedChoices` upvalue through the `debug` library). New commands are often just a new `H.<name>` function.

### R5. Command channel: JSON lines over TCP, reached through SSH

- The DLL listens on `127.0.0.1:7878` inside the VM (port from `MCSM_HARNESS_PORT`). No port is published outside the VM.
- The Mac reaches it through the existing hops with no tool installed in the VM: `ssh $MCSM_WS_HOST ssh -p 2222 -W 127.0.0.1:7878 $MCSM_VM_USER@127.0.0.1` gives a byte pipe to the socket (OpenSSH's direct-tcpip channel).
- **Protocol 1** (one JSON object per line, UTF-8):
  - on connect the server sends `{"harness":"mcsm","protocol":1,"build":…,"commands":[…]}`;
  - a request is `{"id":…, "cmd":"<name>", …arguments}`; the reply is `{"id":…, "ok":true, "result":…}` or `{"id":…, "ok":false, "error":"…"}`;
  - after `events.subscribe`, event lines `{"ev":{…}}` arrive on that connection between replies.
- **Registry:** each command is a Rust entry `{name, help, runs_on: Any | Main, fn}`. `Main` commands are queued to the pump hook and answered from there; `Any` commands are answered on the connection's thread. `help` lists them. A command that waits (`step`, `wait`) answers when its condition is met.

### R6. Frames: the back buffer at Present, synced with the render thread

*Revised while building:* the game draws on **its own render thread**, which presents on its own clock (about 16 a second under WARP, also while the main thread is held), not once per game frame; the first build's captures had gaps and frames labelled one off. So a saved frame is synced: when game frame N ends (main thread, after the frame hook calls the original), the harness asks for a Present whose rendering *began* after that moment — the render thread's first `BeginScene` (device slot 41) after its previous Present — and waits for it (5 s at most) before frame N+1 may run. That image is frame N's. While held, `shot` takes the next Present (the held frame).


- The proxy wraps `IDirect3D9::CreateDevice` (vtable slot 16) and, once the device exists, `IDirect3DDevice9::Present` (slot 17) by patching the vtable entries (no code patch inside d3d9.dll).
- At that Present (render thread): `GetBackBuffer` → (resolve with `StretchRect` if multisampled) → `GetRenderTargetData` into a system-memory surface → copy → a writer thread encodes the PNG (`<dir>/f<frame>.png`, frame = `[0xdd3ce8]`, game time in a sidecar `frames.jsonl`). No desktop capture, so Defender's screenshot-loop rule is not involved.
- `capture {dir, every, count}` arms it; with `step` at a fixed dt this gives an exact frame sequence.

### R7. Input: the engine's queue

- `input` calls the engine's enqueue 0x56f820 `(code, type, x, y, agent, controller = −1, targets = none)` on the main thread, exactly as the WndProc handlers do [EXE 0x9f1b50]: keys by input code (VK for keys), mouse buttons 0x1080/0x1081 with normalised x, y and an optional agent picked by name (so a click "on" an agent needs no screen position).
- The queue drops events while the input gate `[0xdd3d3f]` is closed (window inactive). `input` reports the gate; `gate {open:true}` holds it open (a harness-only change, off by default; it is the flag the window activation sets).
- Choices and other UI go through the game's own Lua where it exists (`Dialog_ActivateChoice(n)`, what the choice button runs on release).

### R8. Events: mid-function hooks writing the player's event names

- Hooks (ilhook jmp-back, like cdb breakpoints but without a debugger) push events into a queue; subscribers get them as `{"ev":{…}}` lines, and `events.log {path}` also appends them to a file in the VM.
- Native hooks: `visible` (Agent::SetVisible 0x4edb90: agent, value), `chore_start` (Chore::Play 0x6eda60, which every engine and Lua play goes through: the Chore's `mName` at +0), `sound` (the channel play path's `getEventByID` call 0x9d9cb0: the FMOD event GUID).
- Lua-side events, queued by harness.lua (`H.emit`) and drained by the DLL after each frame while events are on: `line_start`/`line_end` (Subtitle.lua's create/destroy callbacks are re-registered as wrappers that log the line — id, agent, text, langres — and call the game's own function), `scene_open`/`scene_close` (the active scene list compared frame to frame).
- `chore_end`: `PlaybackController::Stop` 0x5fc310 / `Kill` 0x5fd710 of a controller that `Chore::Play` started (its 4th argument; the 2nd is the priority, logged with `chore_start`). A chore that runs out without a stop or kill has no end event yet.
- Field names follow the player's `events.jsonl` (`t`, `type`, `file`, `priority`, `agent`, `value`, `scene`, `id`, `text`), with `frame` added.

### R9. Coexisting with cdb and the old tools

- The module is not a debugger, so cdb attaches as before. Our code patches are 5-byte jumps at 0x4438c0, 0x655f90 and the event sites; a cdb breakpoint on exactly those first bytes would see our jump instead — the docs list the addresses. The PeekMessageW breakpoint the old scripts use is untouched.
- `boot.sh`, `do.sh`, `getshot.sh`, `run.sh`, `peek.sh`, `patchjump.sh`, `dt.sh` keep working unchanged. `dt.sh` and the harness's `dt` write the same float.

### R10. Mac client

- `tools/oracle/harness.dart` (dart:io only, run with `dart tools/oracle/harness.dart`): opens the SSH pipe, prints the greeting, and offers subcommands (`call`, `lua`, `state`, `pause`, `resume`, `step`, `dt`, `capture`, `fetch`, `events`, `wait`, `input`, `choose`, `debug-start`, `run <script>`). `run` executes a script of these lines over one connection, so a whole oracle session (boot → scene → frames) is one file.
- `fetch` pulls a VM directory to the Mac through the workstation with `tar` (Windows ships `tar.exe`).
- `tools/oracle/harness/deploy.sh` builds and copies the DLL into the VM's game folder (game must be closed), `undeploy` removes it.

## Acceptance

1. From a freshly booted game, one script opens Ep104's `adv_biomeMontage` the way the debug menu does (Lua, no clicks) and saves a fixed-dt frame sequence showing the horses with their riders.
2. Read back the current dialog node and visible choices in a dialog scene; pick a choice by command.
3. Reach a moment the old tools couldn't (Ep102 Magnus Courtyard free walk) or explain why not.
4. Dump agents/transforms and chores for one frame and compare values with the player's `state.json` at the same moment.

## Results (2026-10-23)

1. `scripts/biome-montage.txt`: from a restart, `debug-start Minecraft104 "Biome Montage"`, 360 frames at 1/30 s, every third saved: 120 frames, regular frame numbers, game times and master chore times (frames.jsonl `meta`), riders seated — kept as the reference in `data/reference/oracle/ep104-biome-montage/` (f000189 is the user's marked "Telltale Games PRESENTS" shot). About a minute in all.
2. `scripts/treehouse-choice.txt`: the treehouse's first choice round read back (four choices by button index, the "..." default, node `c336474219ca9542` "Idle" named from the slice), `choose 2`, then the node is the exchange under choice 2 (`eed8e2752099b93f`, prev `a94befc905c1cc83`), `lastChoice` 2, events logged (acc2/).
3. Ep102 Magnus Courtyard: the "stall" is the courtyard free walk under the opening credits (Navigate mode, `cam_nav_Tripwire`); `input w` walks Jesse (acc3/).
4. `scripts/biome-state.txt` + `harness_compare.dart`: at the montage master chore time of the user's dump (8.805829 s), 237 of 270 agents within 1 mm and identical quaternions at the dump's 4 decimals; the differing ones are the riders (the open bug: the port leaves them at the origin), their look-at targets, the reticle cursor and the light rig (2 mm) (acc4/compare.txt).

## Risks

- Defender may flag the DLL (hooks + socket). If it does, report it; don't work around the scanner.
- A Lua call between frames that the engine only expects inside a frame step. The debug menu runs its commands inside the input dispatch; ours run at the pump. If a binding misbehaves there, `lua.thread` (a ScriptThread resumed by the walk) is the fallback.
- WARP's Present path; if the game presents through a swap chain instead, hook `IDirect3DSwapChain9::Present` too.

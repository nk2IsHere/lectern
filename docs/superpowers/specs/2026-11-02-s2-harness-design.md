# S2 exe harness (S2b): read and control the real Minecraft2.exe by script — design

> Status 2026-11-02: built on branch `fix-s2b` (agent s2b) under the approved S2 roadmap ([decision-s2-roadmap](../../memory/decision-s2-roadmap.md)); rulings made under feedback-autonomy. Results at the end.

## Why

S2c (playback), S2d (the look), S2e (audio) and S2h (Enlighten) all need the shipped S2 game as a scriptable reference, as S1's harness ([2026-10-23 design](2026-10-23-exe-harness-design.md)) is for S1. The S2 survey got Minecraft2.exe running under Wine 11 + DXVK 3.1.1 on the workstation; it is a 64-bit D3D11 build, so S1's 32-bit d3d9 proxy can't load into it.

## Goal

The same as S1's harness, for S2: run Lua on the main state, start scenes the way the debug menu would, step frames at a fixed dt, save frame-exact images of the game's own back buffer, read agents/chores/dialog/choices, send input, stream events. Same protocol and the same client (`tools/oracle/harness.dart`), so scripts and habits carry over.

Not in scope: a VM install (S2 runs only under Wine here), audio capture (no audio device; FMOD's no-sound output), a GUI.

## Rulings

### R1. Loading: a `d3d11.dll` proxy; DXVK by full path under another name

Minecraft2.exe statically imports exactly one d3d11 function, `D3D11CreateDevice`, and nothing from dxgi (the factory comes from the device: IDXGIDevice → adapter → parent). A `d3d11.dll` in the game folder (`C:\mcsm\s2`) is found before the system one. It forwards `D3D11CreateDevice` (and `D3D11CreateDeviceAndSwapChain`, for anything that looks it up) to DXVK's x64 d3d11 copied as `C:\mcsm\dxvk\dxvk_d3d11.dll` and loaded by full path (`MCSM_HARNESS_REAL_D3D11`): a second module whose base name is `d3d11.dll` would make Wine answer the game's import with it (S1's d3d9 trap). DXVK's own `dxgi.dll` stays in system32 (native override).

### R2. Rust, cross-built on the Mac for `x86_64-pc-windows-gnu`; S1 code shared, not copied

- Crate `tools/oracle/harness/season2/native` (`mcsm_harness_s2`, cdylib named `d3d11`), built by `tools/oracle/harness/season2/build.sh` with Homebrew's `x86_64-w64-mingw32-gcc`. Same libraries as S1 (`windows`, `ilhook` with its x64 hooks, `png`, `serde_json`, `crossbeam-channel`); `clippy::undocumented_unsafe_blocks` denied.
- S1's arch-neutral files are compiled in by `#[path]`: `server.rs` (the socket), `log.rs`, `trace.rs`; the Lua helper library is S1's `harness.lua` plus an S2 overlay `harness_s2.lua` (loaded second, called with H, returns H). S1's crate is untouched.
- Hooks go in from `DllMain` (process attach): the exe is mapped, its entry point hasn't run, so its code can be patched with no thread inside it. The server and watchdog threads start once the loader lock is released. (`D3D11CreateDevice` comes later, on the main thread; the swap chain's Present runs on the render thread.)
- Under Wine the exe loads at its preferred base 0x140000000 (DYNAMIC_BASE is ignored), so traced addresses are run-time addresses; `exe::check` refuses to hook otherwise.

### R3. The game loop: pump and frame hooks, fixed dt from the engine's own float

Traced in the x64 exe (docs/formats/engine-api.md "S2 exe"):
- main loop 0x140253160: frame 0x1401271f0 (no arguments, bool; false sets the quit flag [0x1410b4325]), then the message pump 0x140253400 (PeekMessageW loop) every turn;
- the pump hook runs queued commands and waits; the frame is replaced by a function hook that holds it while paused and counts steps — as S1;
- the tick 0x14011c500: frame counter [0x1410b4604] (+1), frame dt [0x1410b4610], total time [0x1410b462c], and the **fixed dt [0x1410b4634]**, used instead of the wall time when > 0 (after the "app inactive → dt 0" test, so it overrides it as in S1);
- main `lua_State*` [0x1410dc7e8] (ScriptManager init stores `lua_newstate`'s result at 0x140158f5f); replaced on resets, read on every call;
- the statically linked Lua 5.2.3 C API at its addresses (gettop, settop, type, tolstring, getfield, setfield, pushlstring, insert, pcallk, luaL_loadbufferx), found from the base library's `luaL_Reg` table and `luaL_requiref`.

### R4. Lua, debug starts and the dialog

- `lua`, `lua.thread`, `h` as S1. S2's overlay replaces what changed: the debug menu (S2's `DebugMenu.lua` keeps buttons in `mSubMenus["ui_debug_buttonParent"].buttonInfo`), the dialog UI (`DialogChoices.lua` replaces GameDialog.lua; same locals, reached through its functions' upvalues), `H.click` (InputMapperQueueEvent takes only codes 1..0x519, so a left click is MouseL 0x330 + Confirm 0x300, as the enqueue fans 0x1080 out), `H.imap_active`.
- **Debug starts** (`debug-start <project> <button>`): S2 ships DebugMenu.lua and every Episode*.lua's `DebugMenu_AddButton` calls, but no menu; `SubProject_Switch(project)` (a reset into the project's release EpisodeBoot, which loads the episode's first script), wait for `Episode_Init`'s buttons, then press the button as `DebugMenu_OnPressButton` does (command through DoString, `Callback_DebugMenuLoadScript`, `LoadScript`). First the press applies the S1 choices (`PersistentLogic_SetGameLogic`): the first script's scene function does that for a new game, and whether it had run before the button's LoadScript was a race (three launches: "Episode 103 - Chose Magnus" false/false/true).

### R5. Frames: the back buffer at Present, the second render begun after the frame

- At `D3D11CreateDevice` the harness patches the DXGI factory's `CreateSwapChain` (slot 10) and `CreateSwapChainForHwnd` (IDXGIFactory2 slot 15) (DXVK's factory has one vtable for every interface); on the new swap chain, `Present` (8) and `Present1` (22); on its immediate context, `DrawIndexed` (12), `Draw` (13), `Map` (14), `OMSetRenderTargets` (33), `ClearRenderTargetView` (50).
- A render frame "begins" at the render thread's first of those calls after a Present (D3D11 has no BeginScene). At Present: `GetBuffer(0)` → resolve if multisampled → `CopyResource` into a staging texture → `Map` → RGB8 → PNG writers, on the render thread that owns the context.
- **Sync.** The render thread renders the render frames the main thread queues (renderer [0x1410e2cf0] +0x450 count, +0x458 list) and, with none queued, the last one again, about 16 times a second (also while the main thread is held). A capture waits after game frame N for the **second** Present whose render began after N ended (`capture {renders}`, default 2): the first one now and then still showed frame N−1 (2 of 60 frames per launch), while a re-render of the held frame always shows N, and S2's frames carry no history from earlier renders (a capture equals the held frame's later re-renders byte for byte), so the second render is the frame's own image. `frames.jsonl` gets the render frame's id (+0xa4) for diagnosis.
- Rejected on the way: holding the render thread in lockstep after each Present (deadlocks against the queue; first renders still stale), aligning the renderer's frame counter [0x141111744] (not the cause), trusting the render frame id at Present (it can name the new frame on a Present of the old image).

### R6. Input

`input <key>` calls the key handlers' own VK → code map 0x1404783a0 and the enqueue 0x140292810 (code, type, x, y, agent, controller −1, a one-qword target list), as WM_KEYDOWN/UP's handlers 0x14093f5e0/0x14093f650 do; mouse codes (0x1000 bit) go in raw. The input gate is [0x1410b4599] (the enqueue drops keys while 0). `click <agent>` uses the Lua binding (R4).

### R7. Events

- `chore_start` at Chore::Play 0x14048e2e0 (rcx = Chore, r9d = priority, 6th argument = the PlaybackController), the name from the Chore's `mName`, a Telltale `String`: MSVC 2015 x64 `std::string` one qword in (buffer/pointer at +8, size +0x18, capacity +0x20);
- `chore_end` at PlaybackController::Stop 0x140124570 / Kill 0x140124de0 for controllers Chore::Play started;
- `sound` start/stop with the event GUID, through the exe's FMOD Studio 1.09 import slots (getEventByID 0x140c0a018 names descriptions, createInstance 0x140c09f88 hands the GUID to instances, start 0x140c09fb8, stop 0x140c09fc0), patched by `fmod {on: true}` — off by default: hooked from the launch, they shifted the treasure room's banner race (below) enough that launches stopped matching, while without them they matched;
- Lua-side `line_start`/`line_end` (Subtitle.lua's callbacks, S1's code), `scene_open`/`scene_close`; `seed` (R8).

### R8. Determinism: pinned clock seeds

S2 picks visible things at random and seeds from the clock:
- `RandomSeed(0)` at boot (_project.lua) seeds the engine's Lua generator [0x1410bcc28] (RandomFloat/RandomInt) **and** `srand()` from `time()`; S2's `math.random` is stock Lua 5.2's `rand() % RAND_MAX` (0x14097a2a0, CRT LCG), unlike S1. The harness replaces that clock value with `MCSM_HARNESS_SEED` (wine-oracle-s2.sh defaults it to 1793318400, the port's `fixedTimeSeed`; 0 = the real clock), hooking Seed 0x14032be70 for calls from RandomSeed (return 0x1404c11f9) and setting rbx too, which RandomSeed hands to srand. `seed {value}` changes it later.
- Particle emitters with seed 0 seed from QueryPerformanceCounter (0x1405c72ac, 0x1406291de), and the audio thread mixes it into its generator (0x14056d0cf): with a pinned seed they get `mix(pin, n)` in order instead.
- `rng {trace}` counts draws of every xorshift generator (Step 0x14032bf10, 707 call sites) by caller, for S2c.

### R9. Infrastructure

- `tools/oracle/wine/season2/`: `wine-oracle-s2.sh` (setup/start/stop/status/recover/pid/xvfb, run on the workstation) and Mac wrappers `setup.sh`, `start.sh`, `stop.sh`, `status.sh`, `recover.sh`, `deploy.sh` (build + copy the DLL by rename).
- Workstation `/mnt/storagelinux/mcsm/agents/winecle-s2/` (the survey's prefix, moved): game `C:\mcsm\s2` (exe and DLLs copied, Archives linked to `/mnt/storagelinux/mcsm/s2/Archives`), Xvfb `:90`, harness port 7890, logs; never S1's `:77–:79` or prefixes.
- `data/work/coordinator/winelock.sh --s2 <name> <cmd…>`: the fourth slot (lock `wine-s2.lock`), exports `MCSM_ORACLE=wine MCSM_SEASON=2`.
- `harness.dart --season=2` / `MCSM_SEASON=2`: port 7890, the S2 directory and script; everything else unchanged.
- `every {code}`: Lua run after every frame across state resets (S1 has no equivalent yet).

## Acceptance

From a cold start: debug-start adv_orderHallTreasureRoom201, step it at 1/30 s and 1/60 s, frame-exact PNGs, the same frame index byte-identical across launches; read Jesse's and Lukas's transforms and playing chores; read the first timed choice and pick one by input; log chore and line events; measure restart time and determinism.

## Results (2026-11-02)

Evidence: `data/evidence/s2b/` (frames/summary.txt and the per-frame md5 lists, frames/residue/, choice/, state/, restart-times.txt); scripts: `tools/oracle/harness/season2/scripts/`.

1. **Frame-exact.** A state change made between frames shows in the very next capture, and every capture equals the held frame's later re-render byte for byte (`sync-test.txt`: the scene hidden before frame A+2 → that capture is black; frames/residue/sync-test-scene-hidden.png).
2. **Determinism, frames** (`treasure-frames.txt`: restart, debug start, align on cs_Enter_1 = 1 s, hold 4 s, capture; final build, workstation load ~26): **1/30 s, three cold launches × 150 frames: 150/150 byte-identical** in both pairs; **1/60 s, three launches × 300 frames: 297/300 and 298/300**, the rest at the same moments (indices 230, 247, 278) and small (26–60 pixels; one frame up to 19 levels, the others 1 level). Frame counters differ between launches (a load takes a different number of frames); chore times are equal in every frame, as in S1.
   - The exe's own picture changes from launch to launch in three places, all measured: (a) the debug start shows two coplanar banner agents (obj_bannersEllie201 and obj_bannersMagnus201 at (−13, 2, −15), both visible) and whichever draws first wins, also as blue slivers at the banners' edges; the script hides and moves Ellie's after its first frame (this save chose Magnus); hooking FMOD from the launch, or hiding it earlier, flipped the race again in some launches (summary.txt); (b) the engine's save indicator (a chest with an arrow) after an autosave, on the wall clock: the script holds 4 s; (c) faces and edges while characters talk: the 14–19 s window (Jesse, Olivia, Axel) gave 142–143/150 byte-identical, the rest ≤ 90 pixels (residue/w30-*.png; not traced: lip sync following FMOD's wall clock would explain it).
3. **Determinism, state** (`treasure-state.txt`, no scene edits): two launches at cs_Enter_1 = 1 s and 3 s: 456/456 agents (world position, rotation, hidden) and 43/43, 42/42 controllers (chore, time, length, contribution, …) identical, same camera and dialog node.
4. **State, dialog, input, events** (`treasure-choice.txt`, `choice/`): Jesse and Lukas world transforms; 21 playing chores on them with times (env_orderHallTreasureRoom_intro_cs_Enter_6 at 0.167 of 8.917 s, the blocker, idles, faces, look-ats); the first timed choice 34 game-seconds after the debug start: "Anything for a good story." / "Better to be truthful." / "It's your call, Lukas." / "..." (default, button 4); `click ui_dialog_mouse2` once Dialog.imap is active picked "Better to be truthful." (lastChoice 2), then Jesse: "I dunno, Lukas. If there's one thing our adventures taught me, it's better to just be truthful. …"; events: 268 chore_start, 83 chore_end, 36 sound (GUIDs), 7 line_start, scene open/close.
5. **Times:** restart 3.5–4.2 s to an advancing frame (S1: ~2 s); debug start 7 s; the 150-frame 1/30 script 33 s end to end on a quiet workstation (55 s at load 26), the 300-frame 1/60 one 55 s (93 s).

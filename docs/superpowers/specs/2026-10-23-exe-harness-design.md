# Exe harness: read and control the real S1 GameApp.exe by script

Status: decided and built 2026-10-23; in use.
Since 2026-10-29 the main host is the Wine oracle (the same DLL under Wine + DXVK on the Linux workstation); the Windows VMs are a fallback for what Wine can't answer, and VM 1 is out of service.
S2's counterpart is [the S2 harness](2026-11-02-s2-harness-design.md).

## Decision

Before the harness, the oracle drove the exe with clicks at desktop coordinates, slow desktop screenshots and cdb breakpoints; agents could not ask which scene, node or choices were current, and frames came at wall-clock moments.
Decided 2026-10-23: a module inside a no-ASLR copy of GameApp.exe that a Mac-side CLI talks to, scriptable and extendable.
- Loading by a `d3d9.dll` proxy next to the exe (the game imports only `Direct3DCreate9`, and d3d9.dll is not a KnownDLL), so no launcher, no remote-thread injection and no change to the PE.
  Rejected: a `version.dll`/`dinput8.dll` proxy (would still need the device), `CreateRemoteThread(LoadLibrary)` (another exe, scanner-like), an added import descriptor (rewrites the PE).
- Rust, cross-built on the Mac for `i686-pc-windows-gnu` with mingw-w64 (docs/memory/decisions.md: native code in Rust); libraries for the generic parts (`windows`, `ilhook`, `png`, `serde_json`, `crossbeam-channel`), our code only for the traced addresses, frame control and commands.
- Out of scope: audio capture (the oracles run without sound), a GUI, anything in the Mac install.

## Current design

**Pieces** (`tools/oracle/harness/`): `native/` (the `d3d9` cdylib; `harness.lua`, the helper library embedded in it), `build.sh`, `deploy.sh`, `start.sh`, `scripts/` (example sessions); the client `tools/oracle/harness.dart` (dart:io only) and `harness_compare.dart` (agent transforms, exe vs the player's `state.json`).
Full command reference: `tools/oracle/harness/README.md`; Wine host: `tools/oracle/wine/README.md`.

**How it drives the game** (addresses and their traces are in docs/formats/telltale/engine-api/):
- The proxy forwards to the real d3d9 (under Wine: DXVK, loaded by full path under another name) and hooks `CreateDevice`/`CreateDeviceEx` and `Present`/`PresentEx` through the device vtable; the game asks for D3D9Ex first.
- Commands run in a hook on the main loop's message pump, which runs whether or not the frame ran, so commands work while the game is held.
- The frame function is hooked: while paused it returns true without running the frame; `step N` runs it N times; a fixed dt uses the engine's own fixed-dt float.
- Lua runs on the main state with the exe's own `luaL_loadbufferx`/`lua_pcallk`; results come back as JSON from `harness.lua` (kept in the registry, not as a global).
  `lua.thread` runs text as a ScriptThread so `Yield`/`Sleep`/`*AndWait` work.
  Most state commands are `H.<name>` functions over the game's bindings, so a new read is usually a new Lua function.
- Frames are the game's own back buffer, synced with its render thread: frame N's image is the first Present whose rendering began after frame N ended; PNGs plus `frames.jsonl` (frame, game time, optional Lua meta).
- Input goes into the engine's input queue as the WndProc handlers send it; choices go through the game's own Lua (`Dialog_ActivateChoice`); `pad` is a stand-in game pad.
- Events come from inline hooks (`visible`, `chore_start`/`chore_end`, `sound`) and from `harness.lua` (`line_start`/`line_end`, `scene_open`/`scene_close`), with the player's `events.jsonl` field names plus `frame`.
- Hangs can't block forever: client deadlines (`--timeout`), a DLL watchdog for main-thread commands, `status` reports `stalled_s`/`hung`, `recover` restarts.

**Channel:** JSON lines over TCP inside the oracle host (port 7878, plus the instance number under Wine), reached from the Mac over SSH (`$MCSM_WS_HOST`; machine settings come from the environment or the private config).
Protocol 1: a greeting with the command list, requests `{id, cmd, …}`, replies `{id, ok, result|error}`, event lines `{"ev":…}` after `events.subscribe`.
Each command is a Rust registry entry `{name, help, runs_on: Any | Main, fn}`.

**Client commands** (selection): `lua`, `state`, `pause`, `resume`, `step`, `dt`, `seek`, `capture`, `shot`, `fetch`, `events`, `wait`, `input`, `pad`, `choose`, `debug-start <project> "<button>"`, `debug-buttons`, `restart`, `recover`, `run <script>` (a whole session in one file).
Compare frames from `capture` with the chore time in its meta; a `shot` after a `seek` is not frame-exact.

**Wine oracle:** the same exe copy and DLL under Wine 11 + DXVK on the workstation's GPU, each instance with its own prefix, Xvfb display and port (`MCSM_ORACLE=wine`, `MCSM_WINE_INSTANCE=1|2|3`), one agent per instance through the coordinator's lock; ~2 s restarts; state bit-identical to the VM; it draws the character shadows WARP leaves out, so it is not a pixel match for old VM frames.
Not to trust it for: WARP-exact pixels and the first wall-clock seconds after a scene start (fade-in and async loading follow the wall clock).
gdb through `winedbg --gdb` (`tools/oracle/wine/gdb.sh`) replaces cdb there; apitrace is available between the harness and DXVK.

**Coexistence:** the module is not a debugger; cdb (VMs) or gdb (Wine) attach as before, except on the first bytes of the hooked functions.

## Links

- docs/areas/oracle.md (how to use the oracles, recipes, what not to trust)
- docs/formats/telltale/engine-api/ (the traced addresses the harness hooks)
- `tools/oracle/harness/README.md`, `tools/oracle/wine/README.md`

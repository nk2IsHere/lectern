# Oracle: asking the shipped exe

## What it is

The oracle is the real game answering questions from its own values: S1's GameApp.exe and S2's Minecraft2.exe, run under Wine + DXVK on the Linux workstation with our harness DLL inside.
The harness runs Lua in the exe, opens debug starts without clicks, steps frames at a fixed dt, saves the game's own frames, reads state, dialogs and choices, sends input and streams events.
Results go into `docs/formats/` tagged `[ORACLE <episode/scene/moment>]`.
Use it only when the question is what the shipped game does and our data and code can't settle it.

## Code

The oracle's tools are in the private repository, under `private/oracle` (owner, 2026-11-24), and run from the
repository root. `dart test` in `private/oracle` checks the harness's Lua helper library in our model of the exe's Lua.

- `private/oracle/harness.dart` — the client; `harness_compare.dart` compares an exe state with a player dump's `state.json`.
- `private/oracle/harness/` — S1's Rust `d3d9.dll` proxy, its scripts (`scripts/*.txt`) and `README.md` (the full command reference).
- `private/oracle/harness/season2/` — S2's Rust `d3d11.dll` proxy (same protocol).
- `private/oracle/harness/exes/<exe>-<TimeDateStamp>-<SizeOfImage>.json` — the per-exe data files: every address the proxies hook, call or read, and the bytes expected at the hook sites, by name; `private/oracle/exe_names.py` expands the `{{name}}` placeholders of the cdb and gdb scripts from them.
- `private/oracle/wine/` — deploy, start, stop, status, recover, gdb and apitrace helpers, `README.md`; `wine/season2/` for S2.
- `private/oracle/machine_config.dart`, `tools/toolchain/private_env.sh` — read `MCSM_WS_HOST`, `MCSM_WS_ROOT` and the VM settings from the environment or `private/config/`.
- `private/oracle/*.sh`, `private/oracle/vm/` — the older cdb-based VM tools, kept for tie-breakers in a Windows VM.
- `research/2026-10-10/sp3d/oracle/` and `research/2026-10-18/session-oracle/` — the FMOD oracle (the game's FMOD 1.06 in a CrossOver bottle, see [audio](audio.md)).

## How it works

### Exe data

- The proxies hold no exe addresses: they embed `harness/exes/*.json` at build time and pick the file whose exe name, TimeDateStamp and SizeOfImage match the loaded module's PE header; its `base` must be the image base and the hook sites must hold its `bytes`.
- With no match the proxy hooks nothing and answers main-thread commands with the identity it found and the file name it expects.
- A new exe build gets its own file: copy one, re-trace each address, rebuild; the facts behind every value stay in `docs/formats/` with their tags.

### S1 (the Wine oracle)

- The no-ASLR copy of GameApp.exe runs under Wine 11 (WoW64) + DXVK on the RTX, each instance in its own prefix, Xvfb display and harness port; three instances run at once.
- A session takes a free instance through the coordinator's Wine lock, which exports `MCSM_WINE_INSTANCE` and `MCSM_ORACLE=wine`; never run a bare `wine` or `winedbg`.
- `MCSM_ORACLE=wine dart private/oracle/harness.dart <command>`; `restart` takes about 2 s, `recover` restarts a hung game and saves every thread's backtrace.
- `debug-start <project> "<button>"` does what the shipped debug menu does; `debug-buttons` lists a project's buttons; `wait "<lua expr>"` waits on a condition.
- Frames: `pause`, `capture <dir> [every]`, `step <n> <dt>`, `fetch`; captured frames are frame-exact with `frames.jsonl` (frame, game time); `shot` after a `seek` is not frame-exact, so compare `capture` frames aligned on chore time.
- State: `lua '<code>'` (main state between frames, `H` is the helper library), `thread '<code>'` (as DoString), `state [pattern]`, `dialog`, `choices`, `choose <i>`, `input <key> down|up|press`, `events <s> [file]`, `pad`.
- Scripts run several commands on one connection: `harness.dart run private/oracle/harness/scripts/<file>.txt`.
- Debugging: gdb through `winedbg --gdb` (`private/oracle/wine/gdb.sh <script.gdb>`; never kill an attached winedbg), apitrace frame dumps (`MCSM_WINE_APITRACE=1`, `d3d9_frame.py`).
- Agent state is bit-identical to the old Windows VM's, and Wine draws character shadows (WARP in the VMs draws none).

### S2

- Minecraft2.exe (x64, D3D11) runs under Wine + DXVK with the `d3d11.dll` proxy: `MCSM_SEASON=2 dart private/oracle/harness.dart <command>`, three instances side by side (`winecle-s2` on Xvfb `:90` and port 7890, `winecle-s2-<n>` on `:89+n` and `7889+n` for n = 2 and 3), the Wine lock's `--s2` taking the free one and exporting its `MCSM_WINE_INSTANCE`.
- `debug-start Minecraft201 "Treasure Room Intro"` works from the shipped DebugMenu Lua (S2 has no menu); `capture` saves the second render after each stepped frame.
- `MCSM_HARNESS_SEED` pins the clock seed (default 1793318400, the port's fixed seed) and the QueryPerformanceCounter-seeded generators; frames are then byte-identical across launches at 1/30 s.
- `MCSM_HARNESS_LUA_SEED` (wine-oracle-s2.sh defaults it to 0, the port's; `off` keeps the clock's) and the command `luaseed value=<n|off>` pin the string-hash seed of every Lua state made after it, so tables walk their string keys in the port's order ([s2/lua](../formats/s2/lua.md) "Build"); each new state emits a `lua_seed` event with the seed it got and the one makeseed made.
  Unpinned, a script that walks a table while a key goes in can take another branch at every launch (BeaconTown's first `cam_nav_180` entry, [quirk](../quirks/Q-ep201-pan-camera-first-entry-pitch.md)).
- S2-only commands: `seed`, `luaseed`, `rng`, `every`, `fmod {on}`, `probe name=<n> addr=0x… [reg=rcx,r9]`; `click <agent>` sends a click through the input mapper once the dialog's input map is active.
- `pointer action=move|down|up|press [button=left|right|middle] [x=<px> y=<py>]` is the mouse as the game window gets it: the system cursor put at a client pixel if given, then the move or button message sent to the window procedure between frames, so the exe's own mouse handlers read the cursor and pick the agent under it ([s2/exe](../formats/s2/exe.md), the mouse handlers).
  Lua's `CursorSetPos` moves the same system cursor (logical position × the 1280×800 client), so a script points with it and then sends `pointer action=move`; `input mouse` instead queues a button with no agent at (0, 0), which choices, crafting and the free build ignore.
  `research/2026-11-20/ep202i/ra_pointer.txt` (a choice, a free walk's verb, a free build) and `craft_exe.txt` (a crafting table) play with it.
- `fmod on` logs the exe's FMOD starts and stops (`sound` events, a stop with its mode) and the volumes, parameters (named through getParameter or the parameter's description), timeline positions (ms), 3D attributes and listener it sets (`fmod` events with an `op`); each carries its calling thread, whether the main thread is inside a frame and the microseconds since that frame began.
- `probe` hooks a main-thread function entry (between frames; no float arguments) and emits a `probe` event per call with the asked registers, so a main-thread request can be put beside the audio thread's FMOD call; `research/2026-11-03/s2c3/run_probes.sh` runs a script with a harness built from a worktree, swapped in for the run under the S2 lock and put back.
- `events.log path=…` appends to its file, so a run that needs its own log takes a new path; `fetch` copies the directory back.
- A `wait` returns after the frame that met it, and the following `pause` lands a frame later, so a click sent then is read two frames after the condition (`debug_run.dart` clicks so).
- Event comparisons run at the port's frame time, `dt 0.033333335` (1/30 s in float): controller time accumulates in float in Minecraft2.exe, and `dt 0.0333333` moves a boundary-close block by a frame.
- The treasure room's branch runs (`research/2026-11-03/s2c4/treasure-branch.txt`) do their work in `every`, after each frame: they make `ResourceExists` answer false for the next location's scene, as the slice lacks it, click each choice's button the frame after its input opens (no `wait`/`pause` round trip, whose landing frame follows the wall clock) and emit their own events with `H.emit`; an emitted event's `t` and `frame` are the harness's, so a value of that name is overwritten.
- A wrapper installed from `every` is missing from a new Lua state until the end of its first frame, so a call the reset's script makes then (a `SceneOpen` in the next scene's script) is seen from the old state (its `LoadScript`) or the new state's first `every` instead.
- Main-thread gdb breakpoints only; worker-thread breakpoints break gdb's step-over.

### Getting comparable frames

- Idle phases: `private/oracle/harness/idle_pins/` reads the exe's random idle times and speeds at a chore's start for a run to take ([testing](testing.md) "Idle phases").

- Align on chore time, not frame numbers or total game time (loads take different frame counts).
- An S2 capture of a frame RenderDelay holds repeats the last drawn picture (the render thread renders its last frame again): a camera cut inside a dialog exchange shows 5–6 frames after its key, CameraCutDetector.lua's `RenderDelay(4)` and the holds after it. The port's S2 captures show held frames the same way, and `debug_run.dart` writes them to `held.txt`. [ORACLE2 ep201 Beacon Town Alley]
- An S2 debug start runs on the oracle's current save slot, the last new game's: its previous season (Start Now's exampleGameSave39) and its slot values (Jesse's armour, "Jesse Armor Choice") come from whichever run made it, so pin a slot value both runs read on both sides. [ORACLE2 ep201 Order Hall Treasure Room, Cave of Wonders Return]
- Random idle phases and particle spawns come from the exe's never-seeded generator: take the port's idle controller times from a capture and set them in the exe with `ControllerSetTime` and `ControllerSetTimeScale` before comparing.
- Step across camera cuts at the route's dt: S1's light-rig cut detector goes by camera speed, so a coarse step can miss a cut the player's game saw.
- Run an S1 comparison at the port's fixed dt from the scene's start (`pause`, `dt 0.033333335`, `resume 0.033333335` after `SceneIsActive`), not at the wall clock until the key chore: the light-rig composer turns `lightrig_rig` only on cuts it detects and within its clamps, so the frames before a checkpoint decide its lighting.
  Ep102 Nether Transition w/Axel (`cs_arrival_1` 7.3–8.8 s) and Ep105 Jungle Fortress Night (`fightHordeCombatSetup` 2.6 s) light Jesse's and Axel's faces from another side, and Jesse's face lavender, when the exe runs at the wall clock to the chore; stepped at 1/30 s from the debug start, the exe's rig turns as the port's (yaw quaternion (0, 0.797, 0, 0.604) in the Nether, (0, −0.733, 0, 0.680) in the jungle) and the frames match (`$MCSM_DATA/evidence/s1sweep2/axel/e102_axel_fixeddt.png`, `e105/e105_night_fixeddt.png`). [ORACLE ep102 cs_arrival_1, ep105 fightHordeCombatSetup]
- Long ambient chores keep running while a dialog waits: make the choice when the reporter did and set the ambient chore's time to the dump's.
- Subtitles are off in the oracle prefixes' prefs; turn them on (`GetPreferences()["Enable Subtitles"] = true`) for choice-screen frames.
- To show a forced chore's camera while a dialog holds its own, copy the chore camera onto the active camera every frame from `Callback_OnPostUpdate`.
- Male Jesse: `PlayerChoice_Set(4)` after the project switch.
- Reaching a moment: jump a dialog with `thread 'Dialog_Run("<scene>.dlog", "<node>")'`, use objects with `Navigate_PathToAndUseAgent`, walk into triggers with `AgentPathToAgent`, auto-play QTEs and struggles from a post-update callback (the swamp free-run recipe), pick choices by text from `H.choices()`.
- `waitframes` needs an explicit timeout for long waits; a chore that plays as a master cut has no resource name in `AgentGetControllers`, so wait on a marker frame instead.

### What not to trust it for

- WARP-exact pixels (DXVK rasterises differently).
- The first wall-clock seconds after a scene start (fades and async loads follow the wall clock): hold a few seconds before comparing.
- Audio positions (no sound device; FMOD follows the wall clock, so fixed-dt positions drift); measure with `dt 0`.
- Windows-only behaviour; for these, and for WARP pixels, a Windows VM is the tie-breaker, and the report says why it was needed. None is set up now (VM 1 and VM 3 are deleted; VM 2 is the build VM): such a question needs a copy of VM 2's install first.

## How to check it

- After a harness change: a treehouse debug start, a choice and an event stream, compared with the previous run's state and frames (two runs of one moment are identical apart from the launch's frame count, total time, heap pointers and the order of the scenes open at start).
- Try a harness build from a folder of links to the install with the test DLL (`MCSM_WINE_GAME`, see `private/oracle/wine/README.md`), never by replacing the shared DLL while other instances may start.
- `private/oracle/wine/parity/` holds the VM-to-Wine parity cases.

## Open items

- S2 harness: no `pad`, no `visible` events, no gdb scripts yet; a ±1-level residue in 3 of 300 frames at 1/60 s.
- S1 oracle questions still open are marked `[INF]` in the formats docs.

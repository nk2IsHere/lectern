# The Wine exe oracle

The real S1 GameApp.exe (the same no-ASLR copy as VM 1) runs under Wine + DXVK
straight on the Linux workstation, on the RTX 4060 Ti, with the harness DLL
from `../harness/` in its folder. No VM: the game starts in ~2 s, a hang is
a PID to kill, and it runs at real-GPU frame rates (~100 fps at the menu).
`dart tools/oracle/harness.dart` talks to it with `MCSM_ORACLE=wine` (or
`--oracle=wine`); everything else in `../harness/README.md` applies.

The Mac-side scripts and `harness.dart` reach the workstation through
`MCSM_WS_HOST` (its ssh alias) and `MCSM_WS_ROOT` (the project's directory on
it; the oracle lives in `$MCSM_WS_ROOT/agents/winecle`, or `MCSM_WINE_DIR`),
read from the environment or the private config (`private/config/*.env`, via
`tools/toolchain/private_env.sh` and `../machine_config.dart`); without them
they stop with a message naming what is missing. `wine-oracle.sh` itself, on
the workstation, takes its directory from `MCSM_WINE_DIR` (the Mac side
passes it) or from where it is deployed (`<dir>/bin/`).

## Three instances

Up to three oracles run side by side, one per agent slot.
`MCSM_WINE_INSTANCE=1|2|3` (default 1) picks one, for `wine-oracle.sh`, the
Mac-side `*.sh` here and `harness.dart` alike:

| instance | prefix | Xvfb | harness port | logs, pids |
|---|---|---|---|---|
| 1 | `prefix/` | `:77` | 7879 | `logs/`, `run/` |
| 2 | `prefix2/` | `:78` | 7880 | `logs2/`, `run2/` |
| 3 | `prefix3/` | `:79` | 7881 | `logs3/`, `run3/` |

Each prefix has its own wineserver, registry, DXVK cache, saves and prefs
(VM 1's, copied in by `setup`) and `C:\mcsm\oracle\harness` (captures, harness
log). The game install is shared: `prefix2|3/drive_c/mcsm/oracle/s1` link to
instance 1's, which is read-only (`chmod -R a-w`). The game never writes
there except crash minidumps (`<guid>.dmp` in its working folder, seen after
the winedbg kills of 2026-10-29); those now fail quietly. `deploy.sh` makes
the folder writable only for the DLL's rename. `wine-oracle.sh setup` (with
`MCSM_WINE_INSTANCE=n`) builds another instance's prefix from scratch in ~25 s.

Agents take an instance with `data/work/coordinator/winelock.sh <name>
<cmd…>`: it takes the first free one (one lock per instance: `wine.lock`,
`wine2.lock`, `wine3.lock`), exports `MCSM_WINE_INSTANCE` and
`MCSM_ORACLE=wine` to the command, and waits while all three are busy.

Checked 2026-10-29 with three games running at once (instance 1 an agent's
live session, 2 and 3 running `parity/instance-check.txt` together): states
at the treehouse blocker chore's 3.33 s identical to a solo run (414 agents,
63 chores) and the frames byte-identical, each game on its own port, display,
prefix and save files. Each game takes ~460 MB of RAM and ~120 MB of VRAM;
the load stayed ~3.2 (16 threads) and the GPU at ~30 %.

Overview, parity results and what not to trust it for:
`docs/memory/reference-exe-oracle.md` ("Wine oracle").

## Layout (workstation, `$MCSM_WS_ROOT/agents/winecle/`, HDD only)

| path | what |
|---|---|
| `prefix/` | instance 1's Wine prefix (win64, WoW64; instances 2-3: `prefix2/`, `prefix3/`). `drive_c/mcsm/oracle/s1` = a copy of `$MCSM_WS_ROOT/s1` with `GameApp.exe` patched like `vm/noaslr.ps1` (sha256 `d2eca099…5849`, the VM's hash; original kept as `drive_c/mcsm/oracle/GameApp.orig.exe`), and the harness as `s1/d3d9.dll`. The same `C:\mcsm\oracle\…` paths as the VM, so harness scripts work unchanged. |
| `prefix/drive_c/mcsm/dxvk/dxvk_d3d9.dll` | DXVK 3.1.1's 32-bit d3d9 (release tarball, sha256 `40565b4a…e608`), renamed: see "Why DXVK has another name" |
| `prefix/drive_c/users/nik/Documents/Telltale Games/s1` | the game's prefs and saves, copied from VM 1 (`vmdocs/`, 2026-10-29): Render Quality 0, 1024×768 window, **Enable Subtitles false** (the port's prefs default to true), the VM's save slot |
| `bin/` | `wine-oracle.sh`, the gdb scripts, `xkey.py`, `d3d9_frame.py` (copied by `deploy.sh`, by rename) |
| `logs/` | `game.log` (Wine's stderr), `GameApp_d3d9.log` (DXVK), `gdb-*.log`, `hang-*.txt`, `rdc/` |
| `tools/xvfb/` | Xvfb 21.1.22 unpacked from Ubuntu's `xvfb` .deb (`dpkg -x`, nothing installed system-wide) |
| `apitrace/`, `apitrace-linux/` | apitrace 14.0 win32 (wrapper) and Linux (dump) release builds |
| `renderdoc/` | RenderDoc 1.46 Linux release (see "RenderDoc" for why it can't capture this game) |

Versions: Wine 11.0 (WineHQ `wine-stable`, `/opt/wine-stable/bin`; WoW64 mode,
no 32-bit host libraries), DXVK 3.1.1, NVIDIA 610.43.02, Xvfb 21.1.22,
apitrace 14.0, RenderDoc 1.46, gdb 17.1.

Prefix settings (registry, HKCU\Software\Wine): `DllOverrides` d3d9=native
(our proxy), d3dx9_43=native and d3dcompiler_43=native (the June 2010 DLLs
from the game's own `__redist`, as the VM has them installed), mscoree and
mshtml off; `Drivers` Audio="" (no audio device: FMOD falls back to its
no-sound output, as in the VM) and Graphics=x11 (never Wayland). The prefix's
user folders are real folders, not Wine's default links into the workstation account's home
(`wine-oracle.sh` refuses to start if one is a link again).

## Display

The game draws into its own Xvfb on `:77` (1280×800, like the VM's desktop),
never on the user's GNOME displays `:0`/`:1`. DXVK renders on the RTX and
presents into the Xvfb window through NVIDIA's X11 present path; the harness
reads frames from the back buffer in the game, so nothing needs to be
visible. Other options looked at: a second Xorg on the NVIDIA card needs
`nvidia_drv.so` (not installed; its package would pull a newer driver than the
running 610.43) and root; gamescope's headless backend isn't installed.
Xvfb + NVIDIA Vulkan works, so it stays.

## Use (from the Mac)

```
tools/oracle/wine/deploy.sh        # build the harness DLL, copy it and bin/ up
tools/oracle/wine/start.sh         # (re)start the game: ~2 s to the first frame
                                   # (MCSM_WINE_INSTANCE=2 tools/oracle/wine/start.sh: instance 2)
export MCSM_ORACLE=wine
dart tools/oracle/harness.dart status
dart tools/oracle/harness.dart debug-start Minecraft101 "Forest Treehouse"
dart tools/oracle/harness.dart run tools/oracle/harness/scripts/treehouse-choice.txt
tools/oracle/wine/stop.sh
```

The client reaches the DLL with `ssh -W 127.0.0.1:7879 $MCSM_WS_HOST`, or
connects straight to 127.0.0.1:7879 when it runs on the workstation.
`restart`, `recover` and `fetch` go to `wine-oracle.sh` and the prefix's
C: drive instead of the VM. Port 7879 (`MCSM_HARNESS_PORT`) keeps it apart
from anything on 7878.

`deploy.sh` replaces the DLL every instance loads at its next start. To try a
harness build without that, make a folder of links to the install's files
beside the test `d3d9.dll` and start with `MCSM_WINE_GAME=<folder>
wine-oracle.sh start` (a copy of `wine-oracle.sh` in your own directory,
`MCSM_WINE_DIR` and `MCSM_WINE_INSTANCE` set as the lock gave them).

## Why DXVK has another name

The game loads d3d9 twice: the import (our proxy, from its folder) and
`LoadLibrary("d3d9.dll")` for D3D9Ex (docs/formats/telltale/engine-api/frame.md
"The main loop and the render thread"). Once any other module
called `d3d9.dll` is loaded (DXVK in system32, or apitrace's real DLL), Wine
answers that LoadLibrary with it, and the game talks to DXVK past the harness
(seen 2026-10-29: `Found C:\windows\system32\d3d9.dll for d3d9.dll`). So the
proxy loads DXVK from `MCSM_HARNESS_REAL_D3D9` (`C:\mcsm\dxvk\dxvk_d3d9.dll`),
and under Wine it doesn't forward `D3DPERF_*` calls before the game's
`Direct3DCreate9Ex` (d3dx9 asks `D3DPERF_GetStatus` at load; the answer is 0,
as d3d9's with no profiler attached).

Two more Wine-only fixes in the DLL: vtable patches fall back to
VirtualProtect (Wine's WriteProcessMemory doesn't lift read-only pages), and a
vectored handler ends winedbg's break-in thread, which Wine 11's WoW64 starts
at a cut-off 64-bit address (below).

## Debugging

**gdb, through winedbg's gdb proxy.** Ubuntu's `ptrace_scope` is 1, so
`gdb -p` can't attach to the game (it isn't gdb's child). `winedbg --gdb`
needs no ptrace: Wine's debugger API runs through wineserver, and winedbg
serves the gdb remote protocol. `wine-oracle.sh gdb <script.gdb> [s]` (Mac:
`tools/oracle/wine/gdb.sh`) starts `winedbg --gdb --no-start --port <free>`
on the game's Windows pid, runs `gdb -batch -ex 'set architecture i386' -ex
'target remote …' -x <script>` and logs to `logs/gdb-<name>.log`; after the
timeout gdb gets SIGINT, which stops the game and runs the rest of the script
(delete the breakpoints, detach).
- `gdb/vis.gdb` = `vm/vis.cdb`: breakpoints on Agent::SetVisible and
  AgentHide's hidden test, printing the agent name (MSVC string at
  ecx+0x28), the value at [esp+4] and the ebp return chain (a return address
  in the property flush, as in the VM log).
- The scripts name exe addresses as `{{name}}` (S1's data file in
  `../harness/exes/`); `gdb.sh` and `deploy.sh` expand them with
  `../exe_names.py` on the way up.
- `gdb/rq.gdb` = `vm/rq.cdb`: the Render Quality block, memory only.
- `gdb/hang.gdb`: every thread's backtrace and the main thread's registers.
- gdb notes: registers are 32-bit (`$ecx`, `$esp`); cast before arithmetic
  on `$esp`/`$ebp` (`(unsigned int)$ebp`); user-command arguments split at
  spaces (pass a `$var`); `x/i` decodes as i386.
- **The break-in bug:** attaching starts a thread at the 64-bit ntdll's
  DbgUiRemoteBreakin (0x6fffffc10d6c); the 32-bit side gets 0xffc10d6c and
  faults there when the debugger lets it run, which killed the game on every
  detach (WINEDEBUG=+seh). The harness's vectored handler ends that thread
  (`wine: ended a debugger break-in thread` in harness.log).
- winedbg's stub listens on all interfaces (INADDR_ANY in gdbproxy.c) until
  its one connection; gdb connects within a second.
- **Never kill an attached winedbg**: Wine kills the debuggee with it
  (kill-on-exit). Interactive `winedbg <pid>` with `--file` commands hung
  under WoW64; use the gdb proxy.

**apitrace (D3D9 calls).** `MCSM_WINE_APITRACE=1 wine-oracle.sh start` puts
apitrace's d3d9 wrapper (renamed `C:\mcsm\apitrace\d3d9_trace.dll`) between
the harness and DXVK (`APITRACE_FORCE_MODULE_PATH=C:\mcsm\dxvk\x32`, a
folder: apitrace appends `\d3d9.dll`) and records to
`C:\mcsm\oracle\harness\trace\GameApp.trace` (treehouse load + 1,437 presents:
80 MB). Then, on the workstation:
```
AT=$A/apitrace-linux/apitrace-14.0-Linux/bin/apitrace
$AT dump --call-nos=yes --color=never GameApp.trace > dump.txt
python3 -I $A/bin/d3d9_frame.py dump.txt -2 --shaders > frame.txt
```
`d3d9_frame.py` prints one frame's draws in order with their render targets,
depth surface, viewport, shaders (by creating call, with `--shaders` their
disassembly), vertex declaration, textures per sampler and render-state
changes (the treehouse frame: 317 draws/clears, 74 shaders). The render
thread presents on its own clock, also while the game is paused, so a trace
has many presents per game frame. Harness frame captures go through the
wrapper too and show up in the trace.

**RenderDoc: does not work with this game under Wine (yet).**
`MCSM_WINE_RENDERDOC=1 start` loads RenderDoc 1.46's Vulkan layer and `rdc`
presses F12 on `:77` with `xkey.py` (XTEST). But the game is 32-bit: Wine's
WoW64 Vulkan needs VK_EXT_map_memory_placed to map memory below 4 GB, the
layer doesn't pass that extension on (`Cannot export WOW64 memory without
VK_EXT_map_memory_placed`, `vkMapMemory2KHR returned mapping 0x7a48… does not
fit 32-bit pointer`), DXVK's mappings fail with VK_ERROR_OUT_OF_HOST_MEMORY
and the device is never created. apitrace covers the D3D9 side; RenderDoc
can't capture D3D9 directly on Windows either.

**Logging.** `WINEDEBUG` (default `-all`; e.g. `err+all,warn+seh`, `+loaddll`,
`+module`, `warn+vulkan`) goes to `logs/game.log`; `DXVK_LOG_LEVEL`
(default `warn`; `info` lists the device, swapchain and formats) to
`logs/GameApp_d3d9.log`; the harness to `C:\mcsm\oracle\harness\harness.log`.
Set them in front of `wine-oracle.sh start`.

**Hangs.** The client's hang check works as with the VM (`GAME HUNG at frame
N … run recover`, exit 3). `recover` (or `wine-oracle.sh recover`) saves a
backtrace of every thread to `logs/hang-<time>.txt` (hang.gdb through
winedbg; a Lua `while true do end` shows the main thread inside the Lua VM),
kills the game by PID and starts it: ~15 s in all, the
restart itself 1.3–2 s. `bt` takes the backtrace without restarting.

## Safety

- `wine-oracle.sh` kills only the game PID it finds by this prefix
  (`WINEPREFIX` in `/proc/<pid>/environ`, argv[0] `C:\…\GameApp.exe`),
  never by name; the user works on this machine.
- Always run Wine through `wine-oracle.sh` (`wine-oracle.sh wine <args>`): a
  bare `wine` uses `~/.wine` and the user's Wayland session.
- `xkey.py` refuses `:0`/`:1`.
- Nothing from the game or the prefix goes into git.

## Subtitles are off in the oracle

The prefs copied from VM 1 have "Enable Subtitles" false, so the oracle's
frames show no subtitle and GameDialog.lua keeps the dialog choices and their
timer bar 0.7 units (about 37 px of a 576 px screen) lower than with subtitles
on, where the port's default prefs have them (docs/formats/engine-api.md "The
dialog choice layout"). For a frame to compare with the port, turn them on
through the game's own pref after the debug start:

```
lua 'GetPreferences()["Enable Subtitles"] = true return "on"'
```

Subtitle.lua's key callback enables them (the choice block moves on the next
frame when a choice is up). Don't SavePrefs: the prefix keeps its prefs.

The S2 prefix's prefs have it false as well (checked at the treasure room's
debug start); the S2 harness sets it true whenever its Lua loads
(`harness_s2.lua`), so S2 runs show subtitles and place the dialog choices as
a fresh install and the port do.

## S2: the fourth slot (`season2/`)

S2's Minecraft2.exe (x64, D3D11) runs the same way with the S2 harness (`../harness/season2/`, built as `d3d11.dll`), in its own place: `$MCSM_WS_ROOT/agents/winecle-s2/` (the S2 survey's prefix, moved there 2026-11-02; `prefix/`, `logs/`, `run/`, `bin/wine-oracle-s2.sh`), Xvfb `:90`, harness port 7890. Two more instances run beside it in `winecle-s2-2/` and `winecle-s2-3/` (copies of the first, Xvfb `:89+n`, port `7889+n`); `MCSM_WINE_INSTANCE=n` selects one for these scripts and `harness.dart`, and the Wine lock's `--s2` hands out whichever is free. It never touches S1's prefixes, displays or ports. Design: `docs/superpowers/specs/2026-11-02-s2-harness-design.md`.

| path (in the prefix) | what |
|---|---|
| `drive_c/mcsm/s2/` | `Minecraft2.exe`, its DLLs (copied from `$MCSM_WS_ROOT/s2`), `Archives` → a link to `$MCSM_WS_ROOT/s2/Archives` (read-only use), and the harness as `d3d11.dll` |
| `drive_c/mcsm/dxvk/dxvk_d3d11.dll` | DXVK 3.1.1's x64 d3d11, renamed for the same reason as S1's d3d9 (`MCSM_HARNESS_REAL_D3D11`); DXVK's x64/x32 d3d11, dxgi, d3d10core also sit in system32/syswow64 with `native` overrides |
| `drive_c/users/nik/Documents/Telltale Games/s2/` | the survey's prefs and save slot (it went through the S1-import prompt and the Jesse picker; this save's S1 choices: "Episode 103 - Chose Magnus" true, "Episode 101 - Build Choice" Enderman) |
| `drive_c/mcsm/oracle/harness/` | harness.log; captures and event logs go here (`C:\mcsm\oracle\harness\…`) |

```
tools/oracle/wine/season2/setup.sh      # only for a new prefix (the moved one exists): wineboot, DXVK, game copy
tools/oracle/wine/season2/deploy.sh     # build the S2 DLL, copy it and wine-oracle-s2.sh up
tools/oracle/wine/season2/start.sh      # (re)start the game: ~4 s to an advancing frame
export MCSM_SEASON=2               # harness.dart then talks to port 7889 + MCSM_WINE_INSTANCE
dart tools/oracle/harness.dart debug-start Minecraft201 "Treasure Room Intro"
tools/oracle/wine/season2/status.sh | stop.sh | recover.sh
```

Agents take it with `data/work/coordinator/winelock.sh --s2 <name> <cmd…>` (lock `wine-s2.lock`; exports `MCSM_ORACLE=wine MCSM_SEASON=2`). `wine-oracle-s2.sh` exports `MCSM_HARNESS_SEED=1793318400` unless set: the harness pins `RandomSeed(0)`'s clock seed (and the clock-seeded particle and audio generators) so launches repeat; `MCSM_HARNESS_SEED=0` gives the real clock. The game's process shows as `Minecraft2.exe` in `ps` (x64 Wine rewrites argv[0]); the script matches it by that and by the prefix in its environment, never by name alone.

Not there yet for S2: gdb scripts (64-bit `winedbg --gdb` works: `set architecture i386:x86-64`, `target remote`, `thread apply all bt`, and the game survives the detach), apitrace, `pad`.

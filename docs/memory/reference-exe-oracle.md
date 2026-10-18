---
name: reference-exe-oracle
description: The exe oracle — the real S1 GameApp.exe running in the Windows VM (mcsm-win) under cdb; how to start it, drive it to a scene with the shipped debug menu, log values at traced addresses, and detach safely
type: reference
---

Built 2026-10-18 (user: "you can try doing something on workstation"). The real game answers open questions from its own values. Results go in docs/formats tagged [ORACLE].

**What works**
- The GOG S1 build (101 2015-RC 2016.05.17) runs in the VM `mcsm-win` (docs/memory/reference-linux-workstation.md). It reaches the menu and plays scenes with sound off. Rendering is D3D9 on the Microsoft Basic Render Driver (WARP), since the VM's display is the VirtIO GPU display-only driver. About 25 fps with breakpoints attached; window 1024×768 on a 1280×800 desktop.
- Install: `C:\mcsm\oracle\s1`, a local copy of `/mnt/storagelinux/mcsm/s1` (6.38 GB). It never leaves the VM; nothing from it goes into git. `__redist` VC++ 2010 x86 and DirectX June 2010 are installed.
- **ASLR:** GameApp.exe has DYNAMICBASE (DllCharacteristics 0x8140) and loaded at 0xcd0000. `vm/noaslr.ps1` clears the flag in the VM copy only (original kept as `GameApp.orig.exe`), so it loads at 0x400000 and **traced VAs are run-time addresses**.
- **The shipped debug menu works**: F1 opens it (the DebugMenu resource set is enabled in the GOG build). The main menu shows Projects → Minecraft101…108, ChoreTraining, Sandbox. Each episode page has a button per scene, plus "Cutscenes: On" and "Jesse: Female 1" (the debug default is female Jesse; our port uses male). F1 inside a scene opens the current episode's page directly.

**One VM per agent (user, 2026-10-18).** Three copies of the same Windows install, each its own container on the workstation: `mcsm-win` (VM 1: SSH 127.0.0.1:2222, RDP 3389, console 8006, 24 GB / 12 cores, disk `/mnt/storagelinux/mcsm/windows/storage`), `mcsm-win2` and `mcsm-win3` (SSH 2223/2224, RDP 3390/3391, console 8007/8008, 6 GB / 5 cores each, disks in `windows/vm2|vm3/storage`). The tools pick one with `MCSM_VM=1|2|3` (`tools/oracle/_vm.sh`: port 2221 + n, staging dir `/mnt/storagelinux/mcsm/oracle<n>` on the workstation). Give each agent its own VM; a copy starts with the game not running (`boot.sh`). Copying a VM: stop it (`docker stop -t 180`), `cp --sparse=always` its storage (~50 MB/s, 72 GB used), remove `windows.mac` from the copy, `docker run` with new ports; the copies share VM 1's SSH host key (add `[127.0.0.1]:<port>` to the workstation's known_hosts).

**Tools** (`tools/oracle/`, run from the Mac; everything goes through `ssh home-workstation` → VM SSH on 127.0.0.1:2222)
- `setup.sh`: one-time setup. Copies the install, uploads `vm/*` to `C:\mcsm\oracle`, registers the scheduled tasks, installs the redists and clears ASLR.
- `vm.sh '<powershell>'`: runs a command in the VM (sent as -EncodedCommand, so no quoting problems). `put.sh <files>` copies files to `C:\mcsm\oracle`.
- `boot.sh`: restarts the game and clicks through to the Ep101 debug page (title → "Not Now" → F1 → Projects → Minecraft101, window moved to (−8, −31)). `do.sh "click x y;key 70;sleep 500;movewin -8 -31;focus"` sends input in the desktop session (scheduled task `oracle-input`, SendInput-style mouse_event/keybd_event). `getshot.sh out.png` takes a desktop screenshot.
- `run.sh <name>.cdb "<input>"`: attaches cdb (task `oracle-cdb`, `cdb -pd -p <pid> -cf C:\mcsm\oracle\<name>.cdb`), plays the input, detaches, and fetches `<name>.log`.
- Harness scripts in `vm/`:
  - `blocking.cdb` (+ `bv3.cdb`, `mixout.cdb`): logs every BlockingValue compose at 0x9e5426 whose T rotation is (0,0,0,0): T, the 0x4c mixer entry with its weights, and the composed value. When the absolute weight is > 0 it follows that mixer (0x9ed610) to its return and dumps the output.
  - `locinfo.cdb` (+ `loc.cdb`): every Location Info callback 0x4ebfa0 — agent, node, old/new parent, the LocationInfo (agent name, transform), and the node's local transform before and after.
  - `zq.cdb` (+ `bv4.cdb`, `mixout2.cdb`): like `blocking.cdb`, but catches any T rotation shorter than unit (all |components| < 0.5, so zero and interpolated-from-zero T's too).
  - `zexp.cdb` / `zexp2.cdb` (+ `bv5.cdb` / `bv6.cdb`, `mixout3.cdb`): injection experiments. They overwrite one BlockingValue's composed rotation for 30 frames (zero, or halved) and log its mixer output.
  - `firsthit.cdb` (+ `locfh.cdb`, `ctl_frame.cdb`): follows the two agents a chore attaches to a named node (`obj_Zombie01_combatAnchor` here) through attach and release, and dumps their local transforms and parents every frame after the release. The per-frame dump runs from the PeekMessageW hook: after attaching, copy `ctl_frame.cdb` over `ctl.cdb`.

  - `vis.cdb` (+ `visah.cdb`, `vissv.cdb`): logs every `Agent::SetVisible` (0x4edb90: agent name, the value, a short return-address chain; callbacks come from the flush 0x42d460, AgentHide's from 0x7838fa) and AgentHide's hidden test (0x7838e9: agent name, `hide`, the agent's +0xb0). Reached the Ep102 tunnel end with "Nether Transition w/Axel" from a fresh `boot.sh` (a "Ghast Fight" button sets `1Nether Transition - Fight started`, which persists until a reboot).

  - `fmodcalls.cdb` (+ `ft_*.cdb`): GameApp.exe's own FMOD Studio calls, at its import thunks 0xb4da.. (a breakpoint on fmodstudio's exports also traps FMOD's internal calls, thousands a second, and the game crawls): getEventByID in the channel play path (0x9d9cb0, channel = edi − 0xd4), createInstance (out = channel + 0xd8), start, setVolume, getParameter/setValue, stop, setPaused, set3DAttributes, bus fader/mute. `fmodcalls.py <log> <slice>` names the events and prints a timeline.
  - `ghq.cdb` (+ `ghqcp.cdb`, `ghqloc.cdb`, `ctl_ghq.cdb`; `fix-ghastqte`, 2026-10-19): sets the fixed frame step (float at 0xdd3d00 = 1/30, bow's find) so chore time advances 1/30 s per frame whatever the debugger costs; logs every Lua `ChorePlay` (0x76bd30) whose first argument is a string (`CP tick=… "<chore>"`; a handle argument prints `tag=45`), which shows a script's UI chores (QTE Show/Succeed/Fail) in order; and catches agents by their **own** name at the `Scene: Location Info` callback (0x4ebfa0, name at agent+0x28) during the scene load, so any agent's node can be dumped every frame (`F`, then `A`/`B` node+0x1c: quaternion, then translation). Attach it before pressing the debug-menu button. Long key/click sequences go up as `input.txt` with `put.sh` and run through the `oracle-input` task (an inline `do.sh` sequence that long overflows the encoded command), with shots taken meanwhile, so presses don't stop for the shots.
  - On a freshly copied VM the first `oracle-shot` run can take >15 s (PowerShell compiling its Add-Type); `getshot.sh` then fetches the staging dir's old shot. Run the task once by hand first. The game's logos can take over 25 s there too.
- `dt.sh <seconds>`: fixed frame dt (0xdd3d00, read by the frame tick 0x5ab110 instead of wall time when > 0; 0 restores). `dt.sh 0.001` is slow motion (WARP at ~25 fps plays 0.025 game s per wall second), so `seq.sh` shots ~2.9 s apart land ~0.07 game s apart, and Lua/QTE timing follows game time. Reset it with `dt.sh 0` before leaving the VM.
- `peek.sh <file.cdb>`: a non-invasive cdb (`-pv`, `vm/cdbpv.ps1`) runs a script that ends with `q`: searches, dumps, dialog-jump patches; no breakpoints, nothing to detach.
- `findagent.sh <name> [start len]`: live Agent objects by name (engine-api.md "Agent and Node layout"); agents are re-created when a scene restarts (death → "Click to continue"), so find them again after that. `chain.sh <agent> "<input>"`: per-frame log of the agent's node chain (`vm/ctl_chain.cdb`).
- The frame counter is `dwo(0xdd3ce8)`; a PeekMessageW hook guarded by it (`.if (dwo(0xdd3ce8) == @$t15) { gc }`) runs once per frame.

**Rules learned the hard way**
- **Replace ctl.cdb in one step.** `run.sh` writes the stop script to a temp file and swaps it in with ReplaceFile (`[IO.File]::Replace(tmp, ctl, [NullString]::Value)`: PowerShell's `$null` becomes "" there, an illegal path): a plain copy left ctl.cdb missing for a moment, the PeekMessageW breakpoint ran it then, and cdb stopped at its prompt with the game frozen (2026-10-18).
- **Never kill cdb while it is attached.** Its int3 bytes stay in the game's code, and the game crashes later (we saw `hlt` at 0x9e542d). Detach by copying `ctl_stop.cdb` over `ctl.cdb`: a breakpoint on `user32!PeekMessageW` runs `ctl.cdb` every frame, and the stop version does `bc *; .logclose; .detach`. `run.sh` does this. DebugBreakProcess plus stdin did not work.
- cdb scripts run via `$$><` are joined into one line with `;`. A trailing `qd;` is a syntax error, so use `.detach` on the last line. Nested quotes break when PowerShell passes them to a native exe, so put cdb commands in script files (`-cf`), never on the command line.
- **Windows Defender quarantines a PowerShell screenshot loop** (CopyFromScreen in a loop, flagged as `HackTool:PowerShell/EmpireGetScreenshot`; it also deletes the scheduled task). Take shots with `shot.ps1` one at a time (about one every 2.4 s through `schtasks`); don't try to get around the scanner.
- Only one debugger can attach. If an old cdb is stuck, the game is tainted: kill both (VM PIDs only) and `boot.sh`.
- **cdb numbers are hex by default**: in `.if (@$t1 > 40)` the 40 is 0x40 = 64. Write decimal as `0n40`.
- Floats: `df addr Ln`. Write a float with `ed addr <hex bits>`. The tick counter at `dwo(0x7ffe0320)` counts 15.6 ms ticks, not ms.
- The game window resets to its default position on an episode switch, so run `movewin -8 -31` again before clicking by coordinates.

**Reaching a moment**
- Debug-menu buttons plus input. The Ep102 ghast fight is won by right click (sword), then a click every 0.45 s; that reaches `cs_getinCart`.
- **`patchjump.sh <from crc> <to crc>`** does the patch below in one go (search, check the following qword, `eq`), through a non-invasive cdb; write 64-bit values as `0x…` (PowerShell eats the backtick). Run it with no invasive cdb attached: during one it held the game about 3 minutes (2026-10-19, VM 3). Ep102 magnusCourtyard: `f8c2bc0d7e1e4289` (cs_setupFreeWalk1) → `4f2b9465a6c268b4` (cs_surviveAxel) jumps from the opening to the free-walk setup's successor, but the game then stalled on the opening credits shot.
- **Skip ahead by patching a dialog jump in memory.** Once the scene is running, find the target node name's crc64 (from the slice's flow JSON) with `s -q 10000000 L?10000000 <crc>` in a non-invasive cdb (`cdb -pv`). The jump nodes are the hits followed by `00000001'00000001`; the node's own name is followed by `...00000004`. Then `eq <hit> <crc of the node you want>`. The jump must execute after the patch: the dlog is reloaded (new addresses) on every scene start, and a patch to freed memory crashed the game once.
- Loose files do **not** override archive contents. A patched `.dlog` dropped in `Archives\` was ignored.
- **Wall ticks are not chore time.** Calibrate on events the data fixes (a contribution step, a blocking key reached, a clip's end), not on an attach callback: property keys hold their first value before it, so a `Scene: Location Info` keyed at 1.3 s fires when the chore starts. Frames under the debugger take 47–94 ms, which makes QuickTimeEvent.lua slow the scene to about 0.9 after any QTE (engine-api.md "QTE slow motion"); the per-frame step of a mover at known speed gives the game's dt.
- `ctl_*.cdb` per-frame scripts must not dereference a null pointer: the error aborts the script before `gc`, and the game freezes at PeekMessageW. Guard every `poi()` chain with `.if`/`.for`.

**Answered so far** (docs/formats):
- narrative.md: BlockingValue T only touches the absolute slot, so a zero-rotation T on an additive mover is inert. The mixer normalises the absolute rotation; (0,0,0,0) becomes identity (injection experiment).
- engine-api.md: a released transient Location Info snaps to the fallback's `mInitialLocalTransform`, and Jesse and Zombie01 hold that snap in the frames after Wilderness `cs_firstHit_1`.
- narrative.md "Measured mover handovers": the getinCart cart jump and the Witherstorm path in saveGabriel both play at the data's chore times, frame for frame as the port does (the first reading, "0.35 s / 1.4 s later than the port", came from the wrong time base).
- Combat input: left click attacks and right click switches weapon (`do.sh "click x y"` / `"rclick x y"`). Waiting out the Ep102 ghast fight kills Jesse ("You died!").

**Ep102 Axel branch (2026-10-18, `fix-axel`)**
- The debug button "Nether Transition w/Axel" does play the Axel branch (it sets `Episode 101 - Chose Ellie` false: Axel in the cart, the "Stay focused, Axel" choice, cs_axelArrival, netherAxel_1/2, exitAxel_9). Jesse stays female: the "Jesse: Female 1" button calls `PlayerChoice_Switch`, which returns at once because `IsDebugBuild()` is false in the GOG build. Jesse's look doesn't matter for scenery checks.
- `seq.sh <n>` takes n shots one at a time (about 2.3 s apart) named by the VM's TickCount, so they line up with a cdb log's ticks. Fetch them through the workstation with scp.
- `movev.cdb` (+ `mv.cdb`) logs every `<texture> - Move V` write (0x69e510: instance, old and new value bits, tick). Flipbook instances are told apart by their time windows against the shots. Lava and water flipbooks write too: over 100 instances in the Nether.
- Reference frames and the Move V log: `data/reference/oracle/ep102-axel/` (gitignored).

**Render Quality (2026-10-18, `fix-renderquality`)**
- `rq.cdb` dumps the render quality state with no breakpoints and detaches: the level (`[0xdec370]+0x68`), the feature masks, the platform masks, the caps word `[0xdd9060]`, the AA prefs (`[0xdd3d74]`, `[0xdd3d78]`), the render-target records around the DOF targets (0xe1fbe0) and the post chain's source target (0xe04bd4). The scheduled task sometimes doesn't start on the first `schtasks /run`; run the steps of `run.sh` by hand and check `rq.log`. A detached cdb stays at `NoTarget>`; stopping that one (it is no longer attached) is safe.
- To run the game at another Render Quality: `tools/oracle/setpref.dart` writes a copy of the VM's prefs.prop with the key set; back up `Documents\Telltale Games\s1\prefs.prop` (kept as `C:\mcsm\oracle\prefs_orig.prop`), copy the new one over it, `boot.sh`, and restore the original afterwards (the game rewrites prefs.prop at start). The VM's prefs are back to the original (level 0).

**Ep102 bow combat (2026-10-18, `fix-bow`)**
- "Ghast Fight w/Axel" starts at the sword phase (`timer_catchGhast`); its fireballs kill Jesse in about a minute without deflects. Patching the dialog's four `timer_catchGhast` jumps (crc 8b7219edc8e69e7f; the hits followed by `00000001'00000001`) to `cs_startCombat` (e09c1f91b16c461b) with `peek.sh` makes "Click to continue" after a death go to the bow phase: the `cs_startCombat` cutscene with a QTE (press A, 0x41), then the combat with the bow equipped (the HUD's large icon is the weapon right click switches **to**). The bow phase also kills Jesse after a while.
- **The debug start has no arrows.** WeaponRanged.lua falls back to WeaponMelee when `Inventory - Arrow` is 0, and Episode.lua gives arrows only for the Ep101 logic "Crafted Bow" (3) or "Crafted Arrows" (4). In the debug start the held bow idles low at the hip (bow node at y 0.88, nearly static) and a held left click never draws: it is the melee weapon there. So the exe's ranged bow (draw, hold, aim) still needs a start with arrows (set the Ep101 logic before the episode loads, or play Ep102 from a save that crafted the bow).

**Next questions for the oracle:**
- What moves Jesse and Zombie01 2–4 ticks after the second Wilderness release (no Location Info callback): combat Lua or ChoredMovement.
- KeyframedValue<Transform> interpolation from a zero key (`cs_enterIvor_1`, Backstage after free walk).
- Mixer group weights (0x9ecb30) with several groups below full weight.
- Per-frame values for any remaining INFERRED rule (look-at, walk animator).

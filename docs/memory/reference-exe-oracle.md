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

**Tools** (`tools/oracle/`, run from the Mac; everything goes through `ssh home-workstation` → VM SSH on 127.0.0.1:2222)
- `setup.sh`: one-time setup. Copies the install, uploads `vm/*` to `C:\mcsm\oracle`, registers the scheduled tasks, installs the redists and clears ASLR.
- `vm.sh '<powershell>'`: runs a command in the VM (sent as -EncodedCommand, so no quoting problems). `put.sh <files>` copies files to `C:\mcsm\oracle`.
- `boot.sh`: restarts the game and clicks through to the Ep101 debug page (title → "Not Now" → F1 → Projects → Minecraft101, window moved to (−8, −31)). `do.sh "click x y;key 70;sleep 500;movewin -8 -31;focus"` sends input in the desktop session (scheduled task `oracle-input`, SendInput-style mouse_event/keybd_event). `getshot.sh out.png` takes a desktop screenshot.
- `run.sh <name>.cdb "<input>"`: attaches cdb (task `oracle-cdb`, `cdb -pd -p <pid> -cf C:\mcsm\oracle\<name>.cdb`), plays the input, detaches, and fetches `<name>.log`.
- Harness scripts in `vm/`:
  - `blocking.cdb` (+ `bv3.cdb`, `mixout.cdb`): logs every BlockingValue compose at 0x9e5426 whose T rotation is (0,0,0,0): T, the 0x4c mixer entry with its weights, and the composed value. When the absolute weight is > 0 it follows that mixer (0x9ed610) to its return and dumps the output.
  - `locinfo.cdb` (+ `loc.cdb`): every Location Info callback 0x4ebfa0 — agent, node, old/new parent, the LocationInfo (agent name, transform), and the node's local transform before and after.

**Rules learned the hard way**
- **Never kill cdb while it is attached.** Its int3 bytes stay in the game's code, and the game crashes later (we saw `hlt` at 0x9e542d). Detach by copying `ctl_stop.cdb` over `ctl.cdb`: a breakpoint on `user32!PeekMessageW` runs `ctl.cdb` every frame, and the stop version does `bc *; .logclose; .detach`. `run.sh` does this. DebugBreakProcess plus stdin did not work.
- cdb scripts run via `$$><` are joined into one line with `;`. A trailing `qd;` is a syntax error, so use `.detach` on the last line. Nested quotes break when PowerShell passes them to a native exe, so put cdb commands in script files (`-cf`), never on the command line.
- Only one debugger can attach. If an old cdb is stuck, the game is tainted: kill both (VM PIDs only) and `boot.sh`.
- Floats: `df addr Ln`. The tick counter at `dwo(0x7ffe0320)` counts 15.6 ms ticks, not ms.
- The game window resets to its default position on an episode switch, so run `movewin -8 -31` again before clicking by coordinates.

**Answered so far** (docs/formats): BlockingValue T only touches the absolute slot, so a zero-rotation T on an additive mover is inert (narrative.md); a released transient Location Info snaps to the fallback's `mInitialLocalTransform` (engine-api.md).

**Next questions for the oracle:** a zero-rotation T over a non-additive clip (Ep102 Nether Transition `gameplay_chooseWeapon_5`: the weapon prompt needs the right input); Jesse/Zombie01 after the firstHit release in Wilderness (does a Mover or chore move them away from the snap?); per-frame values for any INFERRED rule (look-at, mixer group weights 0x9ecb30, walk animator).

# Plan: the player on Linux and Windows

Spec: `docs/superpowers/specs/2026-10-17-players-linux-windows-design.md`. Branch `fix-players` (from sp4 9a19a5f, then 2eb9a31).

## Steps

1. **Runners.** `flutter create --platforms=linux,windows` (3.47.7) into `apps/mcsm_player`; Flutter GPU + Impeller on; the unattended window (R1); the `mcsm/cursor` channel; Windows `MCSM_LOG_FILE`. Build in the workstation's container (`tool/linux/Dockerfile`) and the Windows VM.
2. **The look on GLES.** Build the shader bundles for the GLES backend, fix what doesn't compile or link, capture the treehouse D1 (10.53/40 s) and an Ep101 replay, compare with the Mac's Metal frames.
3. **Readback.** Check `--capture`, F12 and F6 on GLES; gpu_smoke reads back the player's way.
4. **Runs.** Linux x64 (container, llvmpipe) and Windows x64 (VM, WARP): D1 capture, an Ep101 route replay with captures, a real-time run with sound through cpal; arm64 build-only (CI).
5. **Simulation maths** (R5): `packages/mcsm_math`, tan/asin/acos + sweep, every game/look call site, flutter_scene P9, luac's `^` folding; before/after on the Mac and across OSes.
6. **Scripts, README, CI** (R7, R8).

## Results

### Builds

- **Linux x64:** stock engine and the patched engine (`/mnt/storagelinux/mcsm/engine`, out `host_release`) both build and run; the D1 capture is byte-identical between them (frames, events, audio).
- **Windows x64:** stock engine and the patched engine (`C:\mcsm\engine`, out `host_release`), VS 2022 Build Tools 17 / MSVC 14.44, Rust 1.88.0 (installed by rustup in the VM). The D1 capture is byte-identical between the two engines; the patched engine's ANGLE program cache (patch 0005) wrote 89 programs, and the capture took 32 s cold, 29 s warm.
- **What broke and why:**
  - `tt_*` shader bundles at GLSL ES 1.00 next to flutter_scene's 3.00 vertex stages: "all shaders must use same shading language version", the first frame aborted (R2).
  - In a container, Flutter runs build hooks with a filtered environment (no `RUSTUP_HOME`): rustup found no default toolchain. The image links `/root/.rustup` (and the run's `$HOME/.rustup`) to the toolchain.
  - GTK's `gdk_screen_get_width/height` are deprecated (warnings are errors in the template): the monitor's work area instead. MSVC's `_wgetenv` likewise: `GetEnvironmentVariableW`.
  - PowerShell 5 turns a native program's stderr into error records and stopped `play.ps1` mid-`flutter pub get`, which left a package half-extracted in the pub cache. Native commands now run through `cmd /c`.
  - `robocopy /MIR` followed `windows/flutter/ephemeral/.plugin_symlinks` into the pub cache and emptied `flutter_soloud-5.2.0` there on every build ("Error when reading …flutter_soloud.dart"). `/XJ` and `ephemeral` excluded (the Linux rsync excludes `ephemeral/` too).
  - `jni_flutter 1.0.4+1` (path_provider_android 2.3, pulled in by flutter_soloud → path_provider) doesn't compile against jni 1.1.0; every desktop plugin registrant imports it and only the Windows build compiled it. `path_provider_android` is held at 2.2 (no jni) in the player's overrides.
  - Windows paths: `--slice=C:\…` became the scene name whole (`split('/')`), and `joinPath` made `/C:/…`. Path arguments and `MCSM_DATA` are turned to forward slashes on Windows (Dart's file APIs take them); `joinPath`, `dirOf`, the bank, clip, material and look-file name helpers take either separator and keep a drive root. Directory listings already used `uri.pathSegments`.

### The look on GLES (treehouse D1, 1280×720)

| | events.jsonl | audio.wav | frame 10.53 s | frame 40 s |
|---|---|---|---|---|
| Linux llvmpipe vs Mac Metal | identical | identical | 25.8 % of pixels differ, 97.5 % of those by ≤ 2 levels, 221 px > 16 | 17.9 % differ (most of it the subtitle's font) |
| Windows WARP vs Mac Metal | identical | identical | 7.7 % differ, 87 % of those ≤ 2, 141 px > 16 | 5.4 % (the font) |
| Linux vs Windows | identical | identical | 21.6 % | 16.6 % |

- **What differs:** ±1–2 levels across lit surfaces (the GPUs' float rounding in the look's shaders) and single pixels along silhouettes and alpha-tested leaf edges (rasterization and texture-LOD derivatives at triangle edges). No offset, flip or depth error: Y-flip, the [−1, 1] clip depth and sRGB handling all came out right through Impeller's GLES backend, and the glow pass contributes nothing to the difference (`--glow=off` gives the same statistics).
- **The placeholder overlay's text** uses the platform's default font (SF on macOS, DejaVu Sans on Linux, Segoe UI on Windows). Only the treehouse-only slice draws that overlay; the Ep101 slice draws the game's own fonts (identical everywhere).

### Readback

`--capture`, F12 and the F6 recorder all work on GLES: they draw the Flutter GPU texture into a `Picture` and read that. `Texture.asImage().toByteData()` straight on a Flutter GPU texture returns zeros on GLES (stock and patched engines alike); gpu_smoke now reads back through a picture and gets its pixel right on Linux (llvmpipe, stock engine: `SMOKE pixel [10, 200, 30, 255] ok`).

### Converting on Linux

`mcsm slice s1 --episode=Minecraft101` runs on Linux (2 min, 21,624 converted, 0 failed). Two things made its output differ from the Mac's, both fixed:
- **symbols.json's key order** followed a recursive directory listing, whose order is the file system's (ext4 and APFS differ). The listing is sorted now; the content was the same.
- **1,742 animation clips** differed in the last bits of their bone-adjustment quaternions: mcsm_convert's `bone_adjust.dart` used dart:math's `acos`/`sin`/`cos`. Now mcsm_math's. Apple's arm64 libm was the one that differed: after the change the Mac produces what Linux produced before, so **re-slicing on an arm64 Mac changes those 1,742 clips** (by an ulp or so in each adjusted quaternion).

After both fixes the whole Ep101 slice (35,082 files) is byte-identical between the Mac and Linux.

### An Ep101 replay (run 20261015-185315's route from its save, captures at 300/1130/1445 s)

- **events.jsonl (15,179 lines) and audio.wav (69.4 M frames, 1,446 s): identical** on the Mac (arm64), Linux x64 and Windows x64.
- **route_bench fingerprint** of the whole route (to 2,792 s): identical Mac vs Linux, before the maths change and after it.
- **Found on the way: captures raced texture swaps.** A swapped texture (the game's `Shader*` overrides: Reuben's black eye at 1130 s, a townsperson's outfit) loads asynchronously, and a capture showed it or not depending on load speed: the Mac's capture at 1130 s showed neither, Linux's both. Captures now wait for pending swaps (`LookBinding.settleTextures`), as they already did for runtime agents and texts.

### Simulation maths

- New package `packages/mcsm_math` (libm.dart moved from mcsm_audio, which re-exports it) + `tan`, `asin`, `acos`; `SIM_SWEEP` 0xaa1dd63e80aaa7f4 = the Rust libm crate's (dmath.rs test) on the Mac.
- **Changed to it:** mcsm_runtime (2 files), mcsm_chore (6, plus `quatAxisAngle` for vector_math's `Quaternion.axisAngle`), mcsm_look (5), mcsm_game (10), mcsm_lua (the `math` library, `^`, `ldexp`, number parsing), mcsm_particles, mcsm_look_scene (outline, exposure), the player's world text, flutter_scene P9 (projection, sRGB of mips and constants, LOD, near fit, slerp), and luac's constant folding of `^` (luaconf.h `luai_numpow` → the crate's pow with the VM's fast paths).
- **What changed on the Mac:** nothing measurable. The D1 capture (frames, events, audio) and the full Ep101 route fingerprint are byte-identical before and after on arm64; the Lua compiler's corpus, test suite and 2,811 snippets stay byte-identical to the oracle. Apple's libm does differ from fdlibm on a few percent of random inputs (decision-portable-float), but none of those inputs reached a visible or logged value in these runs (most results go through float32).
- **Linux before the change already matched the Mac** on the whole Ep101 route; the change makes that a property of the code rather than luck of the inputs.

### Real time with sound

- **Linux (container):** 25 s of the treehouse with `--audio=on` through cpal → ALSA → PulseAudio's null sink: 0 underruns, audio clock 23.5 s over 25 s of run (startup). ALSA's own `null` device is unpaced (25 s of play consumed 1,484 s of audio), so the container uses PulseAudio.
- **Windows (VM):** the VM has no sound device: the native mixer finds no output, the Dart mixer's fallback (flutter_soloud) failed too (its path_provider call has no Windows implementation registered), and the player used to stop there. It now plays on silent with a warning. 25 s of the treehouse in real time: frame gaps median 31 ms (WARP), the F6 recorder wrote 23 frames, the run trace and events as on the Mac. cpal's WASAPI output itself is only built and unit-tested on Windows (CI), not heard.
- **Logging on Windows:** `MCSM_LOG_FILE` is written by the player's `log` (Dart). Reopening the C runtime's stdout in the runner didn't work: flutter_windows.dll keeps its own streams, and `FlutterDesktopResyncOutputStreams` points them at the console, which also swallowed the output a parent process redirected.
- **A test-setup trap, not a product bug:** sources copied into the VM by tar kept old timestamps, and robocopy keeps them, so MSBuild didn't recompile the runner for several builds (the Dart side was rebuilt). Touch the sources after copying them in that way; a git checkout has fresh timestamps.

### arm64

Build-only in CI (`.github/workflows/player.yml`: ubuntu-24.04-arm, windows-11-arm). Not run: no arm64 machine.

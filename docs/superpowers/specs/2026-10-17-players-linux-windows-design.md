# The player on Linux and Windows

Status: decided 2026-10-17; built 2026-10-17; the renderer moved to Vulkan by default with the mcsm8 engine (2026-10-26/27).

## Decision

Decided 2026-10-17: `apps/mcsm_player` builds and plays on Linux and Windows (x64 played, arm64 build-only), on the stock or the patched engine, and the game computes the same bits on every OS and CPU, so captures and `route_bench` fingerprints compare across machines.

Rulings:

- **Runners are the `flutter create` templates**, changed only where the player needs it (Flutter GPU, the unattended window, the cursor channel, a log file).
- **One portable maths library for everything that feeds game state, the event log, audio or a frame:** `packages/mcsm_math` (a Dart port of the Rust `libm` crate), not the platform's C maths; the exe's own MSVC maths is reproduced by neither side, fdlibm is the documented common baseline.
- **What may differ per platform is the GPU's own arithmetic:** frames are compared (same cut, poses and objects; pixel statistics reported), not required to be equal; events and `audio.wav` must be identical.
- **Linux runs in a container** on a Linux host, so a run never opens a window or plays sound on a desktop; real-GPU runs are separate and explicit.

Alternatives considered: copying macOS's transparent unattended window (rejected: a layered window over ANGLE's swap chain is a risk for no gain); the platform C maths (rejected: Apple's libm differed from the others).

## Current design

- **Runners:** `apps/mcsm_player/linux` (GTK) and `windows` (Win32) with Flutter GPU on.
  - Unattended window: `--capture`, `--background=on` or `MCSM_BACKGROUND=1` give a small window (480×270 or `--window=WxH`) that never takes focus.
  - `mcsm/cursor` warps the pointer (X11 and Win32; a no-op on Wayland).
  - `MCSM_LOG_FILE=<file>` on every OS (a Windows GUI program started from a task or SSH has no console).
  - No sound device: the player plays silently with a warning.
- **Renderer:** Impeller on Vulkan where a Vulkan device works (mcsm8 engine), else GLES (ANGLE on Windows); `MCSM_RENDERER=gles` forces GLES.
  Every GL shader bundle is built at GLSL ES 3.00 (mcsm_look_scene's hook), because a GL program links only shaders of one language version.
  Captures, F12 and the frame recorder read back through a `Picture`, which works on every backend.
- **Audio:** the native mixer's `cpal` device (WASAPI, ALSA); the Dart mixer pushes into the same device.
- **Container:** `apps/mcsm_player/tool/linux/Dockerfile` (Ubuntu, GTK, Rust, Xvfb with Mesa llvmpipe, PulseAudio as ALSA's default device so the mixer runs in a paced callback; ALSA's own `null` device is unpaced).
- **Scripts:** `tool/linux/play.sh` and `tool/windows/play.ps1` mirror the macOS `play.sh` (own build mirror under `$MCSM_DATA/work/`, the patched engine when fetched, `MCSM_LOCAL_ENGINE=off` for stock, `--build-only`).
- **Portable maths:** mcsm_runtime, mcsm_chore, mcsm_look, mcsm_game, mcsm_lua (the scripts' `math`, `^`, number parsing), mcsm_particles, mcsm_look_scene, mcsm_convert and flutter_scene's render path (patch P9) use mcsm_math; `sqrt`, `floor`, `round`, `abs`, `min`, `max` stay dart:math (exact everywhere).
  A slice converted on Linux is byte-identical to one converted on a Mac.
- **Result:** the treehouse D1 and an Ep101 replay give identical `events.jsonl` and `audio.wav` on macOS arm64, Linux x64 and Windows x64.
- **CI:** `.github/workflows/player.yml` builds the release player on Linux and Windows (x64 and arm64) and runs mcsm_math's sweeps; CI is paused, so Linux and Windows changes are checked by hand on those machines.
- **Open:** arm64 is build-only; machine-specific run recipes are in the private notes.

## Links

- docs/areas/engine.md, docs/areas/player.md
- docs/memory/decisions.md (portable float, Vulkan on desktop)
- docs/superpowers/specs/2026-10-26-mcsm8-vulkan-desktop-design.md, docs/superpowers/specs/2026-10-16-native-mixer-design.md
- Code: `apps/mcsm_player/linux`, `apps/mcsm_player/windows`, `packages/mcsm_math`, `third_party/flutter_scene/PATCHES.md`

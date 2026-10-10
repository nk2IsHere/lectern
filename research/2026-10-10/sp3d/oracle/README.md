# SP3d audio oracle: the game's FMOD 1.06.02 under CrossOver

This is a dev-only reference renderer. It plays an FMOD Studio event with S1's own `fmod.dll` / `fmodstudio.dll` (1.6.2 build 63981, 32-bit) and writes a WAV, so that `mcsm_audio`'s renders can be compared against the original mix maths. Everything game-derived stays off-repo: the bottle, the DLLs, the banks and the renders.

## Setup

`research/2026-10-10/sp3d/oracle/setup.sh` does the following:
1. Creates the CrossOver 26.3 bottle `mcsm-fmod` (template `win10_64`; 32-bit runs on WOW64) under `CX_BOTTLE_PATH=/Volumes/mcsm-toolchain/bottles`.
2. Puts python.org's **32-bit embeddable Python 3.11.9** in it (SHA-256 `daf24de7…4189`, cached on the drive).
3. Copies the game's DLLs and the harness.
4. Extracts the banks with our own `mcsm cat`.

## Render

```sh
export CX_BOTTLE_PATH=/Volumes/mcsm-toolchain/bottles
/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine --bottle mcsm-fmod \
  'C:\mcsm\py\python.exe' 'C:\mcsm\render_event.py' 'C:\mcsm\out\sword.wav' 2 \
  'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_swing_swish_wood' \
  'Master Bank.bank' 'Master Bank.strings.bank' 'Common.bank' [--param=name=value]
```

**What `render_event.py` does:**
1. `FMOD_Studio_System_Create(…, 0x00010602)`.
2. Sets the low-level output to `WAVWRITER_NRT` (5), at 48 kHz stereo.
3. `Initialize`, with the studio flags ALLOW_MISSING_PLUGINS | SYNCHRONOUS_UPDATE, and the output file as extra driver data.
4. Loads the banks.
5. `GetEvent` → `CreateInstance` → set parameters → `Start`.
6. Calls `Update` once per 1024-sample block.

The DLLs export stdcall, so the harness uses `ctypes.WinDLL`.

## First result (2026-10-10)

The sword swish renders non-silent: 48 kHz, 16-bit stereo PCM, peak 0.39.
- The WAV starts with about 4.6 s of pre-roll. In NRT mode the writer mixes during bank and sample loading, before the event starts. Align by onset when comparing, or preload sample data before `Start` (still to do).
- **Still to do:** programmer sounds (voice lines through `event:/Langs/Character 2D`) need a create-programmer-sound callback via ctypes `WINFUNCTYPE`.

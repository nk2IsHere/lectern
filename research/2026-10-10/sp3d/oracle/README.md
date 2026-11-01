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

## Options

- `--param=name=value` sets a parameter before the start.
- `--at=seconds:name=value` sets it at that time after the start, and prints the timeline position at that moment.
- `--repeat=N --gap=seconds` starts N instances.
- `--trace` prints the playback state and timeline position every second.
- `--realtime` paces updates at real time. **Streamed waveforms need this:** in pure NRT the stream thread starves and the output is silent, even with `FMOD_INIT_STREAM_FROM_UPDATE`.
- `--snap=path@name=value` starts a snapshot first.
- `--programmer=<file>` gives programmer instruments a sound (a voice line). In 1.06 the callback bits are 8 = create and 16 = destroy.

`render_3d.py` plays one event while moving it and the listener through a list of segments (event position, listener position/forward/up per line; the event's forward and up are zero, as GameApp.exe sends them, unless `--fwd=unit`) and prints `is3D` and the automatic parameters' values per segment. `render_pan.py` plays a looping mono or stereo signal through the low-level PAN DSP with its 3D position data (a 0x124-byte `FMOD_DSP_PARAMETER_3DATTRIBUTES_MULTI`, one listener) and the 3D parameters per segment. Render a second pass with every segment at a fixed reference position and compare segment by segment: FMOD's scatterers are deterministic between runs, so the ratio is the gain (2026-10-16: `fmod-bank.md` "3D events").

`render_dsp.py` plays a WAV through one low-level DSP (`--f/--i/--b/--d` set parameters, `--sidechain` keys a compressor). A channel stops its DSP when its sound ends, so pad test signals with silence to keep tails. `compare.py` reports level, 50 ms envelope correlation and spectral centroid against our renders.

The harness loads the event's sample data before the start, but FMOD also mixes blocks while banks load. Align renders by content (cross-correlate against the converted waveforms), not by the printed `start_sample`.

## Measurements (2026-10-10)

The results are recorded in `docs/formats/fmod-bank.md` (tag O).

| Question | Event | Result |
|---|---|---|
| Transition quantization | `mus_autoChickenFarm`, Stop Trigger at 7 trigger times | (2,4) = 2 beats; lookahead 0.459–0.502 s |
| Automation interpolation | the same, `track 1 vol` 1 / 0.75 / 0.5 | UI units, then the fader MAP |
| Curve shape | `AMB_templeHubInterior`, `Location` 0–1 (both tracks separated by least squares) | (e^{7st} − 1)/(e^{7s} − 1) |
| Random pitch | `Fol_chest_creak_open_RAND` ×12 | ±value % of 48 st |
| Random volume | `Bush_Rustle_multi` ×16 | dB |

Also noted for the mixer: a stereo music stem through `bus:/Music/Original` → `bus:/Music` → `bus:/` arrives 3.0 dB below its summed bus volumes, likely the pan DSP's law.

## First result (2026-10-10)

The sword swish renders non-silent: 48 kHz, 16-bit stereo PCM, peak 0.39.
- The WAV starts with about 4.6 s of pre-roll. In NRT mode the writer mixes during bank and sample loading, before the event starts. Align by onset when comparing, or preload sample data before `Start` (still to do).
- **Still to do:** programmer sounds (voice lines through `event:/Langs/Character 2D`) need a create-programmer-sound callback via ctypes `WINFUNCTYPE`.

## No dialogs on the Mac (2026-11-01)

The scripts end with `os._exit` after FMOD is released and turn Windows error boxes off: python.exe used to crash at exit ("R6025 - pure virtual function call" as FMOD's DLLs unloaded), and CrossOver showed the CRT's dialog on the user's screen while they played. Prefer the workstation's Wine for renders when the user is around: copy `py/`, the DLLs, the script and the banks to a folder under `/mnt/storagelinux/mcsm/agents/<you>/` and run `wine-oracle.sh wine 'Z:\mnt\storagelinux\…\py\python.exe' 'Z:\…\render_event.py' …` inside `winelock.sh` (its Xvfb, never a user display; fix-ep107b's `data/evidence/ep107b/oracle/fmod_ws.sh`).

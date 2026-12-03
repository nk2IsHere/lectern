# FMOD 1.06 audio oracle

A dev-only reference renderer: it plays FMOD Studio events, sessions or single DSPs through S1's own `fmod.dll` / `fmodstudio.dll` (1.6.2 build 63981, 32-bit) and writes a WAV, so that `mcsm_audio`'s renders can be compared with the original mix maths.
The facts it measured are in `docs/formats/telltale/fmod-bank.md` and `docs/formats/telltale/sound-runtime.md` (tagged as oracle results there).
Everything game-derived stays off-repo: the bottle, the DLLs, the banks and the renders.

## Setup

`setup.sh [bank…]` builds the CrossOver bottle `mcsm-fmod` (template `win10_64`; 32-bit runs on WOW64) under `$CX_BOTTLE_PATH`.
It puts python.org's 32-bit embeddable Python 3.11.9 in it (cached under `$MCSM_DATA`), copies the game's DLLs and `render_event.py`, and extracts the banks with `mcsm cat`.
The same files run under plain Wine on the Linux workstation (`tools/oracle/wine/`), which is preferred when the Mac is in interactive use: no dialog can reach its display.

## Scripts

- `render_event.py <out.wav> <seconds> <event path> <bank>… [options]`: creates the Studio system for 1.06 (`0x00010602`), sets the output to `WAVWRITER_NRT` at 48 kHz stereo, loads the banks, starts the event and updates once per 1024-sample block.
  Options: `--param=name=value`, `--at=seconds:name=value`, `--repeat=N --gap=s`, `--trace`, `--realtime` (streamed waveforms need it: in pure NRT the stream thread starves), `--snap=path@name=value`, `--programmer=<file>` (voice lines; in 1.06 the callback bits are 8 = create, 16 = destroy).
- `render_3d.py`: one event moved with the listener through segments; prints `is3D` and the automatic parameters per segment.
- `render_pan.py`: a looping signal through the low-level PAN DSP with its 3D attributes per segment.
  Render a second pass at a fixed reference position and compare segment by segment: FMOD's scatterers are deterministic, so the ratio is the gain.
- `render_dsp.py`: a WAV through one low-level DSP (`--f/--i/--b/--d` parameters, `--sidechain`).
  A channel stops its DSP when its sound ends, so pad test signals with silence to keep tails.
- `dspbuf.py`: prints FMOD 1.06's default DSP buffer and software format (what GameApp.exe gets: it never calls `setDSPBufferSize`; docs/formats/telltale/sound-runtime.md "Latency").
- `compare.py`: level, 50 ms envelope correlation and spectral centroid against our renders.

Session replays (a capture's bridge commands) use `research/2026-10-18/session-oracle/render_session.py`; polyphony checks use `research/2026-10-18/fmod-leftovers/render_poly.py`.

## Pitfalls

- The DLLs export stdcall: use `ctypes.WinDLL`.
- FMOD mixes blocks while banks load, so a render starts with pre-roll; align by content (cross-correlate against the converted waveforms), not by the printed `start_sample`.
- The scripts end with `os._exit` after releasing FMOD and turn Windows error boxes off: python.exe crashed at exit as FMOD's DLLs unloaded.

## Run

```sh
"$CX/wine" --bottle mcsm-fmod 'C:\mcsm\py\python.exe' 'C:\mcsm\render_event.py' 'C:\mcsm\out\sword.wav' 2 \
  'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_swing_swish_wood' \
  'Master Bank.bank' 'Master Bank.strings.bank' 'Common.bank'
```

`$CX` is CrossOver's `bin` directory (`/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin`).

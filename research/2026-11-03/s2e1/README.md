# FMOD 1.09.04 render oracle (S2e)

**Question.** What do S2's FMOD Studio 1.09 banks sound like through the game's own `fmod64.dll` / `fmodstudio64.dll`, DSP by DSP and event by event, so that `mcsm_audio` and the native mixer can match them?

**Answer.** A non-game harness renders offline and deterministically: 64-bit embeddable Python under Wine loads S2's DLLs, outputs `NOSOUND_NRT` at 48 kHz stereo (one 1,024-frame block per update) and keeps the final mix as float32 through a read-callback DSP at the head of the low-level master channel group.
FMOD's random seed is pinned through `FMOD_ADVANCEDSETTINGS.randomSeed`, so a seed repeats bit for bit.
The facts it measured are in `docs/formats/telltale/fmod-runtime.md` ("FMOD 1.09 (S2)").

**Files.**
- `fmod109.sh` (Mac) and `fmod109-ws.sh` (workstation): deploy, upload banks (`mcsm cat`), run a script, fetch its outputs. The harness lives in `C:\mcsm\fmod109` of the S2 oracle's prefix (a Wine 11 prefix is 1.3 GB, the workstation's disk is small) and runs only inside the coordinator's Wine lock; an S1 instance of the lock runs it in that instance's prefix through a link.
- `fmod109.py`: the shared part (systems, the capture DSP, the seed, WAV I/O); a 5.1 master capture is folded to stereo as the output stage does.
- `render_dsp.py`: a generated signal (impulse, per-channel noise, sines, sweeps) through one low-level DSP, input and output saved; `--raw` keeps the master's 5.1, `--wavwriter` FMOD's own 16-bit output.
- `render_event.py`: a Studio event (parameters, timed changes, 3D position, repeats, snapshots, mix events, a programmer sound); `--realtime` paces the first seconds for streamed waveforms.
- `event_info.py`: isOneshot, length, 3D and parameters as FMOD reports them. `dsp_info.py`: every built-in DSP's parameter table from the DLL.
- `batch.py` runs a list of renders in one Wine process; `lists.py` writes the lists of each study.
- `dsp109_fixture.py`: the test's fixture from the renders' archive.
- `fit_mbeq.py`, `fit_matrix.py`, `channels.py`, `compare.py`: the analyses (biquad fits, static mix matrices, 5.1 channel levels, ours against the oracle).

**Run.**
```sh
L=data/work/coordinator/winelock.sh
research/2026-11-03/s2e1/fmod109.sh deploy
research/2026-11-03/s2e1/fmod109.sh bank "Master Bank" "Master Bank.strings" Common "201 Music" 201
python3 research/2026-11-03/s2e1/lists.py mbeq > /tmp/mbeq.txt
research/2026-11-03/s2e1/fmod109.sh in /tmp/mbeq.txt
$L s2e1 research/2026-11-03/s2e1/fmod109.sh run batch.py mbeq.txt
research/2026-11-03/s2e1/fmod109.sh pull "$MCSM_DATA/evidence/s2e1/oracle/dsp.zip"
```
The renders are kept as one archive, `dsp.zip`; the analyses read a folder, made with `python3.14 -I research/2026-12-02/evidence/evidence_zip.py extract <zip> <folder>`.
`python3.14 -I dsp109_fixture.py <dsp.zip> packages/mcsm_audio/test/fixtures/dsp109_oracle.json` writes the multiband EQ renders' outputs that `mcsm_audio`'s `test/dsp109_test.dart` compares with, after checking each input against the signal the test makes.
Our side of an event comparison: `dart run packages/mcsm_audio/tool/render_event.dart <slice> out.wav <seconds> <event> [--also=<mix event>] [--voice=<file>]`, then `python3 compare.py <oracle dir> <our dir>`.

**Pitfalls.**
- Streamed waveforms open on FMOD's loader thread, which non-real-time updates outrun: render with `--realtime`; FMOD then starts the stream eight blocks late, so compare with the lag `compare.py` finds.
- The objectpan DSP renders silence on an output without objects.
- Scripts leave with `os._exit` after releasing FMOD and turn Windows error boxes off.

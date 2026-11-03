# S2e: S2's audio on FMOD 1.09's terms

Status: approved roadmap row S2e ([roadmap](2026-11-02-s2-roadmap-proposal.md)): "The treasure room's mix matches the 1.09 oracle".
No product question is open: fidelity decides every ruling below, and the one choice of output (a stereo device) is S1's.
Done when every DSP, instrument and strip format S2's 14 banks use plays in both mixers as FMOD 1.09.04 plays it, checked per DSP against a 64-bit 1.09 render oracle, and every event of the treasure room's stretch renders through our engine as through the oracle; S1's mix stays bit for bit as it was.

## What 1.09 adds that S2's banks use

The survey named four things (channelmix, objectpan, multiband EQ, timelocked multis).
`packages/fmod_bank/tool/inventory.dart s2` over all 14 banks (S1's 30 for comparison) found more, and the biggest is not a DSP:

| Item | S2 uses | S1 | Before S2e |
|---|---|---|---|
| 5.1 strips (input layout 6) | 22 of 27 mixer buses; 60 tracks, 34 master tracks, 704 input buses | none | played as stereo |
| Surround PANs with a 5.1 target (mode 2, "Output Speaker" 6) | 760 (+1 3D) | none (stereo targets) | the stereo pan law |
| Multiband EQ (DSP 36) | 6 events, 9 buses | none | unsupported |
| Channel mix (DSP 33) | 6 buses | none | unsupported |
| Object pan (DSP 35) | 7 Ep205 events | none | unsupported |
| Compressor Linked off (1.09 parameter 6) | 1 bus | none | linked only |
| Timelocked multis | 197 in 150 events | none | unsupported |
| Left trim (INST) | 187 placements | none | ignored |
| Timelocked loop count −1 | 1,459 singles | none (5 async) | made the event non-one-shot |
| Timelocked waveform shorter than its box | 4 placements | 50 (repeat to fill) | always repeated |
| Lowpass at 22 kHz (the "LowPass CutOff" default) | 1,168 lowpasses | bypassed in 1.06 | bypassed |
| Quad strips (layout 4) | 2 tracks | none | stereo (left open) |

Everything else S2 uses (lowpass, highpass, three-EQ, limiter, compressor, SFX reverb, echo, tremolo and distortion as built-ins, sends, AHDSR and random modulators, scatterers, nested and snapshot instruments, auto-distance parameters) is S1's, at S1's parameter indices (1.09's DSP tables, read from the DLL, keep 1.06's indices and add new ones at the end).

## R1. The render oracle

- A non-game harness, like S1's: 64-bit embeddable Python under Wine runs S2's `fmod64.dll` / `fmodstudio64.dll` (research/2026-11-03/s2e1).
- Output NOSOUND_NRT at 48 kHz stereo, one 1,024-frame block per update; a read-callback DSP at the head of the low-level master keeps the final mix as float32, and the 5.1 master is folded to stereo as the output stage does (checked against FMOD's own 16-bit WAV writer).
- `FMOD_ADVANCEDSETTINGS.randomSeed` pins FMOD's random draws: a seed repeats bit for bit, so random events compare by seed and statistics.
- It lives in `C:\mcsm\fmod109` of the S2 oracle's prefix (a Wine 11 prefix costs 1.3 GB and the workstation's disk is small) and runs only inside the coordinator's Wine lock; an S1 instance of the lock runs it in that instance's prefix through a link, so it seldom waits for the one S2 slot.
- Scripts: `render_dsp.py` (a generated signal through one low-level DSP, 5.1 raw capture, FMOD's wavwriter), `render_event.py` (an event with parameters, positions, repeats, mix events, a programmer sound, a DSP type bypassed), `event_info.py`, `dsp_info.py`, `batch.py`, the study lists and the analyses.

## R2. 5.1 strips in both mixers

FMOD Studio mixes S2's buses in 5.1 and folds the master to stereo at the output; the mix only matches if we do the same.

- A strip runs in 5.1 when it is a 5.1 bus or an S2 event strip whose format is 5.1; otherwise it is stereo (or dual-mono) as before, so S1 never takes the new path.
- An S2 event strip whose layout is 5.1 runs in the widest format of what feeds it (its instruments' waveforms and the strips under it), computed once per event (`EventFormats`) and written into the native model, so both mixers agree without duplicating the analysis.
- A stereo signal enters a 5.1 strip as FL and FR; dual-mono at the mono-to-stereo gain; a 5.1 signal into a stereo strip is folded as the output stage folds.
- A strip whose chain holds a surround PAN runs stereo up to it and 5.1 after it.
- 5.1 forms: the multiband EQ and channel mix per channel; the compressor sums six channels; the limiter takes the loudest; the per-channel DSPs (filters, three-EQ, echo, distortion) run 5.1 as three stereo pairs through twins of themselves; a 5.1 bus's own PAN passes the signal; the SFX reverb's silent setting (wet and dry at −80 dB, as `bus:/Reverb` stores it) is silence, any other setting is reported.
- The player hands 5.1 outputs to the mixer beside the stereo ones; the master's 5.1 is folded to stereo.
- The native mixer preallocates every 5.1 buffer and twin when it builds a strip; nothing on S1's path changes per sample.

## R3. The new DSPs (maths in formats/telltale/fmod-runtime.md "FMOD 1.09 (S2)")

- Surround panning onto 5.1: VBAP points, arcs cut at the speakers and weighted by span, stereo distributed and discrete, the LFE rule, traced in `fmod64.dll` and checked on 79 oracle matrices.
- Multiband EQ: RBJ biquads in TDF2, Q roots for the higher orders, Q-less shelves, 0 dB bypass, a one-block coefficient glide.
- Channel mix: per-channel gains with a 64-sample ramp.
- Object pan: silent, as on an output without objects.
- The compressor's unlinked mode: each channel detected and compressed alone [I: as the limiter's].
- The lowpass keeps filtering at 22 kHz in a 1.09 bank (1.06 bypassed it there), found by the treasure room's combat sound.
- Snapshots blend the channel mix's and the multiband EQ's dB gains in linear gain, as S1's dB parameters [I].

## R4. Instruments

- A timelocked multi picks an entry each time its box is entered and plays it as a timelocked single.
- The left trim starts a timelocked waveform that far in.
- A 1.09 bank's timelocked waveform plays once on a longer box unless it loops (`EventBank.fills`, from the bank's format version); 1.06's repeat stays for S1.
- A 1.09 bank's looping timelocked single leaves its event one-shot (Telltale's stop and volume rules read isOneshot); S1's rule is unchanged.

## Acceptance

- Per DSP: every multiband-EQ type at seven settings within 3e-5 of the oracle (impulses), five-band bus and event settings within 1e-4 (noise, FMOD's float32), the surround matrices within 2e-4, the channel mix's gains and ramp exact; tests in `mcsm_audio` (the render comparison runs when the oracle's renders are on the drive).
- Per event: each event the treasure room plays from its debug start to the first choice (the S2 harness's sound events: music, ambience, the nine mix events, voice, footsteps, combat and body hits, the chicken, UI) through our engine and the oracle, with the mix events running; deterministic events within the oracle's float32 (residual −40 dB or better past their first block), random ones within one standard deviation over eight seeds.
- Parity: both mixers bit-identical on the treasure room's every event (native_parity) and on S1's sessions.
- S1 unchanged: S1's tests, the corpus gate, the D1 audio channel, and a timed S1 mix before and after.

## Phases

1. The oracle and the inventory.
2. Dart: DSPs, 5.1 strips, instruments; per-DSP tests; the treasure room against the oracle.
3. Rust: the same in the native mixer; parity on S1 and the treasure room.
4. S1 proof (tests, corpus, D1, timing), docs.

## Left open

- Quad strips (2 tracks) play as stereo.
- The SFX reverb on 5.1 with an audible setting (a reverb snapshot): its wet spread is measured only for one channel.
- 3D panning onto 5.1 (one S2 panner) follows the mono law with the 3D extent and attenuation [I].
- The first-block and 64-sample start transients of FMOD's channels are not modelled.

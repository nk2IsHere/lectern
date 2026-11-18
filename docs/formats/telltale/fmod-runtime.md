# FMOD Studio 1.06 runtime semantics

How the game's FMOD 1.06.02 (`fmod.dll`, `fmodstudio.dll`) plays the bank model of [fmod-bank.md](fmod-bank.md): units, instrument properties, modulators, polyphony, snapshots, the built-in DSPs, the mixer and 3D events.
What S2's FMOD 1.09.04 does differently, and its DSPs and 5.1 mixing, are in "FMOD 1.09 (S2)".
How Telltale's engine drives FMOD is in [sound-runtime.md](sound-runtime.md).
Oracle facts were measured by rendering events, synthetic signals and patched copies of the banks (single fields changed, the rest byte-exact) through the game's own libraries. [LOCAL research/2026-10-10/sp3d/oracle/render_event.py] [LOCAL research/2026-10-18/fmod-leftovers/render_poly.py]

## Timing and units

- The timeline unit is a sample at 48 kHz: box start and length are u32 samples. [LOCAL]
  - 10,761 of 11,218 timelocked single placements have length == the FSB frame count ±1. [LOCAL]
  - Music loop points fall on whole 4/4 bars at the tempo marker's BPM: `mus_wither_Track2` at 159 bpm loops at 2,318,491 = 32.000 bars, and `mus_ivorCon2section` at 90 bpm ends its region at 4,096,000 = 32 bars, matching the waveform name `Ivor_090_32BARS`. [LOCAL]
  - All S1 waveforms are 48 kHz, so a fixed 48 kHz unit cannot be told apart from the waveform's rate. [LOCAL]
- A timeline curve's X is a u32 sample position: all 484 fade curves lie inside their placement (15 end 1 sample past it). [LOCAL]
- On a parameter sheet, box start and length are f32 in parameter units, e.g. LangRes Trigger [0, 1.00001). [LOCAL]

## Voice

- `event:/Langs/Character 2D` and the other voice events carry the programmer instrument on the "LangRes Trigger" parameter sheet, not on the timeline. [LOCAL]

## Instrument properties

### Property indices [INF]

- 0 = volume (PROP type 1, dB fader map −42 → −80 … 10).
- 1 = pitch (map ±1 → ±24).
- 4 = fade gain (timeline-driven 0..1 curves, method 4).
- 5, 6 and 7 are a spawned instrument's direction, elevation and distance (maps 0..1 → ±180, 0..1 → ±90 and a log 0..10000 scale); see "Scatterers".
- 9 is the start offset in ms; see "Property 9: the start offset".
- 1000+n = effect parameter n.
- EVIT stub ids = nested-event parameters.
- INST volume is in dB and pitch in semitones (from the values and the MAPs).

### Automation and modulators

- A curve's y is in the property's UI units: it is interpolated there, then put through the MAP piecewise-linearly. [ORACLE fmod]
  `mus_autoChickenFarm`'s `track 1 vol` (0 → −42, 1 → 0.39) measures −10.60 and −10.94 dB at 1 → 0.75 → 0.5, against −10.60 / −10.93 predicted; interpolating in dB would give about −20 dB.
- A point's `shape` s bends the segment it starts: y = y0 + (y1 − y0)·(e^{k·s·t} − 1)/(e^{k·s} − 1), with k ≈ 7, and s = 0 is linear. [ORACLE fmod]
  `AMB_templeHubInterior`'s `Location` fits k·s = 6.97 for s = 1.0 and −2.38 for s = −0.333, within 1 % of the span over t = 0.2–0.9.
  The point's `type` is always 0. [LOCAL]
- Random modulators are uniform, one draw per trigger. [ORACLE fmod]
  - On volume the range [min, max] is in dB: `Bush_Rustle_multi` −3..0 spreads 3.55 dB over 12 starts, where a percent-of-span reading would give 1.56 dB. [ORACLE fmod]
  - On pitch it is ±value % of the 48-semitone UI span: `Fol_chest_creak_open_RAND` ±4.1667 gives −1.8..+1.6 st over 12 starts, i.e. ±2 st. [ORACLE fmod]
  - On any property with a MAP it adds percent of the UI span to the UI position; on volume it adds dB directly. [ORACLE fmod]
  - Indices 5–7 follow pitch's rule. [INF]
  - Master-track and effect-parameter modulators are drawn once per start. [INF]
- An AHDSR modulator (MODU type 0) has initial, peak and sustain levels in the property's UI units (on volume the fader map, so −42 = −80 dB) and attack, hold, decay and release in seconds, linear in UI units. [ORACLE fmod]
  - The release runs on a fading stop, then the event ends: `AMB_FieldNightLoop` (attack 1, release 1) and `AMB_templeHubInterior` (release 5.93: −21 dB halfway, as UI-linear predicts) match to about 1 dB per 50 ms. [ORACLE fmod]

### Triggering, looping and trimming

- Trigger delay is in ms, uniform in [min, max] (values such as 50..2000 and 5000..20000; the portal emitter's 0–2000); trigger chance is in %. [ORACLE fmod]
- loop_count −1 loops forever; there are 5 such cases in S1, and all other looping is done with loop regions. [INF]
- Flags bit 0 is cutoff (stop when untriggered), not loop. [INF]
  - In S1, flags = 1 only co-occurs with loop −1 (async loopers). [LOCAL]
  - In S2, the 39 snapshot event instruments have flags = 1 and loop 0. [LOCAL]
  - Salt names this field Cutoff. [SRC Salt]
- At 0x3F there is no left-trim field: a timelocked waveform plays from offset 0 at the box start and is cut at the box end (386 boxes are shorter than their sound, 71 longer). [INF]
- A timelocked waveform repeats to fill a longer box (loop_count 0, no FSB loop chunk). [ORACLE fmod] [LOCAL research/2026-10-18/session-oracle/render_session.py]
  - `104 Common/Com SFX/SFX_Waterfall` (a 3.00 s `Waterfall_lp` on a 10.21 s box with a loop region) renders without a gap at a steady level (1 s windows within 0.4 dB over 15 s).
  - `101 SFX/…/SFX_metal_move_1` repeats its 0.41 s sound 3.4 times over its 1.41 s box, then stops.
  - The S1 episode slices hold 50 such placements: ambience beds such as `AMB_Wilderness_Forest_Param` (61 s on a 91 s box), minecart rattles, the Ep104 maze waterfalls. [LOCAL]

### Placement lists (S1) [LOCAL]

- TLNB list 1 is async: 722 multi, 118 scatterer, 63 event and 1 looping single instrument.
- TLNB list 2 is timelocked: 11,217 singles only.

## Event instruments, scatterers and modulators in S1

### Inventory [LOCAL fmod_bank inventory tool]

Over all 30 S1 banks:
- event instruments: 63 async and 221 playlist entries in 49 events (41 with parameter stubs, in 13 events);
- scatterers: 117 in 89 events;
- AHDSR on master volume in 170 events, plus 1 on a scatterer's pitch (`amb_Wool`, see "Pitch AHDSR on a scatterer");
- random modulators on master volume 6, on pitch 24, on effect parameters 60 (18 events: tremolos), on instrument properties 5/6/7 about 40 (scatter spawns) and on property 9 once (`SFX_Building_Explosions`);
- an initial seek position once (`108 AMB/05_arenaLavaRaceAction/SFX_ambience_lava_oneshot`, 3,300 ms on a timelocked single);
- trigger chance below 100 on 66 instruments and a delay on 81;
- parameter type 1 (auto distance) on 180 events and type 2 (cone angle) once; FMOD computes these from the event's and listener's 3D attributes (see "3D events").

### Event instruments [ORACLE fmod]

- The nested event plays into the instrument's output bus from the instrument's trigger, with the instrument's volume and pitch (and their random modulators) on top. [ORACLE fmod]
- Its parameter stubs start at their initial values; automation on the instrument's property `stub_index` drives them. [ORACLE fmod]
- A nested event has its own input bus with a zero output. [LOCAL]
- An event instrument on a snapshot applies the snapshot instead; see "Snapshot instruments".

### Scatterers

- A scatterer spawns its playlist entry (in S1 always one multi) at once when triggered, then after uniform intervals in seconds. [ORACLE fmod]
  `Pig_Idle_Multi_Close` (2.8–4.6) spawns 17 times in 60 s, 2.88–4.26 s apart, the first about 40 ms after the start.
- A region the cursor leaves and re-enters (a loop end one sample past it) re-triggers it: `SFX_Bat_Scatter` spawns at each 2.5 s loop pass. [ORACLE fmod]
- spawnCount 0 means no limit. [INF]
- Spawned sounds play on when the scatterer stops. [INF]
- **Spawn position (properties 5, 6, 7) [INF]:** 5 = direction (UI 0–1 → ±180°), 6 = elevation (±90°), 7 = distance (log map, base = INST `offset_3d_distance`), each randomised by percent.
- In a 2D event the spawns are panned, their balances spread evenly left to right independent of level (`SFX_Bat_Scatter`, 140 spawns over 300 s). [ORACLE fmod]
- They are also quieter: their levels form the source samples' two clusters about 15.5 dB below a centred mono sound. [ORACLE fmod]
- A fitted law reproduces this: pan by direction (folded from behind, linear in angle, constant power) at gain 0.5·min(1, 1/distance), with the distance's draw a percentage of the distance (mean level −41.4 dB against the oracle's −41.7, sd 5.7 against 5.6). [INF]
  Drawing the distance over the UI span smears the clusters, and a fixed 1/distance is 6 dB loud. [INF]

## Playlists, quantization and tempo

- play_mode is 2 on 838 of 840 multis and 0 on scatterers; selection_mode is always 1. [LOCAL]
  FModBankParser's names (2 = smart random) are not proven for 1.06. [SRC FModBankParser] [INF]
- Quantization {unit, multiplier} is an interval of multiplier × unit, unit 1 = bar and unit 2 = eighth note (FModBankParser's names); S1 uses (2,4), (1,1), (1,2), (2,3), (2,2). [LOCAL]
  - (2,4) is a half bar (2 beats in 4/4): `mus_autoChickenFarm` (137 bpm) with Stop Trigger set at timeline beats 16.37–20.02 jumps to its outro only on even beats (18, 20, 22). [ORACLE fmod]
  - Lookahead: a quantization point is taken only if the condition holds at least L before it, with L in (0.459 s, 0.502 s]; a trigger 1.147 beats ahead makes the point, one 1.049 beats ahead waits for the next. [ORACLE fmod]
    Measured at 137 bpm on streamed stems, so whether L is time or beats is unproven. [INF]
- The time signature is two u32s (4, 4); only 4/4 occurs, so the field order is unproven. [INF]

## Polyphony [ORACLE fmod]

- **Event** (EVTB `max_polyphony`, `polyphony_limit_behavior`): with max live instances, a new `start` behaves by the limit behaviour.
  - Behaviour 0 fails: the new instance reports STOPPED at once and never sounds (`start` still returns OK). [ORACLE fmod]
  - Behaviour 2 steals the oldest: the oldest instance plays on through the mix block the new one starts in and is cut at the next block boundary, after a fade of a few hundred samples. [ORACLE fmod]
    On `Destr_Wood_LightDebris_01` patched to max 2, with starts 0.2 s apart, #2 cuts #0 and #3 cuts #1 (least squares over 100 ms windows: coefficients 1.000/0.000).
  - Behaviour 1 keeps every instance PLAYING but silences the quietest by `setVolume` (a virtualise mode): of volumes 1, 0.25, 0.5, 1 at max 2, the 0.25 and then the 0.5 one fell silent. [ORACLE fmod]
  - Behaviour 3 behaves as no limit. [ORACLE fmod]
  - In S1 every event has 2147483647 (behaviour 1) except `101 AMB/09_env_townFairDestroyed/SFX_Building_Explosions` (max 4, behaviour 2). [LOCAL]
- **Instrument** (INST `max_polyphony`, `polyphony_limit_behavior`) counts per event instance. [ORACLE fmod]
  - A limit of 2 (behaviours 0, 1 and 2) on `Destr_Wood_LightDebris_01`'s timelocked single and on `fS_source_multi_stone_Axel`'s async multi left four overlapping instances bit-identical to the unpatched bank.
  - It can only act when one instance re-triggers the instrument (a loop re-entering an async placement, a parameter sheet re-entered, a scatterer's spawns), with the event's rules there. [INF]
  - S1: playlist entries 32 (behaviour 0), `AMB_TempleHub` and five copies 1 (behaviour 2, a timelocked single), stone footstep multis 10 (behaviour 2); none re-trigger in Ep101. [LOCAL]
- **Scatterer** (SPIB `spawn_polyphony_limit_behavior`): at `max_spawn_polyphony` live spawns a new spawn is skipped (0) or stops the oldest spawn (2). [ORACLE fmod]
  - `WLA_Crowd_Laugh_soft_disperse` patched to max 1 with a 1 s interval kept one channel playing to its end (0), or started a new channel each second while the old one ended within 2–3 blocks (2).
  - The stolen spawn fades out over about 128 samples. [ORACLE fmod]
  - S1 uses 2 on `108 AMB/04_arenaLavaRace/amb_lavarace_walla` (16) and `104 SFX/07_env_farlandsMaze/SFX_RockWaterfall` (8); every other scatterer uses 0. [LOCAL]
- **Low-level channels:** GameApp.exe initializes Studio with 128 channels (`[0xdab9e8]` = 128, low-level flags 4) and never calls `setSoftwareChannels`. [EXE 0x7a6120]
  So 64 channels play for real and the quietest past 64 go virtual. [INF]

## Property 9: the start offset [ORACLE fmod]

- Property 9 is an instrument's start offset in ms (map 0..1 → 0..10000 ms). [ORACLE fmod]
- Its base is the INST `initial_seek_position` (ms); a random modulator adds percent of the UI span to the UI position (as on pitch), clamped to the map's range. [ORACLE fmod]
- The sound starts that far in, modulo the waveform's length: a seek past the end wraps. [ORACLE fmod]
  Measured on `SFX_Building_Explosions`' ricochet multi reduced to `Destr_Sweet_Rico_11` (65,536 frames) with the modulator fixed: +30, +45 and +60 started the take 12,927, 19,393 and 25,833 samples in (144,000, 216,000 and 288,000 mod 65,536, to ±25), and +5 and +20 matched 24,000 and 30,441.
- A negative draw clamps: −10 renders identically to 0. [ORACLE fmod]
- Two instances of one run agree to a sample. [ORACLE fmod]

## Pitch AHDSR on a scatterer [ORACLE fmod]

The one S1 use is `103 AMB/06_env_theEndMansion/amb_Wool`'s scatterer: pitch 0.4, random pitch ±4, AHDSR initial −100 / peak 22.2 / sustain 51.1 %, attack 0.59 s, hold 1, decay 41.7, release 7.16, shapes −0.42/−0.30/−1.0; trigger chance 40.5 %, delay 180–940 ms; its region 0–2 s inside a 3.02 s loop. [LOCAL]
Measured per 1,024-frame update from every low-level channel's PCM position (a playback rate per block, so a pitch to 0.01 st). [LOCAL research/2026-10-18/fmod-leftovers/render_poly.py]
- Levels are percent of the pitch's UI span (48 st): constant −50 / −25 / +25 / +50 % played at −23.6 / −11.6 / +12.4 / +24.0 st with the instrument's 0.4 on top. [ORACLE fmod]
- The sum stays within the property's range (±24): unpatched, the spawn sat at −24 (−47.6 clamped), rose at 99.6 st/s (58.67 st over 0.589 s) and held at +11.07. [ORACLE fmod]
- The envelope is linear: −50 → +50 % over 1.5 s rose at 31.9 st/s (32 predicted). [ORACLE fmod]
- An attack shape of −0.42 renders identically to 0. [ORACLE fmod]
- It moves the live spawns as they play: the pitch is the scatterer's, under its sounds. [ORACLE fmod]
- Leaving the region releases the level to 0 (not to the initial level) over the release time, and the scatterer spawns on meanwhile. [ORACLE fmod]
  The wool's second spawn 3 s into the release played at +6.6 st falling 1.56 st/s (22.2 % → 0 over 7.16 s predicts +6.55, −1.49); a constant +25 % fell at 1.68 st/s.
- The spawn clock runs at the pitch: spawns 7.2–9.6 s apart came after 3.8–4.6 s at +11 to +12 st. [ORACLE fmod]
- Re-entering the region re-triggers it as any async instrument, subject to its trigger chance (the wool's passes were triggered, skipped, triggered), with a new envelope. [ORACLE fmod]

## Snapshot instruments [ORACLE fmod]

- S1's snapshot instruments are `107`'s `SnapshotEvent_InVR` / `OutOfVR`, each an async looping cutoff instrument on `snapshot:/107 Snapshots/InVR` / `OutOfVR`, intensity 100, with a stub on the snapshot's own Distance parameter. [LOCAL]
- An event instrument whose event is a snapshot applies that snapshot to the mixer while it plays, at its snapshot intensity (percent) times the snapshot's own intensity curve. [ORACLE fmod]
- Its stubs start at their initial values and follow their automation. [ORACLE fmod]
- The snapshot's automatic parameters come from the event's 3D position: InVR's Distance [99, 100] with curve 99 → 1, 100 → 0 is full within 99 m. [ORACLE fmod]
- It stops when the instrument is cut or its event ends. [ORACLE fmod]
- InVR's entries put `bus:/Ambience` and a bus under it at −80 dB. [LOCAL]
  `WLA_HallCrowd_coMP_clapping_lp` (on `bus:/Ambience/101 AMB/101 Walla`) renders −36.1 dB alone, and with `SnapshotEvent_InVR` started at the same time −44.8 dB against −45.0 dB for `SnapshotEvent_InVR` alone (the crowd gone). [ORACLE fmod]
- `OutOfVR` has no entries. [LOCAL]

## Runtime DSP and mixer semantics

Measured by playing synthetic signals through `fmod.dll`'s built-in DSPs and whole events through `fmodstudio.dll`. [LOCAL research/2026-10-10/sp3d/oracle/render_dsp.py]
The Fit column says how closely the rule reproduces the oracle.

### Built-in DSPs [ORACLE fmod]

| DSP | Rule | Fit |
|---|---|---|
| 3 lowpass (cutoff, resonance) | Two RBJ low-pass biquads with the 4th-order Butterworth Qs (0.541, 1.307), each × resonance; −3.01 dB at the cutoff. Bypassed at cutoff 22000. | exact (16-bit) |
| 28 three-EQ (low/mid/high dB, crossovers, slope) | Slope 1 = Linkwitz-Riley 24 dB/oct in parallel: low = LR4 low-pass at f1, mid = LR4 high-pass f1 then low-pass f2, high = LR4 high-pass f2, summed with their gains. No allpass compensation, so flat gains ripple 0.11 dB. Slopes 0/2 are 12/48 dB/oct. | exact |
| 27 pan, 2D (stereo position) | Mono input: L = cos θ, R = sin θ, θ = (p+100)/200·π/2. Stereo input: L·√2 cos θ, R·√2 sin θ, no cross-feed (unity at the centre). | exact |
| 27 pan, 3D (surround mode, 3D pan blend 1) | See "3D events" below. | 0.0004 over 165 Studio positions |
| 11 limiter (release, ceiling, maximizer, mode) | No lookahead. The gain drops at once to ceiling/\|x\|, then recovers by e^(1/(release·fs)) per sample (8.686 dB per release time). A new limiter starts at the ceiling's gain. Mode 0 limits each channel alone. | exact |
| 18 compressor (threshold, ratio, attack, release, make-up, sidechain blob) | The detector is Σ channels x² through a one-pole attack/release follower; GR = (1 − 1/ratio)·(10·log10 env − threshold). Stereo L = R reads +3 dB over one channel. 1.06 has no LINKED parameter. The sidechain blob's first int enables an external key. | static ±0.05 dB; transients ~0.6 dB (time constants fit at attack/2, release/2, plus 2 ms gain smoothing) |
| 19 SFX reverb (13 I3DL2 parameters) | The wet input is L + R. Early reflections start at EarlyDelay as a diffused burst that builds over 30 ms, holds ~60 ms, then falls ~5 dB / 10 ms whatever the decay time. The late tail starts at Early + Late delay and decays at DecayTime (scaled by HF ratio at the HF reference). The early/late mix is constant-power; each part carries +4.5 dB per channel for an impulse in both channels, independent of the decay time. HighCut is a gentle one-pole. | statistical (onsets, energy ±1.1 dB, 50 ms envelope ±2 dB) |
| 5 highpass (cutoff, resonance) | One RBJ high-pass biquad, Q = resonance. No bypass. | exact (16-bit) |
| 6 echo (delay ms, feedback %, dry dB, wet dB) | out = dry·x + wet·line; line[n] = x[n−D] + feedback·line[n−D], D = delay·48 samples exactly (460 ms → 22,080). dB −80 = off. Each channel alone. | exact (16-bit) |
| 8 flange (mix %, depth, rate Hz) | out = (1−mix)·x + mix·x[n−d], linear interpolation; d = 480·(1 − cos 2πφ) samples (0–20 ms), φ a **float32** phase from 0 at the DSP's start, += f32(rate/48000) per sample, wrapped at 1 (the float32 rounding drifts the LFO; a float64 phase misses by up to 40 samples after 10 s). **Depth changes nothing** in 1.06.02 (depth 1, 0.4, 0.05 render bit-identically). | delay to 0.1 sample over 10 s; −49 dB rms on a 1 kHz tone (the oracle's two impulse taps occasionally sum a few % over linear interpolation) |
| 9 distortion (level), also Studio's "FMOD Distortion" plugin | y = (1+k)·x/(1+k·\|x\|), k = 2·level/(1−level) | exact (16-bit) |
| 12 parameq (centre Hz, bandwidth, gain dB) | One RBJ peaking biquad with **A = 10^(gain/20)** (the centre moves by twice the gain: +6 → +12 dB) and **Q = 1/bandwidth**. | exact (16-bit) |
| 22 tremolo (Studio "FMOD Tremolo" = the built-in) | gain = 1 − depth + depth·lfo; the LFO starts its rise at phase 0. Duty d ≥ 0.5 is a trapezoid: rise over (1−d) of the period, hold for (2d−1), fall over (1−d). Spread puts L ahead and R behind by spread/4 of the period. | exact on the measured trace |

### 14 chorus [EXE fmod.dll]

S1 uses it 5 times, in episodes 104 and 107, at mix/rate/depth 83/0.07/70, 100/0.07/88.5 and 70.5/4.6/67.5. [LOCAL]
The DSP description is at 0x10192e30, create at 0x1005b1c0 → 0x1005af50, reset at 0x1005ae90 → 0x1005a6f0, read at 0x1005aeb0 → 0x1005a860 and setparameter at 0x1005aee0. [EXE fmod.dll 0x10192e30, 0x1005b1c0, 0x1005af50, 0x1005ae90, 0x1005a6f0, 0x1005aeb0, 0x1005a860, 0x1005aee0]
setparameter stores 0 mix at +0x818c, 1 rate at +0x8190 and 2 depth at +0x8188. [EXE fmod.dll 0x1005aee0]
The defaults are mix 100, rate 0.8, depth 3. [ORACLE fmod]
- **Create:** an 8,192-entry quarter-cosine table, T[i] = cosf(f32(i·f32(π/2))·2⁻¹³), from the CRT's SSE2 cosf, whose small-argument path returns 1 − x². [EXE fmod.dll 0x1005b1c0, 0x101108fa]
  The delay line holds (trunc(rate·120)/1000 / block + 1)·block frames of int16 per channel (6,144 at 48 kHz with 1,024-frame blocks); the tap phase offsets are 0, 0.25 and 0.5. [EXE fmod.dll 0x1005af50]
- **Reset** runs at create and when the effect starts, after its stored parameters are set, so the first impulse already sits at the full delay. [ORACLE fmod]
  It sets phase 0, write position 0 and a zeroed line, then dry = 200/(mix + 200) and the tap weights w0 = clamp(2·mix, 0, 100)·0.01·dry, w1 = clamp(4·mix − 200, 0, 100)·0.01·dry, w2 = clamp(4·mix − 300, 0, 100)·0.01·dry. [EXE fmod.dll 0x1005a6f0]
  D = rate_hz·depth·depth·1e-4·1e-3·100, i.e. 48,000·depth²·1e-5 samples (300 at depth 25, 1,200 at 50, 4,800 at 100); the live D starts at D and the phase step is rate/48000, all float32 (SSE). [EXE fmod.dll 0x1005a6f0]
- **Read** (per block): a changed mix, rate or depth (the parameter check at 0x1005a88c) recomputes the weights and step, and a changed depth only the target D. [EXE fmod.dll 0x1005a860, 0x1005a88c]
  The whole block is written to the line first as trunc(x·16384), wrapping 16 bits. [EXE fmod.dll 0x1005a860]
  Per frame the live D moves 1/32 sample toward the target (or takes it within 1/32). [EXE fmod.dll 0x1005a860]
  Channel c (of the input's 1 or 2; taps cycle per channel) reads the LFO v = ±T[…] at quadrant (trunc(32768·(offset_c + phase)) & 0x7fff) >> 13, a full cosine over phase 0..1. [EXE fmod.dll 0x1005a860]
  The read position R = ((v + 1)·0.5·D − D) + block start + frame is computed on the x87 at 53 bits, then rounded to float32 and wrapped into the line. [EXE fmod.dll 0x1005a860]
  out = ((s0/16384·(1 − frac) + s1/16384·frac)·w_c) + x·dry, with s0 and s1 the int16 samples at trunc(R) and trunc(R + 1). [EXE fmod.dll 0x1005a860]
  After the channels the phase steps (wrapping above 1); after the block the write position advances (wrapping at the line's end). [EXE fmod.dll 0x1005a860]
- So the left channel gets the tap that swings 0 → D, the right one a quarter period ahead and only above mix 50, and a mono input only tap 0. [EXE fmod.dll 0x1005a860]
- This transcription reproduces the oracle within 16-bit rounding (max 1.5e-5) on 4 s of stereo noise at 83/0.07/70, 100/0.07/88.5, 70.5/4.6/67.5 and 30/1/25, on mono noise, and on impulse trains at the defaults and at 100/0/50. [ORACLE fmod]

### Event lifetime

- An event plays on after its timeline and sounds end while its tracks' effects ring out: the Echo return of `sfx_bigGhast_moan` repeats for 4 s after its sound. [ORACLE fmod]

### Paused instances [ORACLE fmod109 data/evidence/mix201/pausestop]

- A paused instance still holds its nested snapshots: `MIXEvent_MUS` at `Snap Volume` −30, paused, keeps the music bus 30 dB down.
- `stop(IMMEDIATE)` ends a paused instance at once and its snapshots let go in that update: the music comes back to full in the next second.
- `stop(ALLOWFADEOUT)` on a paused instance waits: the snapshot holds until the instance is resumed.
- Minecraft2.exe stops every channel immediately, the ones a pause (a scene time scale under 0.01) holds included, so a checkpoint reload from the death screen ends the old scene's mix events though they are paused.

### Mixer

- A bus's input layout (2 mono, 3 stereo) sets its format; a mono signal into a stereo bus upmixes at 0.7071 per side, which the voice chain confirms. [ORACLE fmod]
- Event outputs and sends land on Master Bank buses by path. [LOCAL]
- The EventInstance volume is the master track's fader: it scales what comes after the fader, post-fader sends included, and not pre-fader sends or a track's own sends. [ORACLE fmod] [LOCAL research/2026-10-18/session-oracle/render_session.py]
  - `SFX_Waterfall` (a post-fader master send to `bus:/Reverb` at −6 dB) at volume 0.04 renders 28.0 dB under volume 1 in total, every second.
  - `SFX_batSquak_Multi` (a pre-fader master send) renders only 7 dB under.
  - `101 AMB/…/AMB_town_FairStart` (a track send to `bus:/Reverb`) renders about 24 dB under.
- The master track's random volume modulator and AHDSR act on that same fader. [INF]
- The bug-compatible sidechain: one tap buffer is handed to every keyless target compressor, so a second tap adds into it once per target (Voice/Langs and Langs_Side both duck `bus:/SFX`). [ORACLE fmod]

### Snapshots

- Snapshot volumes and dB parameters blend in linear gain; a snapshot without Intensity automation ignores its Intensity parameter. [ORACLE fmod]
- Entries on volume-type targets (bus volume, send level) interpolate in linear gain by the snapshot's intensity. [ORACLE fmod]
- dB effect parameters do too: three-EQ gains measure −6.0 / −7.24 dB on the high band at Intensity 50 / 56.7 of `SFX Mix EQ High` (a −78 dB entry; `super_wither_lp_1`, 12–20 kHz). [ORACLE fmod]
- By the same rule the limiter ceiling and maximizer, the compressor threshold and make-up and the SFX reverb low-shelf, wet and dry levels blend in linear gain. [INF]
- Other parameters interpolate linearly. [INF]
- When a snapshot stops, every property it moved returns to the stored value (or the next active snapshot's): `Underwater_com` pulls `bus:/Voice/Langs`' three-EQ to −15.5 / 0 / −16 dB while a line plays, and a line after its stop renders as one with no snapshot before it (−17.8 against −17.8 dBFS in its first second) [ORACLE fmod109 data/evidence/mix201/eq].
- A snapshot without automation on its intensity property ignores its `Intensity` parameter: `jesseTreehouse` renders bit-identically at 30 and 100. [ORACLE fmod]
- The intensity property (index 3) is a curve on its `Intensity` parameter (0..100), times the snapshot's own intensity %. [LOCAL]
- Only non-treehouse snapshots carry an AHDSR on it (1 ms). [LOCAL]
- An entry's value can be automated: the snapshot property whose index is the entry's id carries a curve on one of the snapshot's parameters and a mapping, evaluated as an event's automated property (volume-type curves add) [LOCAL] (S1: the SlowMo snapshots' 9; S2: 258, every `… ME Volume`, `ME Reverb`, `ME Comp` and `ME Multiband EQ` snapshot the mix events play).
- FMOD applies the automated value, not the stored one: `MUS ME Reverb` stores its send at 0 dB and maps `MUS Reverb` −80 (the mix event's `Snap Reverb` default) to −80 dB, and the tunnels' fight music under the nine mix events and the cave reverb renders as with no send [ORACLE fmod109 cut37_Music against cut37_mR, data/evidence/audio201].

## 3D events [ORACLE fmod] [LOCAL research/2026-10-10/sp3d/oracle/render_3d.py] [LOCAL research/2026-10-10/sp3d/oracle/render_pan.py]

How Telltale feeds the positions is in [sound-runtime.md](sound-runtime.md) "3D".

- `EventDescription::is3D` is true for nearly every S1 event (even `sfx_sword_swing_swish_wood`, whose master panner is 2D), so it says nothing; position is audible only through an automatic parameter or a 3D panner. [ORACLE fmod]
  - Ep101's banks have 47 events with an auto-distance parameter (no other automatic type), 2 of them with a 3D panner too: `sfx_smolder_burn_costume_lp` (mono master, linear 3–18 m) and `sfx_chicken_cluck_idle` (stereo master, linear-squared 3–15 m). [LOCAL]
  - All of S1 has 180 auto-distance events, 1 cone angle and about 35 3D panners (rolloffs 0/1/4, extent modes auto and user). [LOCAL]
- **Auto distance:** the parameter is the distance between the event and the listener, clamped to its range, applied at once. [ORACLE fmod]
  `sfx_TempleInt_Torch_lp` ([0, 10]) reads 0.5, 1, 2, 3, 5, 8, then 10 for 11–30 m; its automation curves do the rest (the temple torches: +10 dB within 5 m, 0 dB at 8.65, −42 at 10).
- **Relative position:** FMOD Studio puts the event in the listener's frame with x along forward × up (a right-handed cross product). [ORACLE fmod]
  With the listener at the origin facing +z, up +y, a source at +x plays left; a listener facing +x hears +z on the right.
  Direction = atan2(x, z) in degrees, distance = the vector's length.
  The event's own forward and up don't matter for a mono source, and zero vectors are accepted (GameApp.exe sends them).
- A source exactly above or below keeps its previous direction: atan2 is skipped when x = z = 0. [EXE fmod.dll 0x100ed5c0]
- **PAN DSP 3D parameters** (FMOD_DSP_PAN, state offsets traced): 11 rolloff, 12/13 min/max distance, 14 extent mode, 15 sound size, 16 min extent, 17 3D pan blend. [EXE fmod.dll]
  3D panning happens only in surround mode (parameter 0 = 2) with blend > 0. [EXE fmod.dll 0x100ec740]
  Blend 1 replaces the 2D pan; S1 uses blends 0 and 1 only. [LOCAL]
- **Rolloff** (the system rolloff scale stays 1): 1 inside the min distance; 0 linear-squared ((max − d)/(max − min))²; 1 linear (max − d)/(max − min); both 0 from the max on; 2 inverse min/min(d, max); 3 inverse-tapered min(linear², inverse); 4 custom = 1. [EXE fmod.dll 0x100fb120]
- **Extent** in degrees: auto (mode 0) uses a sound size s = 2 × min distance, user (1) the sound size, at least the min extent; extent = 360 / (1 + 4d²/s²) while s > 0 and 5s > d, else 0; off (2) is 0. [EXE fmod.dll 0x100eda40]
  So a source inside its min distance spreads around the listener and narrows to a point far off (smolder: 324° at 1 m, 180° at 3, 72° at 6, 21° at 12).
- **Mono source on stereo speakers:** s = sin(direction)·sinc(extent/2) (the mean lateral position over the arc), L = (√(2 − s²) − s)/2, R = (√(2 − s²) + s)/2, times the attenuation. [ORACLE fmod]
  This is constant power; a point source ahead or behind is centred at 0.7071, as the 2D pan.
  The 180° speaker pair's law is fmod.dll's 0x100fb540. [EXE fmod.dll 0x100fb540]
  It is exact to 0.001° over 42 low-level cases (extent 0–270°, direction 0–150°) and to 0.0004 in gain over 165 Studio positions (0.25–15 m × 0–180°).
- **Stereo source** (distributed): each input channel fills half the extent. [EXE fmod.dll 0x100fcea0]
  With rel = wrap(rotation − direction), the left channel is one arc at direction + (rel − 90)·k (k = extent/360) when rel ≥ 0, else two arcs (weights (rel+180)/180 and −rel/180) joined at unit power; the right channel mirrors it.
  The rotation is the event's forward azimuth in the listener frame: Telltale's zero forward never sets it, so it stays 0 and a stereo image keeps its left on the listener's left wherever the source is.
  This is within 0.001 of 24 low-level cases and of the Studio chicken at 1–14 m. [ORACLE fmod]
- **Event cone angle (parameter type 2)** is the angle between the event's forward and its direction to the listener, in degrees, clamped to the parameter's range. [ORACLE fmod]
  GameApp.exe's zero forward counts as FMOD's default +z.
  `SFX_furnaceFire_3D` (`103`, the one S1 user) reads 180 for the event 3 m along +z of a listener at the origin, 90 at +x or +y, 0 at −z, 135 at (−2, 0, 2), and 149.50 at (5, 1, 7) from (1, 0, 0), the same with a unit forward.
- S1's events have doppler scale 0 and Telltale sends no velocity, so doppler never acts. [LOCAL]
- Untested: 3D blends between 0 and 1, and stereo mode 1 (discrete) in 3D (the 3D path always passes mode 0). [INF]

## FMOD 1.09 (S2)

S2 ships FMOD Studio 1.09.04 (`fmod64.dll`, `fmodstudio64.dll`, version 0x10904) [LOCAL].
Measured offline with those DLLs: NOSOUND_NRT output at 48 kHz stereo, one 1,024-frame block per update, the final mix captured as float32 by a read-callback DSP at the head of the low-level master channel group, FMOD's random seed pinned through `FMOD_ADVANCEDSETTINGS.randomSeed` (120 bytes on x64, the seed last), which makes a seed repeat bit for bit [ORACLE fmod109] [LOCAL research/2026-11-03/s2e1].
The game takes the device's speaker mode: Minecraft2.exe imports `System::getSoftwareFormat` but not `setSoftwareFormat` [LOCAL objdump of Minecraft2.exe]; the port mixes for a stereo device.

### 5.1 mixing

- 22 of the Master Bank's 27 buses have input layout 6 (5.1), the master and the reverb return among them; S1's are all stereo or mono [LOCAL].
- A 5.1 bus mixes in 5.1: the low-level master channel group carries six channels (FL FR C LFE SL SR) on a stereo system [ORACLE fmod109].
- A stereo signal reaches a 5.1 bus as FL and FR; a mono event's output (a mono master track) as FL and FR alike at the mono-to-stereo gain of 0.7071 [ORACLE fmod109 the treasure room's footsteps and `imp_Body_Hits_02`].
- On a stereo device the output stage folds the 5.1 master: L = FL + 0.7071·C + 0.7071·SL, R = FR + 0.7071·C + 0.7071·SR, the LFE dropped [ORACLE fmod109 FMOD's own WAV writer against the 5.1 capture: equal-energy 5.1 content reads 1 + 2·0.7071 per side] [INF the C and SL coefficients apart, measured only together].
- A quad strip (layout 4, `AMB_Cave_CreakyDirty`'s track, the only one in S2's banks) carries its quad waveform's four channels as FL, FR, SL and SR: the event's master capture holds those four, C and the LFE silent, and its surround PANs at extent 360 leave them in place (bypassing the master's changes nothing) [ORACLE fmod109 creaky --raw, data/evidence/audio201/ev] [LOCAL fmod_bank inventory].
- An event strip whose layout is 5.1 runs in the widest format of what feeds it: `sfx_idle_chicken_multi_1_3d`'s mono spawns on 5.1-layout tracks reach the tracks' surround panners as mono and leave them on all five speakers alike [ORACLE fmod109].
- 760 event panners are in surround mode with a 5.1 target ("Output Speaker" 6), against S1's stereo targets; 4,385 keep S1's stereo target [LOCAL fmod_bank inventory tool].
- A 5.1 bus's own panner at its defaults passes a 5.1 input unchanged [ORACLE fmod109 c51_pan_bus].

### Surround panning [EXE2 fmod64.dll 0x1800e3920] [ORACLE fmod109]

The PAN DSP's description is at 0x180198a50; its process callback recomputes the pan matrix at 0x1800e3ad0, which sends a 2D surround pan to 0x1800e3920 by input format: mono to 0x1800f3320, stereo to 0x1800f26d0 (distributed) or 0x1800e3850 (discrete) [EXE2 fmod64.dll 0x180198a50, 0x1800e3ad0, 0x1800e3920].
The 5.1 speakers sit at FL −30°, FR 30°, C 0°, SL −110°, SR 110° (the table at 0x18015b344), sorted by angle into five pairs; the LFE takes no part in panning [EXE2 fmod64.dll 0x18015b344, 0x1800f9ba0].
- **A point** pans by 2D VBAP between the pair around it, normalised to unit power: gains ∝ sin(b − θ) and sin(θ − a) for speakers at a and b [EXE2 fmod64.dll 0x1800f3f80].
  At 45° FR .9616 and SR .2746; at 135° SL .4226 and SR .9063 [ORACLE fmod109].
- **An arc** (extent e around direction d, its ends wrapped into [−180, 180)) is cut at the speakers (0x1800f11a0 intersects it with each pair); each piece pans as a point at its middle with weight (piece length / the pair's span), and the sum is normalised to unit power unless already within 1e-6 of it [EXE2 fmod64.dll 0x1800f33b0, 0x1800f11a0].
  At d 0, e 90: C .7458, FL and FR .4709, SL and SR .0134 [ORACLE fmod109].
- An extent of 360 or more puts gain/√5 on each of the five speakers; an extent of 0 is the point case [EXE2 fmod64.dll 0x1800f33b0].
- **Stereo, distributed** (stereo mode 0): with rel = wrap(rotation − direction) and k = extent/360, each channel is one arc (direction + (rel − 90)·k for L when rel ≥ 0, extent 180·k) or two arcs weighted (rel + 180)/180 and −rel/180, summed unnormalised and brought to unit power together (0x1800f1430); R mirrors it [EXE2 fmod64.dll 0x1800f26d0, 0x1800f1430].
  This is S1's stereo model on the 5.1 ring; at d 0, e 360, L is the arc −90 ± 90 [ORACLE fmod109].
- **Stereo, discrete** (stereo mode 1): L and R are points at axis ∓ separation/2; direction, extent and rotation play no part [EXE2 fmod64.dll 0x1800e3850] [ORACLE fmod109].
- **The LFE:** a mono source adds LFE level × gain to the LFE, a stereo one LFE level × gain × 0.7071 per channel; for a source without an LFE the level applies only with "LFE Upmix Enabled" (parameter 18) on [EXE2 fmod64.dll 0x1800e3ad0, 0x1800f2a8e].
- A 180° pair (stereo speakers) uses S1's law, (√(2 − x²) ∓ x)/2 [EXE2 fmod64.dll 0x1800f21b0].
- 65 mono and 14 stereo settings agree with the oracle's static matrices to 2e-4 [LOCAL mcsm_audio test/surround_test.dart].

### Multiband EQ (DSP 36) [ORACLE fmod109]

Five bands A–E in series, each filter type, frequency (20–22,000 Hz), Q (0.1–10) and gain (±30 dB); types 0 off, 1–3 low-pass 12/24/48 dB, 4–6 high-pass, 7 low shelf, 8 high shelf, 9 peaking, 10 band-pass, 11 notch, 12 all-pass [LOCAL dsp_info.py].
- Every type is an RBJ-cookbook biquad; 24 and 48 dB are 2 and 4 identical sections at Q^(1/2) and Q^(1/4) (so every order is Q at the cut-off) [ORACLE fmod109].
- Shelves ignore Q (S = 1, α = sin ω/√2) and use A = 10^(gain/40); peaking is RBJ's with A = 10^(gain/40) and α = sin ω/(2Q) [ORACLE fmod109].
- A shelf or peak at 0 dB, and a disabled band, pass the input untouched [ORACLE fmod109].
- The filters run in transposed direct form II; a parameter change interpolates the coefficients linearly, sample by sample, over the next block [ORACLE fmod109 a frequency and a gain step, the transient to 6e-5].
- Every type at seven settings matches to 3e-5 on an impulse and the Master Bank's and an event's five-band settings to 5e-5 on noise (FMOD runs float32) [LOCAL mcsm_audio test/dsp109_test.dart].
- On a 5.1 signal each channel is filtered alike [ORACLE fmod109 mb51].
- The Master Bank's EQs (peaking 660 Hz, low shelf 40 Hz, high shelf 11 kHz, all at 0 dB) pass sound unchanged until a snapshot sets a gain [LOCAL].

### Channel mix (DSP 33) [ORACLE fmod109]

Parameter 0 is the output grouping (0 default … 4 all 5.1, 6 all LFE), 1–32 each channel's gain (−80–10 dB) [LOCAL dsp_info.py].
- Groupings 0 and 4 scale each channel by its gain and keep the channel count; −80 dB is silence; grouping 6 silences a mono or stereo input [ORACLE fmod109].
- A gain change ramps linearly over the 64 samples from the start of the block it lands in; a new channel mix ramps up from 0 the same way [ORACLE fmod109 cm_ramp].
- The Master Bank's six (Ambience, Music Score, SFX Episode, Voice, the master, the reverb return) use grouping 4 with C, LFE or surround gains, which touch only 5.1 content [LOCAL].

### Object pan (DSP 35) [ORACLE fmod109]

- It hands its input to the output's object mixer; on an output without objects nothing of it is heard: Ep205's `AMB Crowd Walla_Murmur_Dist` renders silent at every position and sounds with its object panner bypassed, and the low-level DSP alone is silent too [ORACLE fmod109].
- FMOD 1.09's PC outputs have no object support [INF], so S2's 7 object-panned crowd events (Ep205) would be silent in the shipped game.

### Other DSPs on 5.1

- The compressor sums all six channels' power and applies one gain; the limiter in linked mode takes the loudest channel [ORACLE fmod109 c51_comp, c51_lim].
- Echo and the three-EQ run per channel [ORACLE fmod109 c51_echo, c51_eq3].
- The SFX reverb on a 5.1 signal takes the sum of all six channels and gives each of the six outputs (the LFE too) the same tail energy, uncorrelated between channels (correlations within ±0.01); dry is each channel × dry [ORACLE fmod109 rv51_imp_*, rv51_noise*, rv51_dry, data/evidence/audio201/rev51].
  At the cave snapshot's settings (decay 4,100 ms, wet 0 dB, dry −80) noise at −10.8 dBFS on FL alone comes out at −20.8 dB on every channel, 5.9 dB under the stereo form's −14.9 dB per channel for the same input on L; on all six channels it comes out at −13.0 dB each (the six inputs add).
  An impulse on any one channel gives the same tail on all six; its energy decays about 3.3 dB per 100 ms after the first 200 ms.
- `bus:/Reverb` stores wet and dry at −80 dB, so it is silent until a reverb snapshot raises them; the cave snapshots (`snapshot:/Reverbs/Cave Wonders`) set wet 0 and dry −80, a wet-only tail [LOCAL].
- 1.09's compressor has a "Linked" parameter (6, default on); `bus:/Voice/Langs ALT` turns it off [LOCAL dsp_info.py, fmod_bank inventory tool].
- The lowpass (DSP 3) is no longer bypassed at a cut-off of 22,000 Hz: there it renders as the two Butterworth biquads to 1e-6, a phase shift that S2's "LowPass CutOff" parameters leave on at their default (`sfx_punch_touch_poke_light_cloth_5`: −29 dB residual against a bypass, −75 dB without) [ORACLE fmod109 lp22k_noise, the treasure room's punch]; a new lowpass glides from its default 5,000 Hz over its first block [ORACLE fmod109 lp22k].
- The PAN DSP has 21 parameters in 1.09 (18 LFE upmix, 19 overall gain, 20 the target speaker mode); 1.06's indices keep their meaning [LOCAL dsp_info.py].

### Instruments and events [ORACLE fmod109]

- A timelocked waveform plays once on a longer box: `source_bat_idle3` (0.11 s on a 0.25 s box, loop count 0) stops after its sound, where 1.06 repeated to fill [ORACLE fmod109] [INF a looping one (loop count −1) fills; no S2 box is longer than its looping sound by more than 10 ms].
- S2's timelocked singles mostly have loop count −1 (1,459 of 5,364), and their events stay one-shot: `ui_press` and `sfx_punch_touch_poke_light_cloth_5` report isOneshot [ORACLE fmod109 event_info.py].
- A timelocked multi (197 in 150 S2 events) picks an entry each time its box is entered (another per seed) and plays it as a timelocked single, cut at its box end [ORACLE fmod109 `vo aaron wolf puppy dog bark Multi`, `Revamp_DigSnow`].
- The left trim (INST `leftTrimOffset`, 187 timelocked placements in 156 events) is the waveform frames a placement skips: `MUS_Season1Medley_134to098_A` starts its 3,274,316-frame waveform 54,000 frames in, on a box 54,000 frames shorter [ORACLE fmod109].
- A streamed waveform starts eight blocks (8,192 frames) late in a non-real-time render, from its beginning [ORACLE fmod109].
- A channel's sound fades in over its first 64 samples, and a mono event's first block plays about 2.4 dB louder than its later ones [ORACLE fmod109 `ui_press`, `imp_Body_Hits_02`] [INF the cause].

## Still unknown [INF]

- Property 5/6/7's exact law (fitted above).
- Whether a scatterer's spawn clock runs at its pitch when it has no pitch envelope (measured only with one).
- Whether a scatterer's random pitch modulator is drawn per trigger or per spawn.
- The decay and release shapes of an AHDSR (the attack shape is ignored).
- A snapshot instrument's snapshot AHDSR.
- FMOD's own fade shape when an event steals an instance.

# SP3 research: audio playback and lip sync for the treehouse slice

Research subagent report, saved by the executor (subagents can't write report files). Game-derived outputs are off-repo in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/audio/`.

Tags:
- **[P]** proven from bytes, data or disassembly in this session;
- **[I]** inferred;
- **[SRC]** from external docs (pub.dev, FMOD statements), not verified on this machine.

## Summary

- **Lip sync swaps mouth meshes.** It uses no bones and no phonemes.
  - Each voice line's `<id>.anm` holds exactly one `KeyframedValue<String>` track, named `crc64("Speaker - Mouth Shape")` = `adabdb16901a7989` [P].
  - The track holds 10 visemes: Default, AA, EE, I, O, U, MM, LL, FV, SH.
  - The S1 script `Mouth.lua` turns that property into visibility of the mesh `<skeleton stem>_mouth<Shape>` [P, disassembly].
  - Eyes, blinks and moods are skeletal clips on face joints [P].
- **Voice is 2D, and its timing comes from the chore** [P]:
  - A line starts at the start of its `LanguageRes` chore block. It lasts `mResLength`, which is in ms and equals the block length within 0.07 ms on every enabled resource.
  - It plays through `event:/Langs/Character 2D`: a programmer instrument on the "LangRes Trigger" parameter sheet, with a 2D panner (3D pan blend = 0).
  - FSB `numSamples` is padded to whole 1152-sample MPEG frames, so it isn't the real length.
- **Event census.** The slice triggers **151 distinct FMOD events (143 events + 8 snapshots)**, or 154 counting closure-only chores.
  - **121 of them live in `Common.bank`, which the slice doesn't carry.** `_Project.soundeventbankmap` makes Master Bank, Master Bank.strings, Common and Common Streaming global [P].
  - Needed:
    - instruments: 310 singles (151 timelocked, 159 in playlists), 31 async multis, 17 programmers;
    - 7 loop regions in 6 events;
    - 8 conditional transitions with quantization and tempo;
    - parameter → volume/DSP automation;
    - 20 random modulators;
    - sends to a reverb return, a sidechain-ducking compressor, a limiter, 3-band EQ, lowpass and pan;
    - 8 snapshots.
  - Not needed: scatterers, nested events, trigger delay or chance, AHDSR, 3D or distance.
- **Backend.** flutter_scene's audio contract, and so `flutter_scene_soloud`, is too narrow for an FMOD-style player: it has no scheduling, seek, loop regions, filters or sends.
  - `flutter_soloud` 5.2.0 (MIT; SoLoud is zlib) has sample-accurate `playScheduled`/`playClocked`, loop regions, buses with filters, and push/pull PCM streams [SRC].
  - But SoLoud has **no sends and no sidechain**, and the treehouse uses both: its reverb snapshot drives send levels, and dialog ducks SFX and music.
- **Recommendation:**
  - Build our own deterministic event player and mixer in pure Dart (`mcsm_audio`). It renders 48 kHz float PCM, with flutter_soloud used only as the output sink.
  - Put the decoders behind an interface.
  - Lip sync = Mouth.lua's rule, plus the audio clock driving the chore clock.
  - FMOD would be at most a dev-time oracle, and only if the user approves an account and the EULA.

## Lip sync and faces

**One line end to end [P]:** line 367345726, spoken by OLIVIA.
- **landb entry:** `mResName` = crc64("367345726.lang"). `mhAnimation` and `mhVoiceData` are null, so the files used are `367345726.wav` and `.anm`; 22 lines use explicit handles instead.
- **Performance chore:** a `LanguageRes` resource (type CRC `3be17704e64cebda`) on ChoreAgent `Olivia`, block 4.055–5.507 s, resLength 1.452.
- **Voice:** `audio/voice/367345726.mp3`.
- **Clip:** `animations/skM1_olivia/367345726.json`, with keys `[(0,'O'),(0.4,'EE'),(0.667,'O'),(1.167,'Default')]`.

**The lip-sync clips [P]:**
- There are 199. Each has exactly one String track: no bone tracks and no phoneme data.
- Keys per line: 19 on average, 2–63 in range.
- All 3,804 keys sit on a 1/30 s grid with tangent mode 1, and every clip ends with `Default` at exactly its length.
- Value counts: Default 1392, EE 689, AA 549, MM 321, I 262, U 256, LL 138, O 130, SH 45, FV 22.

**`Mouth.lua` [P, disassembled S1 bytecode, off-repo].** On agent setup, for agents that have `speaker` and `module_skeleton`, it:
- builds `"Mesh " .. FileStripExtension(ResourceGetName(Skeleton File)) .. "_mouth%s - Visible"` keys for 15 shapes: AA, Default, EE, FV, Happy, HappyB, HappyC, I, LL, MM, None, O, Scared, SH, U;
- does nothing if the AA key is missing (the creeper, for example);
- registers `PropertyAddKeyCallback("Speaker - Mouth Shape")`. The callback:
  - maps an empty or unknown value to Default;
  - maps a shape that has no mesh to Happy (for HappyB/HappyC) or else to Default;
  - sets exactly that shape's `Mesh …_mouthX - Visible` true and all the others false.

The rigs match: Jesse, Axel and Olivia have all 15 mouth meshes, and Reuben and the sheep lack HappyB/C. The `.glb` nodes are named `skM1_jesse_mouthAA` etc., and only `mouthDefault` is visible at the start.

**Lip Sync 2.0 is off [P]:** `Project.lua` sets "Enable LipSync 2.0" = false. `character.prop` inherits `module_lipsync.prop`, whose Phoneme Table, Mumble Mouth and Phoneme Base are null. So no phoneme tables or mumble mouth are used in the slice.

**Other writers of the mouth property [P]:**
- The face mood clips also key "Speaker - Mouth Shape":

  | Clip | Mouth shape |
  |---|---|
  | moodHappyA | Happy |
  | AngryA | MM |
  | FearX | O |
  | SarcasticB | EE |
  | NervousA | HappyC |
  | WorryA | MM |
  | blinkAngry | MM |
  | blinkSarcastic | Happy |

- `<char>_face_default.chore` keys it to Default at priority 100000.
- How these combine with the line's clip is unknown; see open questions.

**Eyes, blinks and expressions [P]:**
- **Joints:** they're skeletal clips. Joint hashes were resolved by brute force:
  - blinks drive `eyelidUpper_l/r` and `eyelidLower_l/r`;
  - moods add `eye_l/r`, `brow_l/r` and `jaw`.
- **Blinks** are nested chores (`<char>_face_blink<Mood>.chore`) plus additive `*_blink_add` / `*_eyeDarts*_add` clips placed in the performance chores.
- **Resource groups:** AG_EyeLids, AG_Eyes, AG_Brows, AG_Mouth, AG_Face, AG_Neck. Weights such as AG_Mouth −1 appear on blinks.
- **Base layers** come from the character prop:
  - `Walk Animation - Idle Face` = `<char>_face_default.chore` (mood clip + mouth Default);
  - `Walk Animation - Eyes` = `<char>_eyes_default.chore` (two embedded Procedural_LookAt resources).
  - `LookAtUtilities.lua` picks `<agent>_eyes_default.chore` for Minecraft.

**What the runtime must do:**
1. When chore time crosses a LanguageRes block start, resolve the landb entry (handle overrides first) and start the voice.
2. Evaluate the line's `.anm` String track at `t = choreTime − blockStart` on the owning ChoreAgent. On 174 of the 200 enabled resources, the Time curve is linear 0→1 exactly across the block [P].
3. Apply Mouth.lua's visibility rule to the rig's mouth mesh nodes. Either reimplement it, or run the original Lua if SP3/SP4 executes scripts. The Lua needs AgentGetProperties, PropertyHasGlobal, PropertyGet, PropertyGetKeys, ResourceGetName, FileStripExtension, StringToSymbol, PropertyRemove, PropertyAddKeyCallback, PropertySet and table.contains.
4. Drive the chore clock from the audio clock.
5. Handle these edge cases [P]:
   - Reuben's "Oink!" lines (367345745, 367346030) have no wav and no anm: they are subtitle-only, and the oink is an NV SFX event.
   - The 3 NARRATOR line placements sit on the `Olivia` agent.

## Voice timing

**Start and length [P]:**
- **Start:** the LanguageRes `mBlocks[0].mStartTime` in the Exchange's performance chore.
  - There are 232 resources in 60 chores, 205 of them enabled. 231 have one block.
  - One line is played twice (two blocks).
  - One block starts at −0.15 s, so playback would begin 0.15 s into the voice [I].
- **Speaker:** the owning ChoreAgent equals the landb speaker, except for the narrator.
- **Unplaced lines:** 48 landb lines have no chore LanguageRes. 29 are unprefixed choice/UI text, and 19 are voiced lines in Exchange line collections whose chores don't place them.
- **Length:**
  - `mResLength` is quantized to milliseconds (232/232).
  - On 197 of 200 enabled resources, the wav length is 0–51 ms longer than resLength (median 14 ms).
  - FSB `numSamples` is a multiple of 1152 for all 199 voice files (44.1 kHz mono), and ffmpeg decodes exactly `numSamples`.
  - The first audible sample is at 1141–1583 samples (4 files checked). That fits about 1105 samples of MP3 codec delay plus real silence.
  - So `numSamples` is an upper bound and `trailingBytes` doesn't affect timing. **The chore block is the authority.**
  - The 3 outliers (367345854, 367345853, 367345901) look like re-recorded takes.

**2D, not positional [P]:**
- The 4 characters use `Voice Speaker - Dialog Event` = `event:/Langs/Character 2D`, from character.prop and the scene overrides. `Voice Speaker - 3D Dialog Event` is unset.
- The event's pan DSP has 3D pan blend = 0 and routes to `bus:/Voice/Langs`.
- There are no `Play in 3d` or 3D-parameter overrides anywhere in the slice. **All of the slice's audio is 2D.**

**Per-line controls [P names; mapping I]:**
- **Control curves** on LanguageRes (names resolved): `Time`, `contribution`, `pan`, `LangRes Volume`, `Surround Direction`, `Surround Extent`, `LFE Send`, `pitch`, `Reverb Wet Level`, `Low/High Pass Filter Cutoff`.
- LanguageRes also carries `Langs EQ Low/Mid/High`, `Langs Low Pass` and `Langs Reverb`, which are exactly the Character 2D event's parameters.
- **Bank wiring:**
  - EQ → dsp 28, props 1000–1002;
  - Low Pass → dsp 3, prop 1000;
  - `Langs Pan` → dsp 27, prop 1001;
  - `Langs Reverb` → send level.
- **Non-default values** occur on LangRes Volume (53), EQ Low (6), EQ Mid (3), EQ High (2), Langs Reverb (2), and the legacy controls (1 each).
- `Project.lua` sets "Lang Respect Volume Contribution" = true, so voice volume is likely LangRes Volume × contribution [I].

## Event census and feature set

**Method:**
- `sound_census.py` walks all slice JSON for every `SoundEventName<N>` value and keyframed track, every `SoundEventData`/`SoundEventSnapshotData`/`LanguageRes` resource (including embedded chores), and the audio agent tracks.
- `event_features.py` resolves the events against 101, 101 Music, 101 Streaming and Master Bank, plus Common and 107, which were resolved with our own `fmod_bank`.

**What triggers sound in the slice [P]:**

| Source | What it contributes |
|---|---|
| Chore SoundEventData | 214 resources, 201 of them in scene chores and 183 of those enabled: 256 trigger blocks, 114 distinct events. Only 3 blocks start before 0. |
| SoundEventSnapshotData | 3 resources, all `snapshot:/Gen Mix Snapshots/Reuben Verb` |
| Emitter agents (4) | Event Name ×16, Play ×16, Volume ×17, Looping ×3 tracks → 16 events. E.g. `AMB_IntJesseTreehouse` at 8.68 s, volume ramping 0→0.5 |
| Music interface | Event Name ×9, Play ×8, Looping ×8, Volume ×11 tracks → `mus_autoChickenFarm` and `mus_montage2section` |
| Ambience | `Sound Ambience - Definition` → `forestStage.ambience` |
| Reverb | `Sound Reverb - Snapshot` → `snapshot:/101 Reverbs/jesseTreehouse`, intensity 0.3 |
| Snapshot emitters (6 in the scene) | SFX Mix Vol, SFX Mix EQ High/Low, MUS Mix EQ High/Mid, VOX Mix Vol Raise; tracks Active ×15, Intensity ×17 |
| Footsteps2 | 8 events (FS_Wood_Treehouse_01/02, ladder, grass, Reuben) |
| Lua scripts | **None.** There are no sound calls in `ForestTreehouse.lua` or the dlog scripts; audio is entirely data-driven. |

**Details:**
- **SoundEventData control curves:** `Time`, `contribution`, `pAN` → event param "Pan" (155), "LowPass CutOff" (155) and Langs* (20).
  - `contribution` acts as a volume (e.g. 0.132) [I].
  - 18 resources carry `Audio Logic Properties = [logic_genderSFX]`, all on Jesse NV events.
- **Music parameters** come from same-named float properties on the agent: `Section`, `Stop Trigger`, `Skip Intro`, `track 1..4 vol` (crc64 matches). They're keyed in 5 chores.
- **The ambience definition** holds one EventContext: `AMB_ForestWindLeaves`, chance 100, silent 10–15 s, play 10–15 s, volume 0, fade 0 [P layout, from the S1 type table].
- **Footsteps:** `character.prop` sets Foot Nodes = `heel_l, heel_r`, with Min/Max Height 0.05/0.075 (Reuben 0.015/0.035) and volume 0.5. Tracks: volume ×20, selected bank ×4.

**Banks used:**
- Common 121, 101 13, Master Bank 9, 101 Music 5, 101 Streaming 3, plus closure-only chores (107 and 104).
- One event is missing everywhere: `104 … SFX_witch_potionBomb_01`.
- Two SoundEventData symbols stay unresolved.

**Minimum feature set for the event player** (deduplicated over the 151 events):

| Area | Needed for the slice |
|---|---|
| Timeline | A 48 kHz sample cursor. 151 timelocked singles, cut at box end, including 4 sample-aligned music stems. 31 async multis (playMode 2 / selectionMode 1, weights 1). One-shots end when the timeline is done. |
| Parameter sheets | 17 programmer instruments on `LangRes Trigger` [0, 1.00001). Its default is 0, so they're active at start. In NV SFX events (15 + 3) there is no LanguageRes, so they're silent [I]. |
| Loops and transitions | 7 loop regions in 6 events. 8 transition regions/markers with parameter conditions: Skip Intro ≥0.765, Stop Trigger ≥0.675/0.55, Section ranges. Quantization unit 1/2 × multiplier 2/4 on tempo markers (137/140 bpm, 4/4). |
| Parameters | Game-controlled only: Pan, LowPass CutOff, logic_genderSFX, track N vol, Section, Skip Intro, Stop Trigger, Langs*, Intensity. Seek speed 0. |
| Automation | 32 parameter → bus-volume curves (gender track switch, music stems). DSP parameters: lowpass cutoff ×127, pan ×113, 3-EQ gains 17×3. Send level. 2 timeline fadeGain curves with curve shapes. |
| Modulators | Random pitch ×16, random volume ×4. |
| Streaming | 14 streamed waveforms (music, ambience). 280 distinct waveforms, about 814 s in total. |
| Event DSP | Lowpass (3), pan stereo position (27), 3-EQ (28), compressor (18) ×2, plugin "FMOD Tremolo" ×1, sends to `bus:/Reverb`. |
| Mixer (Master Bank) | A bus tree with volumes (SFX −0.8 dB, Music −1, master −6). 3-EQ on most group buses. Compressors on `bus:/SFX` and `bus:/Music`, **sidechained from `bus:/Voice/Langs`** (dialog ducking). A limiter (11) on master. SFX reverb (19) on the `bus:/Reverb` return. Per-bus sends. |
| Snapshots | 8, with priority 17 (jesseTreehouse) or 7 and intensity 0–100. They target bus volumes, send levels, 3-EQ, and compressor and SFX-reverb parameters; jesseTreehouse alone has 25 entries. |
| Not needed | Scatterers, nested event instruments, loop-count instruments, trigger delay or chance, instrument quantization, AHDSR, distance/cone parameters, doppler, VCAs. |

**DSP identities [I-strong]:** each effect's stored parameters match FMOD's public parameter lists.

| DSP type | Effect | Stored parameters |
|---|---|---|
| 28 | THREE_EQ | gains, then 400/4000 Hz crossovers, slope 1 |
| 3 | LOWPASS | cutoff, resonance |
| 27 | PAN | 21 parameters: extent 360, separation 60, 3D min/max 1/20, pan blend 0 |
| 18 | COMPRESSOR | threshold 0, ratio 2.5, attack 20, release 100/200, sidechain |
| 11 | LIMITER | release 5, ceiling −2 |
| 19 | SFXREVERB | 13 parameters, defaults decay 1500 ms … dry −80 |

## Backend options

- **flutter_scene's audio contract** [P, read in the 0.24.3 pub cache]:
  - `AudioEngine` / `AudioVoice`: start, pause, stop, volume, pitch, looping, bus, positional, update3d;
  - `AudioBus`: volume only;
  - no scheduling, seek, loop regions, filters or sends.
- **flutter_scene_soloud 0.2.0** (MIT, bdero) [SRC]: implements that contract over flutter_soloud ^5.1.2, so it inherits the same limits.
- **flutter_soloud 5.2.0** (MIT; SoLoud is zlib) [SRC]:
  - **Has:**
    - native mp3/ogg (and more) decoding, with buffer and pull streams;
    - `playScheduled` / `playClocked` / `stopScheduled` / `fadeScheduled`, sample-accurate on the engine clock since 4.1.0 (July 2026);
    - half-open `[start, end)` loop regions, seek, relative speed, pan, and per-voice and per-bus fades;
    - nested mixing buses with filters (biquad, parametricEq, freeverb, compressor, limiter, pitchShift, echo, AM);
    - 3D audio;
    - `getEngineTime`, `getPlayheadTime`, `getOutputLatency`; default `bufferSize` 2048.
  - **Lacks:**
    - aux sends and sidechain inputs;
    - FMOD-exact DSPs;
    - scheduled seeks for quantized transitions;
    - full-resolution PCM decode (`readSamplesFromMem` returns downsampled values).
- **flutter_scene_fmod 0.1.3** (MIT wrapper) [SRC]:
  - You download the FMOD SDK yourself, which needs an fmod.com account and the FMOD EULA. It's verified only on 2.03.14 and macOS.
  - It exposes banks, events, Studio buses and the raw `FmodAudioEngine.system`. Programmer-sound callbacks aren't wrapped.
  - Loading 1.06 banks in 2.03 is untested here. FMOD says 2.03.03 fixed loading of banks ≤1.08.
  - **As an oracle:** FMOD's NRT WAV writer could render reference WAVs silently [SRC, unverified].
  - The exact-version oracle is the game's own `s1/fmod.dll` + `fmodstudio.dll` (PE32 x86, 1.06.02 — the version is recorded in docs/formats/audio.md; only the PE32 format was confirmed here). It would need Windows or Wine.
  - Shipping FMOD would conflict with D5 = A.

## Recommended architecture

1. **`packages/mcsm_audio`** (pure Dart, no Flutter):
   - **Event player:** loads `events.json` (extended as in point 5) and plays events deterministically on a 48 kHz sample clock, with the feature set above.
   - **Mixer:** the Master Bank graph with sends, sidechain compressors and snapshots.
   - **DSPs:** FMOD-equivalent types 3, 27 (2D), 28, 18, 11, 19, plus tremolo.
   - **Tests:** an offline `renderToWav` for golden tests.
   - **Telltale bridge:**
     - SoundEventData blocks: start; stop looping events at block end [I]; seek when the start is negative [I];
     - LanguageRes, emitters, music;
     - an ambience scheduler;
     - reverb and snapshot interfaces (Telltale intensity 0–1 → FMOD 0–100 [I]);
     - footsteps (heel-height hysteresis [I]);
     - parameter binding from control curves, same-named agent properties and `Audio Logic Properties` [I].
2. **Decoding behind a `PcmSource` interface:**
   - Target: pure-Dart Vorbis and MP3 decoders, with public-domain stb_vorbis / minimp3 as reference. This is our own tooling and is web-portable.
   - Interim: native decoders through build hooks, which desktop-first allows.
   - Stream the 14 long waveforms.
3. **Output:** a flutter_soloud push buffer stream (f32, 48 kHz stereo).
   - Render in a background isolate, about 50–100 ms ahead.
   - **Chore/lip-sync clock = rendered samples − output latency.**
   - Not recommended: using only SoLoud's own graph. It can't do sends or sidechains, and this scene uses both.
4. **Phasing:**

   | Phase | Content |
   |---|---|
   | P0 | Spike |
   | P1 | Voice + lip sync (the Character 2D path, the `bus:/Voice/Langs` chain) |
   | P2 | SFX one-shots |
   | P3 | Music loops and transitions |
   | P4 | Ambience, emitters, snapshots, reverb, ducking |
   | P5 | Footsteps |

5. **Converter fixes needed first:**
   - add Common.bank (and Common Streaming) to the slice;
   - carry `.ambience` records and `_Project.soundeventbankmap`;
   - in `events.json`, emit effect parameter defaults (PMEF), parameter → DSP/send controller routes, and snapshot (SNAB) entries. Today effects carry only `dspType`.

## Open questions, ranked

1. **P0 spike** (decides the architecture): a Dart mixer feeding a flutter_soloud push stream on macOS — underruns, latency, CPU — plus the decode path.
2. **Oracle:** the user's decision on an FMOD account and EULA (2.03 + NRT renders), or a Windows/Wine box for the game's 1.06 DLLs. Without one, the mix maths stays inferred.
3. **Engine semantics** (RE in GameApp.exe):
   - how properties bind to event parameters;
   - how emitter and music Play, Looping and Fade Time stop;
   - whether a block end stops the event;
   - whether `contribution` and volume floats are linear or dB;
   - the ambience scheduler.
4. **FMOD runtime maths:**
   - snapshot blending (priority, intensity);
   - the 3-EQ crossover, SFX reverb, compressor/sidechain and lowpass algorithms;
   - curve shapes;
   - dB UI maps (−42 → −80).
5. **Music transitions:** quantization units 1/2, transition flags 0–5 and the legacy bool, playlist mode 2 (random or shuffle).
6. **Mouth-shape precedence:** the lip-sync clip vs mood/blink clips (priorities, AG_Mouth weights), and Time-curve scaling for the 26 non-linear LanguageRes.
7. **Footstep detection:** what the heel height is measured against, and how the material is chosen (`Footstep Walk Boxes`, Selected Footstep Bank).
8. **MP3 codec delay:** about 1105 samples (25 ms), against FMOD's FSB MPEG alignment.
9. **Exchange lines missing from chores:** the 19 voiced lines, and the LanguageRes chore flags 0x100 / 0x200.
10. **Leftovers:** the 2 unresolved SoundEventData symbols, the missing 104 event, and the "FMOD Tremolo" plugin's parameters.

## Files saved

- **Repo** (scripts only, no game data), in `research/2026-10-10/sp3/audio/`:
  - `crc64.py`, `chore_summary.py`;
  - `sound_census.py`, `voice_timing.py`;
  - `resolve_bank.dart` (run from the repo root);
  - `event_features.py` (takes `--ambience`), `feature_totals.py`;
  - `param_routes.py`, `pan_params.py`, `pan_census.py`, `mixer_summary.py`.
- **External drive** (game-derived), in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/audio/`:
  - `sound_census.json`, `voice_timing.json`, `event_features.json`;
  - `banks/`: Common.bank, 107.bank, Master Bank(.strings).bank, and the resolved `Common.events.json` / `107.events.json` (with model);
  - `forestStage.ambience`, `_Project.soundeventbankmap`;
  - `lua/`: the Mouth, PlayerChoice, LookAtUtilities and Project disassembly;
  - `symbol_candidates.txt`.

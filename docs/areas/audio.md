# Audio: banks, the event player, the mixer and the bridge

## What it is

Audio reproduces the shipped games' sound: Telltale's sound rules feeding FMOD Studio's event and mixer semantics (1.06
for S1, 1.09 for S2), matched bit for bit by our own code. No FMOD runtime is used; the game's FMOD DLLs serve only as a
dev-time oracle. The engine is prismarine's (`prismarine_audio`, its Dart render and `prismarine_audio_out`, its native
render in the output device's callback; prismarine's `docs/areas/audio.md` and `audio_out.md`) and mcsm adapts FMOD's
banks and Telltale's rules onto it. The behaviours where FMOD 1.06 and 1.09 differ are data of prismarine's model that
the adapter sets from the bank's format version: `Placement.fill`, `EventDef.oneShot` and the lowpass's
`DspEffect.passAtTop`. The format and behaviour facts are in [audio](../formats/telltale/audio.md),
[sound-runtime](../formats/telltale/sound-runtime.md), [fmod-bank](../formats/telltale/fmod-bank.md) and
[fmod-runtime](../formats/telltale/fmod-runtime.md).

## Code

- `packages/fmod_bank`: the bank parser and rebuilder, FSB5, the event model and `resolveEvents`
  ([pipeline](pipeline.md)).
- `packages/mcsm_audio` (pure Dart), which exports prismarine_audio. `lib/src/fmod/` is the FMOD adapter: `FmodModel`
  reads `events.json` records into prismarine's model, `EventBank`, `SliceAudio` with the bank load order and `blob()`,
  `fmodEngine`, the low-level voice event, the prefetch, the volume prefs (`player_volume.dart`) and the buses of extra
  banks' events (`extra_buses.dart`). `lib/src/bridge/` is `AudioBridge`, the exe's sound rules over the runtime
  (`bridge.dart`, `bridge_chores.dart`, `bridge_frame.dart`, `bridge_sources.dart`, `bridge_space.dart`, tested per part
  in `test/bridge_*_test.dart`), with Telltale's rules as prismarine's commands and `AudioRules` in `sound_rules.dart`
  and the session log in `session.dart`.
- `prismarine_audio` (prismarine): the engine. The project model, `EventPlayer`, `EventInstance`, `MixerGraph`, strips,
  DSPs, mix states, `AudioEngine` with its commands and `AudioRules`, `LockstepAudio`, `projectBlob`, `PcmSource` and
  `WavWriter`; the parity writer in `package:prismarine_audio/testing.dart`.
- `prismarine_audio_out` (prismarine): the native render in its crate (`native/src/mix/`, one module per Dart file that
  it mirrors), `NativeAudioEngine` and `NativeMixerPort`, the decoders over the vendored minimp3 and stb_vorbis, the
  decoded-audio cache, streams, the `cpal` device, the push ring for `--mixer=dart` and `RenderIsolate`.
- `packages/mcsm_audio_out` (Flutter): `sliceNativeEngine` (a slice's native engine with Telltale's rules),
  `AudioOutput` (FMOD's command ring latency), `SliceSamples`, `mapSliceAudio` (`packed_audio.dart`) and the slice's
  Dart mixer on a render isolate (`SliceRenderIsolate`).
- `prismarine_cargo` (prismarine) builds the Rust crates from package hooks and `prismarine_math` holds `libm.dart`, the
  Dart port of the Rust `libm` crate.
- `apps/mcsm_player/lib/src/sim/audio_preload.dart`: the scene-scoped preload of decoded audio.

## How it works

### The bridge (Telltale's side)

Chore sound and voice resources, emitters, music, ambience and Lua's sound calls become bridge commands at exact frames.
The listener is the camera, the listener interface's `Sound Listener - Listener Agent` or the camera's `Audio Listener
Override` and a player origin moves sounds along the camera's direction unless the event ignores it
([sound-runtime](../formats/telltale/sound-runtime.md) "The listener"). A channel sounds at its record's agent (a chore
agent or an emitter), while music and ambience are at the world origin. Positions come from the world model in the
Telltale frame, not the mirrored render frame. `SetSpatial` carries azimuth, distance and the cone angle; FMOD's
auto-distance parameters, rolloffs, extent and panning follow 1.06 ([fmod-runtime](../formats/telltale/fmod-runtime.md)
"3D events"). A volume set before the first play is the start volume, as the exe's setVolume before its start. A speaker
without a Dialog Event plays its voice through the low-level path on `bus:/Voice`. Music drifts between scenes on
`SoundStartMusicDriftForSceneChange` and picture and sound switch together at scene changes.

With the mod Original Game Fixes the sounds of a chore do not break off as the chore ends (`bridge_rests.dart`). A sound
with less than 2 s left plays out, an event with a release of its own takes it, a longer sound fades in 0.4 s and music
in 1.5 s. A voice line that the mod gave its whole recording plays out up to 0.8 s, and the next line of its speaker ends
it. Mix events, snapshots, `Stop Trigger` in S1 and all other stops stay the exe's.

With the mod the bridge also fades the music that a scene leaves behind (`_fadeOrphans`,
[the quirk](../quirks/Q-audio-orphan-music-across-scenes.md)). `AudioScenes.script` gives the script of the part of the
episode that plays. A track whose script has changed fades over `leftMusicFade` once a scene other than the interface has
shown for `leftMusicRest`. It stays an orphan meanwhile, thus a scene that asks for it takes it over at the volume that
it has and brings it back up.

### The event player and mixer (FMOD's side)

Events resolve to timelines, parameter sheets, instruments and samples. Automation, modulators, transitions, scatterers,
nested events and timelocked boxes (repeated to fill the box) play as 1.06 does. Polyphony limits fail or steal as
FMOD's behaviour modes say. Snapshots blend volumes in linear gain, each entry at its automated value where it has
automation and S2's mix events drive their nested snapshots the same way. A bus property that no active snapshot touches
takes its stored value again, which returns an effect parameter when the snapshot that moved it stops. The EventInstance
volume is the master track's fader gain and post-fader sends follow it. The DSPs (lowpass, three-EQ, pan, limiter,
tremolo, compressor, reverb, echo, sidechains) follow oracle measurements; a sidechain tap feeding several keyless
compressors is bug-compatible on purpose. Real time plays each command FMOD's default ring (4096 frames) after its game
time, as the original does ([sound-runtime](../formats/telltale/sound-runtime.md) "Latency").

The game's volume prefs scale the mixer's top buses through a mix state each, after every snapshot
(`player_volume.dart`): Volume Master the master bus, Volume Music `bus:/Music`, Volume Voice `bus:/Voice`, Volume Sound
`bus:/SFX` and Volume Ambient `bus:/Ambience`. The games' menus set the first two alone, and Settings, Audio sets all. A
volume at 1 has no mix state. An episode's session sends its prefs' values when they change (`pref_volumes.dart`). The
main menu's output, the setup's output and the session of S1's menu scene play at the same values
([player](player.md) "Settings").

### S2: FMOD 1.09

The facts are in [fmod-runtime](../formats/telltale/fmod-runtime.md) "FMOD 1.09 (S2)" and the
[design](../superpowers/specs/2026-11-03-s2e-audio-design.md).

- S2's buses mix in 5.1 (FL FR C LFE SL SR), as 1.09 does with the Master Bank's 5.1 buses and the master is folded to
  stereo as FMOD's output stage folds it on a stereo device. S1's buses stay stereo and do not take this path.
- An S2 event strip whose layout is 5.1 runs in the widest format of what feeds it (`EventFormats`, part of the native
  model). A strip runs stereo up to a surround PAN and 5.1 after it.
- The surround panner (S2's PANs in mode 2 with a 5.1 target) pans by VBAP, arcs cut at the speakers, stereo distributed
  or discrete, as traced in `fmod64.dll`.
- 1.09's DSPs are the multiband EQ, the channel mix, the object pan (silent: no object output) and the compressor's
  unlinked mode. The per-channel DSPs run 5.1 as three stereo pairs through twins.
- The instruments are timelocked multis, the left trim, 1.09's play-once timelocked waveforms and its one-shot looping
  timelocked singles, all from the bank data (the bank's format version).
- 1.09's lowpass is not bypassed at 22 kHz and S2's "LowPass CutOff" filters at its default; S1's 1.06 bypass stays.
- On 5.1 the SFX reverb (the cave snapshots' wet-only reverb) takes the six channels' sum and gives all six outputs an
  equal, uncorrelated tail at the level that FMOD measures. A quad source (S2's one, `AMB_Cave_CreakyDirty`) makes its
  strip run in 5.1 with its rear pair on SL and SR.
- S2's channel stops are FMOD's immediate stop, not through `Stop Trigger` (`EngineRules.immediateStops`, sent as
  `StopChannel.immediate`), as Minecraft2.exe stops every channel ([sound-frame](../formats/s2/sound-frame.md) "Stops
  and start positions"); a one-shot with under 0.5 s left still rings out. S1's stops keep `Stop Trigger` or the
  fade-out. An event that loops and whose `Stop Trigger` drives nothing gets the fade-out in place of the parameter
  [INF] (`stopsByTrigger` in `sound_rules.dart`). No loop region, transition, automation curve or parameter sheet of
  such an event reads the parameter. In S1 these are `mus_PreviouslyOn` and `mus_nextTimeOn`, which otherwise loop on
  into the episode.
- An immediate stop ends a paused instance at once with its nested snapshots, as FMOD does, while a fade-out stop waits
  for the resume ([fmod-runtime](../formats/telltale/fmod-runtime.md) "Paused instances"). A checkpoint reload from the
  death screen stops the paused mix events, which keeps them from filling the 64 snapshot slots.
- S2's bridge follows Minecraft2.exe's sound frame ([sound-frame](../formats/s2/sound-frame.md)), after the controllers'
  update and before the scripts, the chore values and the Periodics. Chore sounds and voices go out in their frame. The
  modules' commands (music, emitters, ambience), Lua's plays and footsteps go out at the next frame. Event emitters
  start in the exe's play list, one per frame in request order, each asking at its agent's setup and again at a changed
  volume or parameter. A music fade-in steps from its second frame and a fade-out stops a frame after it reaches 0.
- On the treasure room's run every start (chore sounds, voices, music, ambience, the nine mix events, footsteps, UI
  sounds) is on the exe's frame and the volumes and parameters that the bridge sends equal the exe's on the same frames
  (`research/2026-11-03/s2c3/compare_values.py` against the harness's `fmod` values).
- The treasure room's events render as the 1.09 oracle renders them with its nine mix events running: residuals of −79
  and −74 dB (music), −75 (combat), −67 (voice), −56 to −66 (UI) and −49 dB (ambience) and −67 dB past the first block
  for a mono body hit. The random footsteps and chicken are within a standard deviation of the oracle's level over eight
  seeds.

### The native render

prismarine's native engine renders in the `cpal` callback (48 kHz stereo, 1024-frame periods where the device allows)
without allocation. The output converts that mix to the format of the chosen device and plays it unchanged on a 48 kHz
stereo float32 device; its limits, threads, maths and the device choice are in prismarine's `docs/areas/audio_out.md`.
mcsm creates it with `sliceNativeEngine` from the slice's `blob()`, the voice lines under `<slice>/audio/voice/` and
Telltale's `AudioRules`. Banks and voice lines go by the paths that they have in their overlays' folders
(`sliceDiskPath`). For a packed overlay `mapSliceAudio` maps each of its stored audio entries to that path (prismarine's
`mapSoundRange`) and the decoders, the cache, the streams and the native engine read the entry's bytes in the archive.
Decoded PCM, the mix and `audio.wav` are identical on macOS, Linux and Windows, arm64 and x86-64. `--mixer=dart` renders
the Dart engine on a render isolate and pushes its PCM into the same device. `AudioOutput.start` opens the device once:
a native mixer that opens no device throws and the caller plays on silent, as the Dart mixer would open the same device
and fail again. Each output is one stream of the device. Its caller gives it an owner and the log has a line at each open
and close with the owner and the count of the process's open outputs, such as
`audio output opened for the main menu, 1 open: <device>, <format>` or
`menu backdrop: audio output closed for the session of ep101, 0 open`. On Linux the device is a PulseAudio sink, which
PipeWire's pulse server also serves, or ALSA's default device when no PulseAudio server answers (prismarine's
`audio_out.md`). The chosen sink plays from the first stream. An output whose sink goes away plays the default sink
until a sink of that name is back.

### Extra banks

`SliceAudio` loads the events that a mod's `borrow.yml` takes from banks of other episodes ([guide](../modding.md)
"Borrow"), after the slice's banks and with these events alone. They feed the buses of the season's own mixer. The mod
Original Game Fixes borrows 249 sounds that the scenes of an episode ask for in vain, most of them in the recaps
([quirk](../quirks/Q-audio-events-outside-episode-banks.md)). The isolates of the output get the mods with a `SliceSeed`.

`SliceAudio.load(slice, extraBanks: [...])` loads bank folders of any overlay after the slice's banks, each under its
overlay and its own name, such as `s2 Common`, which keeps its waveforms' keys apart from those of the slice's bank of
the same name. An event resolves to the first bank in load order that holds it and the slice's own events keep their
banks. The buses that the extra banks' events feed and the slice's mixer lacks join the mixer from the first extra bank
with a mixer, with their volumes, effects and the buses above them up to that mixer's master, in the slice's channel
layout. The bus under that master feeds the slice's master, its volume raised by the one master's volume and lowered by
the other's and an event sounds at its own mixer's level. The extra mixer's master effects do not apply; the slice's
master effects do.

The player's output and a capture's engine load the banks that the game's extensions ask for
(`GameExtension.audioBanks`, [runtime](runtime.md) "Extensions"). The UI mod asks for S2's Master Bank and Common in S1
sessions: S2's `UI_SFX_Dialog_Tutorial` and `UI_SFX_Notification` in the treehouse's mixer render within 0.00001 dB of
their level in Ep201's (`test/extra_banks_data_test.dart`, a sine at volume 0.8). A sound that an extension starts
(`GameExtension.takeSounds`) plays on ids from 2^30 as an aside start (prismarine's `StartEvent.aside`). An event's
random variations come from a seed that counts the starts before it and an aside start counts apart from the game's. The
game's later events draw the same variations as without the extension: D1's audio matches its audio without the UI mod's
notification except the notification itself, 19.13 to 21.86 s.

### Preload and streams

Preload signals from the game (ScenePreload, the dialog lookahead) fill a native, scene-scoped cache of decoded audio
before it is needed. The cache drops what the last two scenes did not want and the oldest entries that nothing holds
while it is over its budget (256 MB in real time, `PRISMARINE_PCM_BUDGET=<MB>`). A bound source holds its entry. Every
30 s of game time within a shown scene and at a scene change, the mixer lets go of the sources that no live sound or
queued start can play (`SimAudioPreload.afterTick`); a sound started again binds again, a hit while the cache keeps it.
A jump about to fall in a streamed sound gets a stream tap prefetched at its destination; captures do not stream.

## How to check it

- Parity: `dart run packages/mcsm_audio/tool/native_parity.dart <slice> <dir>` writes a session through the FMOD adapter
  and prints the Dart render's checksum and `cargo run --release --example parity -- <dir>` in prismarine_audio_out's
  `native/` (the pinned or linked checkout) replays it natively and must say IDENTICAL. The sets: every Ep101 event
  (`6fb5a23ba4b71fd6`, 60,873,600 samples), `--spatial` on Ep101 (`0bd9dde02d21eb0b`), Ep102 (`f8f78c92dd307051`), Ep104
  (`9e984e4440bfd559`), the treasure room (`b9d0a293ae8bd24d`) and the synthetic slice (`97075e65ddf1f5df`).
  `--only=<regex>` picks events and `--session=<jsonl>` replays a recorded session, as for the Ep201 cave windows. A
  deliberate change to the render updates these checksums.
- `test/native_mixer_test.dart` in `mcsm_audio_out` checks the native engine against the Dart one over the slice; its
  decode, cache and stream tests run prismarine_audio_out over the slice's files. `test/bridge_codec_test.dart` holds
  the bytes of the bridge's snapshot codec for every command form.
- The D1 capture's `audio.wav` is part of the D1 reference ([testing](testing.md)).
- Against FMOD 1.09 (S2): the render oracle in `research/2026-11-03/s2e1` (its README).
  `packages/mcsm_audio/tool/render_event.dart <slice> out.wav <seconds> <event> [--also=<mix event>] [--voice=<file>]`
  renders our side and `compare.py` aligns and compares. `test/dsp109_test.dart` compares the multiband EQ with the
  oracle's renders at the frames that `test/fixtures/dsp109_oracle.json` keeps, which `dsp109_fixture.py` derives from
  the renders' archive `$MCSM_DATA/evidence/s2e1/oracle/dsp.zip`.
- Against FMOD 1.06: a capture with `MCSM_AUDIO_SESSION=1` writes the bridge's commands to `audio_session.jsonl`.
  `mcsm_audio/tool/session_levels.dart` replays it per bus and event and
  `research/2026-10-18/session-oracle/render_session.py` renders the same session through the game's FMOD 1.06 in the
  CrossOver bottle (dialog-free, exit cleanly). A level that is wrong while these agree is the bridge's, checked against
  the exe's own FMOD calls through the oracle.
- `packages/mcsm_game/tool/route_audio.dart` produces a route's audio session headless, booting as the player does, a
  debug run's drive included. From a run's snapshot with `--resync` the session opens with every channel that the bridge
  held and renders on its own; `research/2026-11-03/s2c3/render_session109.py` (`--realtime` for streamed music) renders
  it through FMOD 1.09.
- `--audio=mute` keeps the clock but silences the output for unattended runs.

## Open items

- The fade-out stop of a looping event whose `Stop Trigger` drives nothing is inferred, not checked against the exe.
  The check runs Ep102's Previously On in the Wine oracle with `$MCSM_DATA/evidence/carry102/prevon.txt` and reads the
  FMOD calls on `mus_PreviouslyOn`'s instance after the Nether transition starts `mus_minecart5section` (about 66.4 s
  on that route). The rule holds if the exe stops the instance or it ends there. S2 has 10 such looping events
  (`MUS_Prismarine_100_Colossus_A`, `MUS_Blackhole_ABC`, …), all stopped at once by S2's immediate stops.
- Blends between 0 and 1 of the 3D parameters, discrete stereo in 3D and the emitter record's agent field are inferred
  [INF].
- Stream reads still take the stream's mutex, shared only with its feeder.
- A mixer restart after a fast-forward or snapshot resyncs playing sounds at their positions, not sample-exact.
- WASAPI output is not checked by ear on real hardware. PulseAudio output is checked on the workstation's PipeWire by
  a recording of the sink's monitor and by the sink of each stream in `pw-dump`, not by ear. The ALSA fallback is
  checked only by its device list.
- S2's 5.1 reverb's impulse puts about 3 dB more into its first 200 ms and 2 to 3 dB less into the tail than FMOD's; its
  noise level matches.
- S2's 8 scatterer events whose 5.1 tracks feed a 5.1 master with a stereo-mode PAN into a stereo input bus
  (`sfx_Spider_scatter_lp`, `vox_prismarine_guards_Scatter`, `fol_chest_box_search_rummage_random`, …) render 8 to 11 dB
  over FMOD 1.09 per spawn, untraced
  ([KD-ep201-scatter-loop-level](../known-differences/KD-ep201-scatter-loop-level.md)).
- 3D panning onto 5.1 (one panner) follows the mono law [INF]. FMOD's 64-sample channel fade-in and a mono event's
  louder first block are not modelled, and the treasure room's whole mix through the 1.09 oracle from the bridge's
  session is not checked yet.
- The exe sends a footstep's 3D attributes again each frame while it plays, where the bridge sends them once and it
  computes a deferred sound's position against the next frame's listener (angles within a degree).
- An S2 scene that closes and opens again in one frame makes the bridge stop the old agents' emitter instances and play
  the new agents' through the play list, as Minecraft2.exe does ([sound-frame](../formats/s2/sound-frame.md) "An
  emitter's agent made again"). The port's banks do not hold the list back and its list takes the agents in the
  manifest's order, not their setup order and its restarts can come a few frames before the exe's and in another order
  (`$MCSM_DATA/evidence/audio2/oracle/xara` frames 183–197; not yet run on the port).

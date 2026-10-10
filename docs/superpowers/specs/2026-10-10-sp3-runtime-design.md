# Runtime core: design (sub-project 3)

**Status:** approved through the SP3 decisions (`docs/memory/decision-sp3-runtime.md`; proposal `2026-10-10-sp3-runtime-proposal.md`). The process gates are delegated (`feedback-autonomy`), so the details below are executor rulings, recorded here.

**Inputs:**
- Research:
  - `research/2026-10-10/sp3/REPORT-chores.md`: chore playback, traced in GameApp.exe;
  - `REPORT-look.md`: the S1 shading model, from the shader packs;
  - `REPORT-audio.md`: audio, lip sync and the event census;
  - `REPORT-scenario.md`: the treehouse opening.
- Formats: `docs/formats/*.md`.
- Converted data: the SP2 slice, episode-scoped since 2h.

## Goal

Play the S1 Ep101 treehouse opening in our own engine, faithfully, from the converted slice:
1. scene open;
2. the slot-1 blocker idle;
3. `cs_treeHouse_1` (13.45 s): animation layers, nested chores, blocking transforms, camera cuts and lens, visibility, Olivia's line with voice and lip sync, SFX, music, ambience, reverb and snapshots;
4. "choices available", with the 4 choices and their text;
5. the 7 s idle exchange that sets the choice timer;
6. the timeout default choice → `cs_treeHouse_5`, the post-choice idle killer, then `cs_treeHouse_7`.

That is about 50 s of continuous cutscene, rendered in S1's look and mixed like S1's audio.

**Success** = a desktop app that plays this in real time with sound, plus two automated checks:
- a timestamped event log that matches the chore data (cuts, line starts, visibility, music start, timer);
- offscreen frames at chosen times, compared by eye against public playthrough footage. The footage is a reference only and stays on the drive.

### Non-goals

- **The dialog executor and flow format (SP4).** A hand-written Dart driver stands in for it. It uses only the runtime API, the same API SP4 will drive.
- **UI and saves (SP5).** The choice list and subtitles appear only in the event log and a debug overlay.
- **Walking/navigation and WalkBoxes:** the opening doesn't use them.
- **Struggle/QTE.**
- **S2.**

## Architecture

```
packages/mcsm_chore/        pure Dart: the chore engine (controllers, curves, mixers, tracks)
packages/mcsm_audio/        pure Dart core: event player + mixer graph + DSPs; PcmSource interface
packages/mcsm_audio_out/    Flutter: flutter_soloud PCM sink; native minimp3/stb_vorbis decoders (build hooks)
packages/mcsm_look/         Flutter: .fmat material families, light selection, light composer, fog
apps/mcsm_player/           Flutter macOS: scene host, binds everything to flutter_scene, runs the driver
```

**Dependencies:**
- `mcsm_chore` and `mcsm_audio` read only converted data: chore JSON, clip GLB + JSON sidecars, `events.json`/`model.json`, manifest.
- None of them reads the original game files at runtime.
- `telltale` is a dev dependency only, for tests that cross-check against original data.

### Data flow per frame (from REPORT-chores "Per frame")

1. **Clock.** The audio output reports rendered samples minus latency; that is the master time. Without audio (tests), a fixed step.
2. **Advance** all root controllers (dt × timeScale): loop wrap, end-pause hold, end → callbacks → stop and release.
3. **Driver / script step** (the D1 driver; later SP4).
4. **Chore evaluation.** For each active ChoreInst and agent, evaluate `Time`, `contribution` and `additive` at chore time and set each resource controller's time, contribution and additive mix.
5. **Agent evaluation:**
   - skeleton pose = per-bone priority mixer over the clip samples, then the bone rule (already baked into the GLB clips; mixing is linear, so mixing the baked values is exact);
   - property values (Visible, Active Camera, Lens, Light keys, Sound keys, Mouth Shape);
   - mover/blocking transforms.
6. **Apply to flutter_scene:**
   - joint local transforms;
   - node visibility (agents, and mesh nodes, including the mouth meshes);
   - the active camera (`Active Camera` minus the `"<chore>:"` prefix; lens → FOV);
   - per-object light parameters (look).
7. **Audio bridge:** chore SoundEventData and LanguageRes crossings → event player starts/stops. Property-driven emitter, music, ambience, reverb and snapshot state → event parameters and the mixer.

## Components

### `mcsm_chore` (the chore engine)

**Model (PROVEN rules from REPORT-chores §1–10):**
- `Controller`: time, length, timeScale, priority, own and effective contribution, additiveMix, flags (playing, paused, looping, endPause, timeSynced, active), parent/children, fades, callbacks.
- `ChoreInst` per playing chore (remap map, parent ChoreInst for nested ones); `ChoreAgentInst` per agent.
- **Resources:** each enabled resource gets a child controller. Its length is `mResLength`, its priority `mPriority`, and its time comes only from the curve. Blocks are ignored at runtime.
- **Curves:** `KeyframedValue` evaluation with tangent modes 1 stepped, 2 linear, 3 Catmull-Rom, 4 flat. Values hold before the first key and after the last.
- **Mixer:** sorted by priority; equal priorities blend with contribution-normalised weights; groups are lerped by weight; the 0.99999 early-out; additive layers accumulate, scaled by the "remaining" term (masks).
- **Bone-group masks:** `mResourceGroupInclude` per bone. The membership table comes from the skeleton JSON (SP2b).
- **Chore end:** release the pose, unless end-pause is set.
- **Joint 0:** from the pose layer; `#root` is skipped.
- **Nested chores** on resource controllers; agent remap through the parent chain; `default` → the owner agent.
- **Property tracks:** strings and bools step; the highest priority wins (INFERRED, flagged).
- **Inputs:** chore JSON (SP2a mirror), clip GLB samplers and sidecar JSON values, skeleton JSON (bone groups), prop JSON (agents' `Walk Animation - Idle/Idle Face/Eyes`).
- **Outputs:** per agent, a `Pose` (joint → TRS), a `Map<propertyKey, value>`, and a mover transform.
- **Tests:**
  - unit tests per rule, against synthetic chores;
  - data tests over the treehouse chores: every chore evaluates at sampled times with no error; selected values match hand-checked expectations, e.g. `cs_treeHouse_1`'s `Active Camera` at 8.27 s = `cam_olivia_OTS`, Reuben `Runtime: Visible` false at 9.07 s;
  - a cross-check of curve evaluation against the original `.anm` keys through `telltale`, in tests only.

### Idle slots and characters' base layers

- **Slots:** `setIdle(slot, chore?)`, with slot base priority −500 (`Project.lua`) and immediate transitions.
- **Base layers:** characters' prop chores (`Walk Animation - Idle`, `Idle Face`, `Eyes`) play looping underneath, at the lowest priority.
- The exact under-exchange priorities are REPORT-chores open question 1. Ruling: base layers at priority −1000, idle slot at −500, exchange chores at their dialog priority, with 9900 seen in the data. If characters pop, revisit with a trace.

### Lip sync (D5)

- LanguageRes resources carry the line's lip-sync clip. Its sidecar holds the `Speaker - Mouth Shape` string track.
- That value runs through the property mixer. Then `Mouth.lua`'s rule (reimplemented) sets exactly one `…_mouth<Shape>` mesh visible: empty or unknown → Default; HappyB/C fall back to Happy, then Default.
- Mood and blink clips write the same property at their own priorities. The mixer resolves precedence (REPORT-audio open question 6, INFERRED).

### `mcsm_audio` (D3)

- **Event player:**
  - plays from SP2g `events.json`, extended by the 3a converter fixes (effect parameters, routes, snapshot entries);
  - a 48 kHz sample cursor;
  - timelocked singles cut at box end; async multis (playMode 2, selection 1);
  - programmer instruments on `LangRes Trigger` (voice);
  - loop regions and conditional transitions with quantization/tempo;
  - parameters with automation curves; random pitch/volume modulators.
- **Mixer:**
  - the Master Bank bus tree with volumes;
  - DSPs: 3-EQ, lowpass, pan, compressor with sidechain, limiter, SFX reverb, tremolo;
  - sends to the reverb return;
  - snapshots (priority and intensity);
  - dialog ducking through the sidechain.
- **Telltale bridge:**
  - SoundEventData blocks (start; stop looping at block end, INFERRED; seek on a negative start);
  - LanguageRes → `event:/Langs/Character 2D` with the line's voice (2D) and `LangRes Volume`, plus the Langs* parameters;
  - emitters, music (agent float properties → event parameters), the ambience scheduler, reverb/snapshot props, footsteps (heel-height crossing).
- **Output:** `mcsm_audio_out` streams f32 stereo 48 kHz into flutter_soloud's push buffer, rendered ahead in an isolate. Decoders are native public-domain minimp3 and stb_vorbis through build hooks, behind `PcmSource`.
- **Oracle:** a CrossOver bottle running the game's `fmod.dll`/`fmodstudio.dll` 1.06 to render reference WAVs of the same events (dev only, on the drive). The P0 spike also checks the bottle.
- **Tests:**
  - DSP unit tests;
  - deterministic `renderToWav` goldens (hash or tolerance);
  - the oracle comparison where available: RMS and spectral difference over the event's length.

### `mcsm_look` (D2 = Telltale shaders)

**`.fmat` families,** from REPORT-look's traced programs:
- **Mesh-LM:** lightmap `(rgb·a·s)²` + per-vertex light + emissive + linear depth fog, in gamma space;
- **Mesh-Lit:** up to 4 lights with wrap and linear-squared falloff, SH9 with clamp, banded specular, vertex colour as light, fog;
- **alpha-test variants** (`discard`);
- later in SP3: shadowCatcher-model receivers, an outline hull (`_TOON_NORMAL` via `setCustomAttribute`, front culling), glow, and a `FX_PostColor` PostEffect (identity in the treehouse).

**Runtime (Dart):**
- light groups (material texture → group, intersected with light groups) and selecting 4 lights per object (rule INFERRED: top contribution at the object centre; flagged);
- the light-composer rig (`LightComposerCamera.lua`'s rotation toward the active camera with clamps, reimplemented);
- probe SH sampling (needs the 3a `.probe` reader);
- fog from the scene agent, including per-agent overrides;
- gamma-space output (`SRGBToLinear` on output so the resolve's encode is the identity).

The material swap happens before `scene.add` (flutter_scene doesn't pick up a swap after mount).

**Tests:**
- golden renders at fixed frames, by eye against footage;
- formula unit tests where Dart mirrors the shader maths (light selection, attenuation and wrap constants).

### `apps/mcsm_player`

- **Loading:** the slice, through `render_proof`'s loader (compose, rebase, file bundle, placeholders), with `mcsm_look` materials.
- **Binding:** `mcsm_chore` outputs → nodes (agent name → instance node; joints by name under the agent; mouth meshes by name).
- **Runtime API** (REPORT-scenario "Runtime API"), the surface SP4 will drive:
  - `Scene.open`/`hide`/`show`, `agent(name)` (case-insensitive), `PropertyView` (get/set/onChange);
  - `playChore(name, {priority, loop, timeScale})` → `Controller` (`time`, `length`, `setTime`/`Percent`, `timeScale`, `pause`, `fadeOut`, `kill`, `done` future);
  - `setIdle(slot, chore?)`;
  - camera (active from `Active Camera`, push/activate, onChange, lens → FOV);
  - voice and subtitle events;
  - audio hooks;
  - a scheduler (`wait`, `nextFrame`, tasks).
- **The D1 driver:** a step list mirroring the `cs_treeHouse` outline (REPORT-scenario), including the choice timer = remaining length of the idle exchange's controller.
- **Outputs:**
  - **Real-time mode:** a window and audio.
  - **Capture mode:** offscreen frames at given times, plus the event log as JSON lines.

## Error handling

- A converted file the runtime needs that is missing or malformed is an error naming it, and the run stops. Unresolved references the manifest already lists are logged and skipped, as the game would.
- Unsupported data (an event feature or DSP the player doesn't implement) is a named warning in the event log. It never fails silently.

## Testing summary

- **Pure packages:** unit tests per traced rule, and data tests over the treehouse slice. Cross-checks against the original files run only in dev tests.
- **Apps:** event-log assertions against chore data; frame captures for visual checks; the audio oracle where available.

## Plans (executed in order; each gets its own plan file)

| Plan | Covers |
|---|---|
| 3a | Converter gaps: Common/Common Streaming banks in the slice; `events.json` effect parameters, routes and snapshot entries; `.ambience`; `.probe` reader; `_TOON_NORMAL` kept; skeleton bone-group membership in the skeleton JSON if missing; resolved key names into narrative.md |
| 3b | `mcsm_chore`: controllers, curves, mixers, masks, tracks, nested chores; data tests over the treehouse chores |
| 3c | `apps/mcsm_player` v1: scene host + chore binding + camera + lip sync + D1 driver, **silent**, with the default look. Event log + frame capture |
| 3d | Audio P0 spike + CrossOver oracle; then `mcsm_audio` + `mcsm_audio_out`: voice/lip-sync clock, SFX, music, ambience, mixer, snapshots, ducking |
| 3e | `mcsm_look`: Mesh-LM/Lit/alpha/emissive + light groups/selection + composer + SH + fog + gamma; then shadows and outlines |
| 3f | Integration: the D1 target in real time with audio and the look; acceptance against the event log and footage; report |

## Rulings (executor)

- **S1.** Converted formats only at runtime. The original files are touched only in dev tests.
- **S2.** Mixing operates on the bone-rule-baked clip values. This is exact because the rule is linear per bone and rotation replaces the rest; additive layers are composed per `visual.md`.
- **S3.** Under-exchange priorities: base layers −1000, idle slot −500 (until traced).
- **S4.** Light selection: top 4 by contribution at the object centre (until traced).
- **S5.** Audio decoders are native public-domain C through build hooks (desktop-first). Pure-Dart decoders can come later behind the same interface.

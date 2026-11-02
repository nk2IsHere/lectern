# Runtime core (sub-project 3)

Status: decisions D1–D6 taken 2026-10-10; built 2026-10-10/11 (plans 3a–3g) and accepted: the Ep101 treehouse opening (D1) plays as the shipped game, checked against public footage and the chore event log.
Superseded since: the hand-written D1 driver gave way to the game's own logic (sub-project 4); the audio output moved from `flutter_soloud` to a native Rust mixer on cpal; the inferred priorities and the light-selection rule were later traced.

## Decision

- **D0 prerequisites (taken with the decisions):** mount one episode as the exe does instead of every archive's global winner (the global winner gave the wrong copy for a third of the treehouse's files), and close the converter gaps the runtime needs (Common banks, event effect parameters and routes, snapshots, `.ambience`, `.probe`, `_TOON_NORMAL`, resolved key names).
- **D1 target: the treehouse opening through the first choice's default branch,** about 50 s of continuous cutscene (scene open, the blocker idle, `cs_treeHouse_1`, the idle exchange with the choice timer, the timeout default, `cs_treeHouse_5`, `cs_treeHouse_7`), driven by a hand-written Dart step list over the runtime API that sub-project 4 would drive.
  Rejected: only `cs_treeHouse_1` (too little of the runtime); all three choices with a picker (input UI belongs later).
- **D2 look: S1's traced D3D9 shading as custom flutter_scene `.fmat` materials** with CPU light selection, light groups, probe SH, the light-composer rig and depth fog, then shadows, outlines, glow and post.
  Rejected: flutter_scene's PBR with mapped lights (wrong colour space, falloff and fog).
- **D3 audio engine: our own event player and mixer** (continuing SP2's D5): a deterministic 48 kHz float graph built from the bank model, with offline rendering for golden tests.
- **D4 reference oracles:** frames from public playthrough footage as a visual reference only, kept outside the repo; the game's own FMOD 1.06 DLLs in a CrossOver bottle as a dev-only audio renderer.
  Rejected: FMOD 2.x under an fmod.com account (licence dependency, not the shipped version).
- **D5 lip sync:** the mouth-shape string track selects one visible mouth mesh by `Mouth.lua`'s rule; eyes, blinks and moods are ordinary clips through the chore mixer.
- **D6 package split:** a pure-Dart chore engine, a pure-Dart audio core, the look, and a Flutter player app.
- Rulings recorded with the decisions: runtime packages read converted data only (the original files only in dev tests); mixing works on the bone-rule-baked clip values (exact, the rule is linear per bone); audio decoders are native public-domain C (minimp3, stb_vorbis), desktop first.

## Current design

Packages:

- `packages/mcsm_chore` (pure Dart): controllers, curves, the per-agent priority mixers, bone-group masks, nested chores and agent remap, property tracks, movers; plays slice chores as the exe does.
- `packages/mcsm_runtime` (pure Dart): the runtime API (scenes, agents, property store, chore handles, idle slots, camera director, scheduler, event log); the D1 driver remains in `lib/src/d1/` as a regression path.
- `packages/mcsm_audio` (pure Dart): event player, mixer graph and DSPs, the Telltale bridge (chore sound and voice resources, emitters, music, ambience, snapshots), deterministic rendering; the reference implementation of the mix.
- `packages/mcsm_audio_out` (Flutter plugin, Rust through `mcsm_cargo`): the same mix rendered natively in the output device's callback (cpal), bit-identical to the Dart engine; decoders and the decoded-audio cache in Rust over the vendored C decoders.
- `packages/mcsm_look` (pure Dart): S1's look as the exe computes it on the CPU (light groups, 4-slot light selection, SH folding, probes, light composer, material and fog constants).
- `packages/mcsm_look_scene` (Flutter): the `.fmat` material families and the binding that feeds them; shadows, glow, outline and post.
- `packages/mcsm_slice_scene` (Flutter): loads a converted slice into flutter_scene (the loader first written for the render proof).
- `apps/mcsm_player`: binds everything to flutter_scene; capture mode (frames, event log, audio WAV) and real-time mode; since sub-project 4 it runs a game session instead of the D1 driver.

Per frame, in outline (the exe's exact order was traced in sub-project 4, see docs/formats/telltale/engine-api/):

1. Clock: wall-clock real time, or a fixed step in capture mode.
2. Advance root controllers (loop wrap, end-pause hold, end callbacks, release).
3. Script and dialog step (formerly the D1 driver).
4. Chore evaluation: each resource's `Time`, `contribution` and `additive` curves set its controller.
5. Agent evaluation: properties and movers, then skeleton poses after the movers.
6. Apply to flutter_scene: joints, visibility, the active camera and lens, look constants.
7. Audio bridge: chore sound and voice crossings and property-driven state to the event player and mixer.

Rules now traced (they replace the inferred rulings of the original design):

- Base layers (`Walk Animation - Idle`, `Idle Face`, `Eyes`) and the idle slots' priorities: docs/formats/telltale/chore-mixing.md and docs/formats/telltale/dialog-runtime.md "Idle slots".
- Voice lines mix at priority 10000, so lip sync beats mood mouths: docs/formats/telltale/chore-mixing.md "Voice lines".
- Light selection per object and light group: docs/formats/telltale/visual/shading.md.
- Chore playback, mixers and Location Info: docs/formats/telltale/chore.md, docs/formats/telltale/chore-mixing.md; the look's formulas: docs/formats/telltale/visual/; the mix and FMOD 1.06 behaviour: docs/formats/telltale/audio.md, docs/formats/telltale/sound-runtime.md, docs/formats/telltale/fmod-bank.md, docs/formats/telltale/fmod-runtime.md.

Checks:

- Unit tests per traced rule and data tests over the treehouse slice in each pure package.
- The D1 event log against the chore data; D1 frames registered against footage; a D1 reference capture for "unchanged" checks (`apps/mcsm_player/tool/d1_check.sh`).
- Audio: DSP unit tests, render goldens, and the FMOD 1.06 oracle (research/2026-10-10/sp3d/oracle/).

Errors: a missing or malformed converted file the runtime needs stops the run naming it; unresolved references the manifest lists are logged and skipped; unsupported features are named warnings in the event log.

## Links

- Area overviews: docs/areas/runtime.md, docs/areas/look.md, docs/areas/audio.md, docs/areas/player.md, docs/areas/testing.md
- Formats: docs/formats/telltale/ (scene, chore, dlg), docs/formats/telltale/visual/, docs/formats/telltale/audio.md, docs/formats/telltale/sound-runtime.md, docs/formats/telltale/fmod-bank.md, docs/formats/telltale/fmod-runtime.md
- Research scripts behind format facts: research/2026-10-10/sp3d/oracle/, research/2026-10-10/sp3e/, research/2026-10-10/sp3e2/specfit.py, research/2026-10-14/postfx/
- Code: packages/mcsm_chore, packages/mcsm_runtime, packages/mcsm_audio, packages/mcsm_audio_out, packages/mcsm_look, packages/mcsm_look_scene, packages/mcsm_slice_scene, apps/mcsm_player

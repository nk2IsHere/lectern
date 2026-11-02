# Slice converters (sub-project 2)

Status: decisions D1–D7 taken 2026-10-10; built 2026-10-10 (plans 2a–2h) and widened since to whole-episode slices of S1 Ep101–108.
Superseded parts: the first visual proof (`apps/render_proof`) is no longer the check (the player and the D1 reference are); the audio stage-2 "event model" and the runtime pieces it fed are now the audio area's.
The one-scene `mcsm convert --slice` driver became `mcsm slice`.

## Decision

Convert what a scene needs into editable formats native to our engine, losing nothing, with converters written per class so they work on any file of that class.

- **D1 visual assets: glTF 2.0 (`.glb`) + PNG.**
  Most editable, exact DXT → PNG decode, and the pixel-art textures suit PNG.
  Rejected: glTF + KTX2 with the original BCn blocks (harder to edit, engine path unproven); emitting `.fsceneb` directly (ties us to engine internals).
- **D2 scene composition: one `.fscene` per Telltale scene,** agents as nodes referencing per-asset `.glb` files, Telltale properties kept as components.
  Rejected: one big `.glb` per scene (loses the agent and property model).
- **D3 logic and narrative data: a lossless typed JSON mirror** of the original objects from one generic MetaStream reader driven by type descriptors.
  Separates faithful decoding from the design of our own flow format (sub-project 4).
  Rejected: going straight to a custom flow format (mixes two hard problems, risks losing data).
- **D4 animation: glTF animation clips** decoded from all skeletal codecs, one clip per (animation, skeleton), because chores reference animations by file; non-skeletal tracks go into the JSON.
- **D5 audio: our own FMOD bank tooling** (option A).
  Voice remuxed losslessly (S1 → mp3, S2 → ogg); banks parsed by our own Dart package, with FModBankParser and Salt as reference only; samples as Ogg; events as JSON; our own event player later.
  Rejected: the proprietary FMOD runtime (account and licence dependency); a hybrid was kept only in the form of a dev-time oracle running the game's own FMOD 1.06 (see the SP3 record).
- **D6 output: `$MCSM_DATA/converted/<season>/`,** never committed.
- **D7 converter shape: pure-Dart `packages/mcsm_convert`** on `telltale`, driven by `tools/mcsm`, with per-class converters, a manifest and validation.

Rulings recorded with the decisions:

- TelltaleToolKit's MIT-licensed version database is a data source for generated type descriptors, with its notice in each generated file; none of its code is used.
- Textures keep only the top mip in PNG; the engine regenerates mips.
- Toon outline data travels as a custom glTF attribute (`_TOON_NORMAL`) plus extras.
- Unresolved symbols stay as hex everywhere and are never dropped.
- Renders of game assets are derived data and stay under `$MCSM_DATA`, never in the repo.

## Current design

Packages:

- `packages/telltale` (extended): type descriptors (generated S1 tables, an S2 registry since the S2 survey) keyed by (type name, version CRC); the generic MetaStream reader into a MetaValue tree; custom serializers for types with tails (PropertySet, Chore, ChoreResource, Dlg and node tails, HandleBase, WalkPath, LanguageDB, animation values, D3DMesh v18, T3Texture); typed asset views.
- `packages/fmod_bank`: RIFF/FEV walker, FSB5 reader, Vorbis and MPEG remux, strings bank, and the bank event model, all rebuilt byte-exact.
- `packages/mcsm_convert`: glTF writer, our own PNG writer, BC1/BC3 decoder, JSON mirror, `.fscene` writer (through flutter_scene's pure-Dart `scene` package), audio outputs, and the slice walker.
- `tools/mcsm`: `mcsm json`, `mcsm convert`, `mcsm slice`.
- No Flutter in any of these.

The typed JSON mirror:

- Objects carry `$type` and `$ver`; symbols are `{"$sym": <hex>, "name": <resolved or null>}`; handles name their file and type; u64 values are hex strings.
- Losslessness is proven by round trip: JSON → MetaValue → bytes reproduces the original file; validation is block-exact (every block ends where its size says).

Visual converters:

- T3Texture → PNG (BC1, BC3, ARGB8, RGBA8), with a sidecar JSON for what PNG can't hold (sampler, gamma, alpha mode, lightmap scale).
- D3DMesh v18 → `.glb`: one primitive per triangle set, attributes from the component slots, UV sets numbered contiguously with the mapping in `extras`, the toon smooth normal as `_TOON_NORMAL`, all original material values in `extras`.
- Skeletons → glTF skins; the skeleton of a character comes from its prop chain.
- Animations → per-skeleton clips with the traced bone rule baked in; mover and property tracks in sidecar JSON.
- Layouts and rules: docs/formats/telltale/visual/.

Scenes:

- `adv_<scene>.scene` → `scenes/<scene>.fscene`: agents as nodes, transforms mirrored from Telltale's right-handed frame, rig and mesh prefab instances, lights and cameras as `telltale.*` components with their original values, a `telltale.agent` component referencing each agent's JSON record.

Slices (`mcsm slice <install> <scene>`, or `--episode=<set>` for a whole episode):

- Mount the episode as the exe does (constant sets, the episode set and its resource sets, the chosen localization), then walk references from the scene transitively: props and parents, meshes, textures, skeletons, chores and their animations, sounds and voice, dialogs, language databases, banks, scripts.
- Output under `$MCSM_DATA/converted/<season>/slices/<scene or epNNN>/`: `rigs/`, `meshes/`, `textures/`, `skeletons/`, `animations/<skeleton>/`, `json/`, `scenes/`, audio, scripts and flows, `manifest.json`, `audit.json`.
- An unresolvable reference is a manifest entry, not a crash.
- The slice layout and its later additions (scripts, flows, symbols, audio models) are described with the pipeline area.

Errors and tests:

- `TelltaleFormatError` / `TelltaleIoError`, strict readers and tolerant drivers, as in sub-project 1.
- Unit tests on synthetic inputs built by writers; game-data sweeps parse every S1 file of each converted class block-exact; glTF output passes structural checks and the Khronos validator.

## Links

- Area overview: docs/areas/pipeline.md (audio parts: docs/areas/audio.md)
- Formats: docs/formats/telltale/archives.md, docs/formats/telltale/ (scene, chore, dlg), docs/formats/telltale/visual/, docs/formats/telltale/audio.md, docs/formats/telltale/sound-runtime.md, docs/formats/telltale/fmod-bank.md, docs/formats/telltale/fmod-runtime.md
- Research scripts behind format facts: research/2026-10-10/visual/, research/2026-10-10/audio/
- Code: packages/telltale, packages/fmod_bank, packages/mcsm_convert, tools/mcsm

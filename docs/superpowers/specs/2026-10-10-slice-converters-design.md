# Slice converters: design (sub-project 2)

**Status:** approved through the proposal decisions D1–D7 (see `docs/memory/decision-sp2-converters.md`). The user delegated the process gates ([feedback-autonomy](../../memory/feedback-autonomy.md)), so the details below are executor rulings, recorded here.

**Inputs:**
- format facts in `docs/formats/` (visual, narrative, audio, lua-api);
- the reader layer from sub-project 1 (`packages/telltale`).

## Goal

Convert everything the **S1 Episode 101 ForestTreehouse** slice needs into editable formats our engine uses natively, losing nothing:
- glTF + PNG for visuals;
- `.fscene` for the scene;
- typed JSON for logic and narrative data;
- mp3/Ogg + JSON for audio.

Converters are written per class and work on any S1 file of that class, not just the slice. S2 support comes later and is designed in from the start: descriptors are keyed by version CRC.

### Non-goals

- Runtime behaviour: playing chores, running dialogs, mixing audio. That is sub-projects 3 and 4.
- Designing the scene/choice flow format (sub-project 4). This sub-project only produces its lossless input.
- S2 conversion beyond what falls out of shared code: S2 meshes (v45), `CompressedSkeletonPoseKeys2` and S2 textures (v9) are later plans.

## Architecture

```
packages/telltale/                 (reading Telltale data — extended)
  lib/src/meta/types/              type descriptors + generated S1 tables
  lib/src/meta/reader.dart         generic MetaStream object reader → MetaValue tree
  lib/src/meta/value.dart          MetaValue model (object/list/map/symbol/handle/primitives)
  lib/src/meta/custom/             custom serializers: PropertySet, Chore tail, Dlg tail, Animation values,
                                   D3DMesh v18 tail, T3Texture tail, HandleBase, ...
  lib/src/assets/                  typed views: Mesh18, Texture5, Skeleton, AnimationClip (+ S1 codec)
packages/fmod_bank/                (FMOD Studio bank reading — new, our own)
  RIFF/FEV chunk walker, FSB5 reader, Vorbis→Ogg remux, MPEG frame walker, strings bank, event model (staged)
packages/mcsm_convert/             (writing our formats — new)
  gltf/  png/  bc/ (BC1/BC3 decode)  json/  fscene/ (via package:scene)  audio/  manifest/  slice/
tools/mcsm/                        `mcsm convert <install> --slice <scene> | --class <ext> --out <dir>`
```

**Dependencies**
- `mcsm_convert` → `telltale`, `fmod_bank`, `scene` (flutter_scene's pure-Dart document model, used for `.fscene`).
- No Flutter anywhere in these packages.

**PNG encoding** is our own: deflate through `dart:io` zlib plus a CRC32 table, about 60 lines. We avoid third-party image libraries.

### Type descriptors (the core of D3)

- **One descriptor per (type name, version CRC):** member list (name, type name, member flags) plus a class-level blocking rule. Member flags: 0x1 = not serialized, 0x2 = blocking disabled, 0x10 = base class.
- **Generated, not hand-typed:** a dev tool reads TelltaleToolKit's MIT-licensed version database (data only, with attribution; see the ruling below). It emits `descriptors_s1.g.dart` for exactly the (type, CRC) pairs that occur in S1 class tables, and their transitive member types.
- **Type-level blocking rules** come from `docs/formats/narrative.md`:
  - **Not blocked:** intrinsics, `bool`, `Symbol`, `Flags`, `Vector2/3/4`, `Quaternion`, `Color`, `Rect`, `BoundingBox`, `TRange<float>`, `TRect<float>`, `LightType`, `ToolProps`, `EnumBase`, `KeyframedValueInterface`.
  - **Blocked:** everything else.
- **Containers** (`DCArray`, `List`, `Set`, `Map`, `SArray<T,N>`, `Handle`/`HandleLock`) are parsed from the type-name template syntax.
- **Custom serializers** cover types whose wire format isn't member-driven or that have tails. They're registered by type name, and each one is a small, tested function:
  - PropertySet
  - Chore (tail of resources and agents)
  - ChoreResource (embedded tail)
  - Dlg (folder and node tails)
  - DlgNode subclasses with tails
  - DependencyLoader
  - HandleBase
  - WalkPath tail
  - LanguageDB debug section
  - Animation value block
  - D3DMesh v18 tail
  - T3Texture tail
- **Validation is block-exact:** every block ends where its size says, and every section is fully consumed. A descriptor that's wrong fails loudly. This is how S1 descriptors are proven, since there's no S1 CRC formula.
- **S2 later:** a second generated table; the MSV6 CRC formula then also verifies each descriptor.

### MetaValue → JSON (the typed JSON mirror)

The JSON is lossless and typed:

```json
{"$type": "Chore", "$ver": "90e0ab0f", "mName": "...", "mLength": 13.45, "mResources": [...]}
```

| Value | JSON form |
|---|---|
| Symbol | `{"$sym": "1c27f9509026b0", "name": "resolved or null"}` |
| Handle | `{"$handle": "<hex>", "file": "adv_forestTreehouse.prop", "type": "PropertySet"}` |
| float | JSON number (shortest round-trip form) |
| u64 | hex string |
| bool | true / false |

- Unknown hashes stay as hashes.
- **Reversibility test:** `json → MetaValue` equals the parse, and re-serializing a MetaValue reproduces the original bytes. Byte-identity is the proof of losslessness. The writer is a must for this test only; it isn't a feature.

### Visual converters (D1, D4)

- **T3Texture v5 → PNG** (RGBA8). Decode:
  - BC1 / BC3 (our own decoder);
  - ARGB8 (B,G,R,A byte order);
  - RGBA8.

  Mips: we keep the largest only, since PNG is the editable master and the engine regenerates mips. The sampler state maps to glTF samplers (point → NEAREST, wrap/clamp).

  Metadata the PNG can't hold goes into a sidecar JSON: sampler, gamma, type, HDR lightmap scale, alpha mode.
- **D3DMesh v18 → `.glb`**, one per mesh file:
  - one glTF primitive per triangle set;
  - attributes from the component slots (`docs/formats/visual.md`): POSITION; NORMAL; TANGENT from slot 7; TEXCOORD_n from the UV slots present, numbered contiguously in slot order (1 uv0, 9 lightmap, 10 detail) as glTF requires, with the mapping in mesh `extras.uvSets`; COLOR_0 from slot 5;
  - the toon smooth normal (slot 8) as a custom attribute `_TOON_NORMAL`;
  - skinning: rigid JOINTS_0/WEIGHTS_0 derived from slot 4 / 3 and the bone palette.

  Materials:
  - a glTF PBR approximation: diffuse texture, alpha mode, double-sided;
  - all original triangle-set material values in `extras` (toon outline, specular, shades, …);
  - lightmap and detail textures referenced in `extras` for the `.fmat` work in sub-project 3.

  Bounds are recomputed. There's no V flip.
- **Skeleton → glTF skin:**
  - joints from `.skl` (local T·R rest pose);
  - inverse bind matrices from the global rest pose;
  - mesh palette bones resolved by symbol;
  - the skeleton for a character comes from its prop chain: the `Skeleton File` key, declared in `module_skeleton.prop`.
- **Animations → `.glb` clip files**, one per `.anm`, targeting the character skeleton's joint nodes by name:
  - SkeletonPoseValue and `CompressedSkeletonPoseKeys` are decoded to per-joint LINEAR translation and rotation channels;
  - the translation normalisation (× rest length) is applied;
  - non-skeletal values (KeyframedValue<Transform> mover/root, property tracks) go into a JSON sidecar.

### Scene composition (D2)

`adv_<scene>.scene` → `<scene>.fscene` (via `package:scene`):
- Every agent becomes a NodeSpec named after the agent. Its transform and parent come from `Scene: Location Info` (attachment to an agent or bone becomes parent + local TRS; bone attachments are recorded as a component).
- **Meshes** become prefab instances of the mesh `.glb`. The mesh is resolved through the agent's PropertySet parent chain (`D3D Mesh` key).
- **Lights and cameras** become a `telltale.light` / `telltale.camera` component carrying the original values. They're mapped to flutter_scene built-ins only where an exact equivalent exists (decided in that plan).
- **Every agent** carries a `telltale.agent` component that references its JSON prop record, so nothing is lost.
- The scene agent's links (dialog, walkboxes, banks, probe) become properties on the scene's root node.

### Audio (D5 = A)

- **Voice:**
  - S1: FSB5 MPEG → `.mp3`, frame padding stripped, verified with a frame walk;
  - S2: Vorbis → `.ogg`, setup regenerated per `docs/formats/audio.md`.
- **Banks:** our own `fmod_bank` package.
  - **Stage 1 (this sub-project):** RIFF/FEV walk; FSB5 samples → Ogg; strings bank → GUID/path table; the event list with GUID → path; a symbol table (Telltale symbol → event).
  - **Stage 2 (a later plan within sub-project 2):** the event model (timelines, instruments, parameters) for bank versions 0x3F/0x58, with FModBankParser and Salt as reference.

### Slice driver and manifest

`mcsm convert <install> --slice adv_forestTreehouse --out $MCSM_DATA/converted/s1`:
1. Starts from the scene and walks references transitively: scene → agent props → parent props → meshes → textures; skeletons; chores → animations, sounds and voice; dlog → landb → voice; banks.
2. Converts each asset once, with incremental runs keyed by source CRC64 plus converter version.
3. Writes `manifest.json`, mapping each source → its outputs plus its unresolved references.

A **reference that can't be resolved is a report entry, not a crash** (tolerant mode).

**Output layout:**

```
converted/s1/textures/<name>.png (+ .json)
converted/s1/meshes/<name>.glb
converted/s1/anims/<name>.glb (+ .json)
converted/s1/json/<ext>/<name>.json
converted/s1/scenes/<scene>.fscene
converted/s1/audio/voice/<id>.mp3
converted/s1/audio/banks/<bank>/...
converted/s1/manifest.json
```

### Error handling and testing

- The same patterns as sub-project 1: `TelltaleFormatError` / `TelltaleIoError`, strict readers, tolerant drivers.
- Unit tests use synthetic inputs, built with writers in `testing.dart`.
- Gamedata tests run against `s1/`:
  - every S1 file of each converted class parses block-exact, as a sweep;
  - the slice converts with 0 unresolved required references;
  - glTF output passes structural validation (our own checks: accessor bounds, index ranges, joint counts, buffer views).
- **Visual proof** (final plan of this sub-project): a minimal Flutter app renders the converted treehouse `.fscene` plus a posed Jesse, and a screenshot is saved to the drive, with `docs/reports/` naming the path (see R5).

## Plans (executed in order; each gets its own plan file)

| Plan | Covers |
|---|---|
| 2a | Meta descriptors (generated), generic reader, MetaValue, custom serializers for the narrative classes, JSON mirror, byte-exact round-trip; S1 sweep for scene/prop/chore/dlog/landb/wbox |
| 2b | Textures → PNG (BC decode, own PNG writer), meshes v18 → `.glb` (own glTF writer), skeletons → skins |
| 2c | Animations → `.glb` clips (raw + S1 compressed codec) |
| 2d | Scene → `.fscene`; slice driver and manifest; `mcsm convert` |
| 2e | Audio stage 1: voice → mp3; banks → samples, strings, event list, symbol table |
| 2f | Visual proof: Flutter install, minimal flutter_scene viewer, screenshot |
| 2g | Bank event model (stage 2), reference-guided |

## Rulings (executor, under delegated authority)

- **R1. TelltaleToolKit's version database (MIT) is a data source** for generated descriptors. Each generated file carries TTK's copyright and MIT notice and lists the source commit. No TTK code is used. *Cost if wrong:* regenerate from our own exe extraction later; the layouts stay the same.
- **R2. Textures keep only the top mip in PNG**; the engine regenerates mips. *Cost:* if hand-authored mips differ, re-export with mips into KTX2 later.
- **R3. Toon outline data travels as a custom glTF attribute plus extras** until sub-project 3 designs the material.
- **R4. Unresolved symbols are kept as hex** throughout, and never dropped.
- **R5. Render-proof screenshots stay on the external drive** (`/Volumes/external/mcsm-data/reports/2f/`), not in `docs/reports/`. A render of game assets is derived from game files, which CLAUDE.md forbids committing. The report names the paths. *Cost:* the report can't embed the image.

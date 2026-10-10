# Sub-project 2 (slice converters): decisions to make (PROPOSAL, not approved)

**Status:** written overnight on 2026-10-10 as preparation. **Nothing here is approved, and nothing has been built.**
- It lists the decisions sub-project 2 needs, each with options and a recommendation, so the brainstorm can go quickly.
- Once you've made the calls, it becomes a proper spec through the usual brainstorm → spec → plan flow.
- All format facts it relies on are in `docs/formats/` (visual, narrative, audio, lua-api).

## Scope (from the roadmap)

Convert everything the **S1 Episode 101 ForestTreehouse** scene needs into editable formats our engine uses natively. Then later sub-projects can render it (#3) and play it (#4). The slice includes:

| Kind | Asset |
|---|---|
| Scene | `adv_forestTreehouse.scene` (287 agents) |
| Script | `ForestTreehouse.lua` |
| Dialog | `env_forestTreehouse.dlog` (289 nodes) |
| Language | `env_foresttreehouse_english.landb` (256 lines) |
| Walkboxes | `adv_forestTreeHouse.wbox` |
| Chores | ~108 |
| Banks | 101 / 101 Music / 101 Streaming |
| Visuals and voice | the meshes, textures, skeletons, animations and voice lines these reference |

## Decisions

### D1. Visual assets: what we emit

- **A. glTF 2.0 (`.glb`) + PNG.** Feed them to flutter_scene's build hook, which cooks `.fsceneb`/`.fstex` or ETC1S KTX2. *(Recommended)*
  - Most editable (any DCC tool, the fscene editor).
  - The DXT → PNG decode is exact.
  - Block and character textures are tiny pixel art, so PNG is ideal.
- **B. glTF + KTX2 holding the original BC1/BC3 blocks.**
  - No re-encode at all, and a smaller install.
  - Harder to edit, and it's not yet confirmed that flutter_scene's KTX2 path takes raw BCn.
- **C. Emit `.fsceneb` directly.**
  - Ties us to engine internals, which are versioned with the Flutter engine.
  - Not recommended.

### D2. Scene composition

- **A. One `.fscene` document per Telltale scene,** referencing per-asset `.glb` files.
  - Agents become nodes carrying transforms and attachments (`Scene: Location Info`), mesh references, lights and cameras.
  - Telltale-specific properties are kept as components or extras, so nothing is lost.
  - Opens in the fscene editor. *(Recommended)*
- **B. One big `.glb` per scene.**
  - Simpler, but loses the agent and property model and isn't editable as a scene.

### D3. Logic and narrative data (scene props, chores, dialog graphs, landb, walkboxes)

- **A. A lossless, typed JSON mirror of the original objects.**
  - One generic MetaStream → JSON converter, driven by our own type-layout descriptors.
  - Every field is kept, with names, so nothing is lost.
  - Sub-project 4 then designs the scene/choice flow format and its compiler from this JSON. *(Recommended)*
  - It separates the faithful decoding (#2) from the design of our own runtime format (#4), and the JSON can be diffed and edited.
- **B. Go straight to a custom flow format now.**
  - Mixes two hard problems and risks losing data before the flow format is designed.

### D4. Animation

**Recommended:** decode all three skeletal codecs (raw, S1 compressed, S2 compressed) to glTF animations on each character's skin. Use LINEAR samplers, and apply the translation-normalisation rule.
- Clips go in separate `.glb` files, or as named animations in one character file.
- Non-skeletal tracks (mover/root `KeyframedValue<Transform>`, property tracks) go into the D3 JSON.

**Sub-decision:** clips per file, or bundled per character? Separate files are recommended, because chores reference animations by file.

### D5. Audio (updated after the FMOD survey and the user's "own tooling" preference)

- **Voice:** lossless conversion, S1 → `.mp3`, S2 → `.ogg`. *(Recommended, no FMOD needed)*
- **Music and SFX.** No open-source runtime can play FMOD bank events (see `docs/formats/audio.md`, "Open-source landscape"). The options:
  - **A. Our own bank tooling.** *(Recommended, given the "own tooling" preference)*
    - A Dart bank-structure parser, with FModBankParser (Apache-2.0) and Salt (MIT) as reference only.
    - A converter from the event graph to an editable JSON description, plus all samples as Ogg.
    - Our own event player, implementing only what the shipped events use, verified event by event.
    - This is the most work, but there's no proprietary dependency and the result is fully editable.
  - **B. The proprietary FMOD 2.03.x runtime** through `flutter_scene_fmod`, with the original banks.
    - Highest fidelity for the least work, but it's a proprietary dependency that requires an account and a credit line.
  - **C. A hybrid:** ship A, and keep B, or the official 1.06/1.09 runtime, as a development-only oracle for comparing behaviour.
- Either way, emit a `symbol → {event GUID, path, bank}` table.

### D6. Where output goes

`/Volumes/external/mcsm-data/converted/<season>/…` is the agreed location. **Resolved:** after the cable swap the drive writes ~725 MB/s, so this decision is closed.
- The slice alone is probably a few hundred MB.
- The full game is many GB once S2's 16.7 GB of textures are decoded.

Options:
- (a) Fix or replace the drive or connection.
- (b) Use another fast external drive.
- (c) Free internal space.

### D7. Converter shape

**Recommended:**
- A pure-Dart `packages/mcsm_convert`, built on `telltale`, with an `mcsm convert` command.
- Converters are per class (Mesh, Texture, Skeleton, Animation, the generic MetaStream → JSON, Audio), each tested against the real slice files.
- Each converter writes a manifest (source name/hash → outputs) so runs are incremental.
- **Validation:**
  - every source byte is consumed;
  - meshes: index ranges, recomputed bounds;
  - animations: quaternion norms, bones resolved against the skeleton;
  - text: every dialog line ID resolved in the landb, every chore resource resolved.
- **First visual proof:** render the converted treehouse plus a posed Jesse in a minimal flutter_scene app. That needs Flutter ≥ 3.47 installed, about 3 GB, and the internal disk has about 5 GB free.

## Known unknowns sub-project 2 will hit

- **S1 HDR lightmap scale:** how it's applied.
- **S2 lightmap atlas mapping:** lives in scene data.
- **Per-bone translation scale:** inferred from data, not yet traced in code.
- **Unresolved symbols:** about 22% of PropertySet key names are unresolved. Keep their hashes; never drop them.
- **Toon shading:** outline normals, toon shades and outline colours need a custom `.fmat` material to look right. That's a #3 concern, but the data must survive #2.

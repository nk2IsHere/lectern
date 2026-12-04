# Slice directory

A slice is the self-contained, converted closure of one scene or one whole episode: everything the game can load there, in our engine's formats, with a manifest that says where each output came from.
`mcsm slice` writes it (`tools/mcsm/lib/src/slice/slice_job.dart` with the walk and scene builder in `packages/mcsm_convert/lib/src/slice/`); `packages/mcsm_runtime/lib/src/core/runtime.dart`, `packages/mcsm_game` and `apps/mcsm_player` read it.
How the walk finds files and how to run it is in [pipeline](../../areas/pipeline.md) "Slicing"; dialog flows are described in [flow](flow.md).

## Location and name

- A scene slice goes to `<out>/slices/<scene stem>/`; a whole-episode slice (`--episode=<set>` without a scene) goes to `<out>/slices/ep<number>/`.
- `<out>` defaults to `$MCSM_DATA/converted/<season>` (`s1`, `s2`).
- Every output file name passes through `safeFileName`, and a stem is the source name without its last extension.
- Every JSON file is written with one-space indentation.

## Layout

| path | what it holds |
|---|---|
| `manifest.json` | the slice's index: agents, scenes, files, assets, references, unresolved (below) |
| `scenes/<scene stem>.fscene` | one scene document per 3D scene and per UI scene (below) |
| `rigs/<rig>.glb` | one character rig per (mesh prop, skeleton) (below) |
| `meshes/<mesh stem>.glb` | every rigid mesh, and every mesh not used only by rigs; S2: every mesh's stored buffers too, a rig's meshes in a glb of their own (S2 meshes, below) |
| `textures/<stem>.png`, `<stem>.json`, `<stem>.mip<k>.png` | mip 0, its sidecar (S1), and the shipped mip levels 1… |
| `textures/<stem>.layer<k>[.mip<j>].png` | S2: each further cube face, array slice or volume slice |
| `textures/<stem>.ktx2` | the texture as stored, every level and layer, with its values, in KTX 2.0 (below); the cook's input for the texture arrays |
| `skeletons/<skl stem>.json` | joints with parent, rest pose, scales, resource groups and mirror index |
| `animations/<skl stem>/<anm stem>.glb` + `.json` | a clip per (animation, skeleton) and its sidecar (Clips, below) |
| `animations/_props/<anm stem>.json` | a prop clip: the sidecar only, for an agent without a skeleton |
| `json/<ext>/<file>.json` | typed-JSON records of logic files (the source name keeps its extension: `json/scene/adv_x.scene.json`) |
| `materials/<file>.gltf` | S2: the material records of a material prop or a mesh with no glb, in a materials-only glTF (S2 materials, below) |
| `surfaces/<hash>.glsl` | S2: the custom surfaces of the materials that the standard surface does not draw ([material extension](material-extension.md)) |
| `shaders/programs/`, `shaders/buffers.glsl`, `shaders/bundle/<metal\|vulkan>/<effect>.<k>.shaderbundle.gz` | S2: every program's GLSL by its key, the frame buffers' layout, and the compiled bundles per backend (below) |
| `estores/<file>.json` | the shipped choice logs an episode's Lua reads, merged into one event list |
| `flows/<dlog stem>.flow.json` | each dialog in our flow format ([flow](flow.md)) |
| `scripts/` | the mount's Lua: `<name>.luac` or `<name>.lua`, `view/<name>.lua` with `--views`, `index.json` |
| `audio/voice/<stem>.mp3` or `.ogg` | each voice file, remuxed losslessly |
| `audio/banks/<bank stem>/` | a bank's samples, `bank.json`, `model.json`, `events.json` |
| `audio/events.json`, `audio/event_symbols.json` | the strings bank's event table, by GUID and by Telltale symbol |
| `fonts/<stem>.json`, `fonts/<stem>/<page>.png` | a font's glyph table and its pages |
| `particles/<file>.json` | each particle emitter's animations with their baked samples |
| `probes/<stem>.json`, `probes/<stem>.bin` | a light-probe file's header and its raw blob |
| `enlighten/<scene stem>/` | S2: a scene's Enlighten data, its blobs as shipped and `manifest.json` (Enlighten, below) |
| `enlighten/basis_solve.bin`, `basis_probe.bin` | S2: the two direction bases the Enlighten solvers read from the exe (Enlighten, below) |

## manifest.json

The manifest is one JSON object.

| key | value |
|---|---|
| `slice` | the slice's name (`adv_forestTreehouse`, `ep105`) |
| `season` | `s1` or `s2` |
| `scene` | the main scene: the scene sliced, or an episode's first 3D scene |
| `converter` | the converter tag, a fixed string bumped when outputs change shape (`3g-r2`) |
| `format` | the game folder's format of the files (`gameFormat` of `mcsm_paths`) |
| `arguments` | the arguments of `mcsm slice` after the install that make the slice whole (`["--episode=Minecraft101", "--views"]`) |
| `profile` | the mounted boot: `{episodeSet, jesse, enabledSets}`, or null for the global mount (menu scenes) |
| `warnings` | strings: problems that did not fail an asset (an added scene not in the boot, a bank map problem, flow problems, a script without a decompiled view) |
| `agents` | every agent of every walked scene (below) |
| `scenes` | the scenes the slice holds (below) |
| `files` | extension → sorted file names in the closure, plus `ttarch2`: the install's archive file names |
| `assets` | one entry per conversion (below) |
| `references` | references to things that are not files (below) |
| `unresolved` | references the walk could not follow (below) |
| `setFiles` | episode slices only: resource set → the files of the main menu's boot the slice keeps, which the game loads only while that set is enabled |

### agents[]

Each agent entry holds:
- `name`, and `scene` when the agent is tagged with its scene (episode slices and added UI, logic and overlay scenes); an agent's identity is `name@scene`.
- `kind`: `character`, `mesh`, `light`, `camera`, `scene` or `other`.
- `attachAgent` and `attachNode` (16 hex digits): the attachment from `Scene: Location Info`; `attachNode` equal to the CRC-64 of `attachAgent` means the target's root node.
- `rotation` (x, y, z, w) and `translation` (x, y, z): the local transform in Telltale's right-handed frame, as the scene stores it.
- `startVisible`.
- `meshes`: `[{mesh, visible}]` from `D3D Mesh` and `D3D Mesh List`, with `Mesh <stem> - Visible` (default true).
- `skeleton` (`Skeleton File`), `meshProp` (the prop that defines the meshes; null when the scene sets them), `props` (parent props in lookup order) and `parents` (the agent's own PropertySet's parents by name, else 16 hex digits).
- `localKeys`: the agent's own PropertySet, key CRC (16 hex digits) → `{type, value}` in typed JSON.
- `keys`: key name (else 16 hex digits) → typed-JSON value.
  For lights, cameras and scene agents this is the whole prop chain flattened; for other agents only the keys their scene sets on them (the runtime reads the rest through `props`).
- `outputs`: `{rig: "rigs/<rig>.glb"}` for a character, else `{meshes: [...]}` with `altMeshes` when the mesh belongs to a Lua-built mesh family (the other members its `D3D Mesh` can be set to at run time).

### scenes[]

- `name`: the scene file name.
- `renderPriority`: the scene agent's `Scene Render Priority`, or null.
- `kind`: `3d`, `ui` or `logic` in an episode slice; absent in a scene slice.
- `fscene`: `scenes/<stem>.fscene` for 3D and UI scenes (and for a scene slice's main scene).

An episode slice lists its 3D scenes first (the "Script to Scene Map" scenes, recap copies and Lua-named scenes the boot holds), then every `ui_*` and `logic*` scene of the boot.

### assets[]

Every conversion is one entry, converted or not; a failure never stops the slice.

| field | value |
|---|---|
| `source` | the source file name (or `scripts`, `resource_sets`, `symbols`, the exe name) |
| `kind` | `texture`, `font`, `probe`, `skeleton`, `rig`, `mesh`, `animation`, `voice`, `events`, `bank`, `record`, `material`, `estore`, `particle`, `flow`, `scripts`, `engine_api`, `resource_sets`, `symbols`, `scene` |
| `outputs` | the slice-relative paths written (empty on failure) |
| `status` | `converted`, `failed`, or `partial` for a bank that converted incompletely |
| `error` | the failure message |

Kind-specific fields:
- `rig`: `skeleton` and `agent` (the first agent that named the rig).
- `animation`: `skeleton` (null for a prop clip) and `via`, every play that bound it (below).
- `voice`: `numSamples`, `rate`, `channels`, `trailingBytes` (below).
- `bank` with status `partial`: `sampleErrors`, `modelError`, `eventProblems`.
- `flow`: `problems` from the flow validator and `notes`.

Anything whose status is not `converted` counts as failed, and `mcsm slice` exits 1 when any asset failed.

### Vias

A via names one play that binds an animation to an agent:

| via | the play |
|---|---|
| `chore:<chore>#<resource>@<agent>` | a chore resource's animation on an agent |
| `key:<chore>#<resource>@<agent>` | an AnimOrChore value a chore resource keys on the agent (walk and base-layer animations) |
| `lookat:<chore>#<resource>@<agent>` | a look-at resource's animation |
| `lipsync:<line id>@<agent>` | a voice line's lipsync animation |
| `style:<guide>@<agent>` | a style guide's idle |
| `prop:<prop>@<agent>` | an animation an agent's prop names |
| `dlog:<dlog>@<agent>` | an animation a dialog's logic item props name |
| `lua-agent:<skeleton>` | an animation Lua plays on an agent it picks at run time, bound to the skeletons whose joints it moves most |
| `lua:<anm>` | an animation Lua plays by name, converted as a prop clip |

In an episode slice a via ends in `@<scene>` when its agent is tagged (`chore:x.chore#3@Jesse@adv_forestTreehouse.scene`).
The `.fscene` gives each agent the clips whose vias end in its name (and scene).

### references[]

- `{ref, kind, from, event?}`: `ref` is the object's CRC (16 hex digits), `kind` its class (`SoundEventData`, `SoundEventSnapshotData`, `Procedural_LookAt`), `from` the file that holds it.
- A sound-event reference whose symbol is in the strings bank carries `event`, the event path.

### unresolved[]

`{ref, kind, from, reason}`, one per distinct (ref, kind, from, reason); nothing the walk could not follow is dropped.

| reason | kind | meaning |
|---|---|---|
| `named, but not in this boot` | `handle` | the install has a file of that name, but the mounted boot does not hold it |
| `name not in install` | `handle` | no file of the install has that name CRC (`ref` is the CRC) |
| `line not in the language DB` | `voiceLine` | a LanguageRes CRC that no language DB of the boot holds |
| `no lipsync animation` | `voiceLine` | a line with neither its own animation handle nor `<id>.anm`, and without flag 32 (the line has no lipsync) |
| `not in scene (runtime-only)` | `agent` | a play on an agent no walked scene has (Lua picks it at run time) |
| `not in scene <scene>` | `agent` | a play on an agent the chore's scene lacks |
| `scene unknown: <agent> in <scenes>` | `agent` | a chore whose scene is unknown plays on an agent several scenes have with different skeletons |
| `no player found` | `animation` | an animation in the closure that nothing plays (`from` lists its referrers) |
| `exe cannot load: <why>` | the extension | a file holding a class the exe has no description for; the game treats it as missing, so the slice leaves it out (see [archives](../telltale/archives.md) "S1's unnamed class") |
| `parse error: <message>` | the extension | a file our reader cannot parse |
| `non-finite <what>` | `transform` | a scene agent's transform component that is not a finite number (written as 0) |

## Voice assets

- A voice `.wav` is a single-sample FSB5; codec 11 (MPEG, S1) becomes `.mp3`, codec 15 (Vorbis, S2) becomes `.ogg`, other codecs fail the asset.
- The asset entry keeps what the container cannot carry exactly:
  - `numSamples`: the original sample count (an mp3 is padded to whole frames);
  - `rate`: the sample rate in Hz;
  - `channels`;
  - `trailingBytes`: bytes dropped after the last whole MPEG frame (0 for Vorbis).

## audio/

- `audio/events.json`: event GUID → event path, from `Master Bank.strings.bank`.
- `audio/event_symbols.json`: Telltale sound-event symbol → event path; the symbol is the CRC-64 of `{<guid>}` (with the braces), as 16 hex digits.
- The banks sliced are those the scene agents' `Scene Audio Event Banks` name, `Master Bank.bank`, and every bank of every `*.soundeventbankmap` the mount holds (`_Project` first); the strings bank is read, not converted, and each bank map also gets a record under `json/soundeventbankmap/`.
- `audio/banks/<bank stem>/` holds:
  - each FSB5 sample as `<name>.ogg` or `.mp3` (`sample_<index>` when unnamed, `_2`, `_3` … on a name clash);
  - `bank.json`: `source`, `formatVersion` [major, minor], `guid`, `path`, `events` [{guid, path}], `samples` [{index, name, channels, rate, numSamples, file or error}], `eventModel` ({events, tally, problems} or {error});
  - `model.json`: the bank's whole chunk tree, every record lossless ([fmod-bank](../telltale/fmod-bank.md));
  - `events.json`: `{events, mixer, problems}`, the events resolved down to sample files, with the mixer graph and snapshots.

## Records and choice logs

- `json/<ext>/` holds typed-JSON records ([pipeline](../../areas/pipeline.md)) of the closure's `scene`, `prop`, `chore`, `dlog`, `landb`, `wbox`, `ambience`, `amap`, `imap`, `style`, `particle` and `sprite` files, plus `soundeventbankmap`, `estore` and `epage` with the scenes' and dialogs' `preloadpackagerts` and `preloadpackagertd`, and in S2 slices `dss`, `llm`, `bgh` and `overlay` (the overlays Lua names, [s2/overlays](../s2/overlays.md)).
- A record's symbols carry names where the archive entries, exe strings, Lua constants or flow candidates know one.
- `materials/<file>.json` (S2) is `{source, materials}`; each material is `{key, material}`, plus `resource` (16 hex digits) and `resourceName` when it sits in a mesh's embedded material, `material` being the typed mirror that rebuilds the exact bytes ([materials](../s2/materials.md)).
- `estores/<file>.json` (episode slices of a season whose choice-log names are known) is `{name, lastEventId, pageSize, events}`; each event is `{id, data: [{key, values}]}`, a key or a Symbol value is `{sym: <16 hex>, name?}`, an integer `{int: n}`, a float `{num: x}`.

## Textures, fonts, probes, skeletons, particles

- A texture's KTX2 file carries the sidecar's values as key-value data under `telltale.<key>` (each a JSON value); size, levels, layers and layout are its header's. An S1 texture sidecar holds `name`, `width`, `height`, `sourceFormat`, `type`, `colorSpace` (`srgb`/`linear`), `filter` (`nearest`/`linear`), `wrapU`, `wrapV`, `alphaMode`, `hdrLightmapScale`, `importScale`, `importSpecularPower`, `specularGlossExponent`, `toonGradientCutoff`, `uvOffset`, `uvScale`, `mipCount`, and `mipFiles` when shipped mips were written.
- Three engine textures are sliced whatever the scene references: `random_lookup.d3dtx` (the shadow apply's sRandomLookup) and `smaa_area_lookup.d3dtx` and `smaa_search_lookup.d3dtx` (sSMAAAreaLookup and sSMAASearchLookup). [EXE 0x4763a5, 0x4764e5]
- A font JSON holds `name`, `unicode`, `height`, `base`, `fontScale`, `distanceField`, `pages`, `pageWidth`, `pageHeight` and `glyphs`; page `i` is `fonts/<stem>/<i>.png`.
- A probe JSON is `{source, version, tetrahedra, probes, blob, layout}`, layout `tet72 pos12 ray12 sh56` (bytes per tetrahedron, position, ray and SH record in the blob).
- A skeleton JSON is `{joints: [{name, parent, localPos, localQuat, animTranslationScale, resourceGroups, mirror}]}`; `name` falls back to 16 hex digits and `mirror` is `mMirrorBoneIndex` (−1: none).
- A particle JSON is `{name, animations: [{name, samples}]}`; `name` is the animation's symbol (16 hex digits) and `samples` its 1024 × 12 floats (offset xyz, unused, a 2 × 2 corner matrix, colour RGBA over normalised life), read from the file's baked floats or, when it ships none, from the textures the exe's shader samples.

## Enlighten

- An S2 scene whose boot holds `<scene stem>.enl` (the file the exe loads with the scene, [enlighten](../s2/enlighten.md) "Where the data comes from") gets `enlighten/<scene stem>/`; S1 slices have none.
- `sys<n>.core.bin`, `sys<n>.iw.bin`, `sys<n>.caw.bin` and `sys<n>.vis.bin` are system n's RadSystemCore, InputWorkspace, ClusterAlbedoWorkspaceMaterialData and PrecomputedVisibility blobs, and `probe<n>.bin` probe set n's RadProbeSetCore, byte for byte as the `.enl` holds them: the solver reads them in place.
- `manifest.json` holds `source` (the `.enl`), `scene`, `basis` (paths of the two bases), `signature` (signature, magic, version), `name` (the file's own `mName`), `systems` and `probeSets`.
- Each system: `name` and `envTileName` (16 hex digits: the Symbol meshes name in their `Render Scene Enlighten Data`), `guid` (32 hex digits, low half first), `width`, `height`, `validPixels`, `directional`, `clusters`, `inputPoints`, `groups` (the tree entries K), `files` (`core`, `iw`, `caw`, `vis`) and `objects`: each blob's `length` and its block table (`record`, `type`, `flag`, `offset` when not empty, `length`, and `magic` and `version` for Enlighten's `GE..` blocks).
- Each probe set: `envTileName`, `guid`, `probes`, `probesOutput`, `box` (four float4 rows), `file`, `length` and `blocks`.
- A file path is relative to the scene's directory; a blob equal byte for byte to one already written in the slice points to that file (`../<other scene>/<file>`).
- `basis_solve.bin` and `basis_probe.bin` are 256 float4 each, copied from the exe ([enlighten](../s2/enlighten.md) "The irradiance solve"); every scene's manifest points to them.
- `manifest.json` also holds `probeMesh` when the scene has a light-probe file: `source` (the `.probe`), `file` (`probe_mesh.bin`), `tetrahedra`, `vertices` and `sh`, one entry per light quality level (`probe_sh<q>.bin`, or null where the file has no set); `probe_mesh.bin` is the file's TetrahedralMeshData after its block size (i32 version, i32 T, i32 V, T × 60-byte tetrahedra, V × 12-byte positions), which probe-lit meshes walk, and each `probe_sh<q>.bin` that level's SH set as shipped (V × 12 i16) ([s2/lighting](../s2/lighting.md) "Light probes", [enlighten](../s2/enlighten.md) "Probe consumers").
- `materials.json` (`mcsm.enlighten-materials/1`) is the material table the session queues from ([enlighten](../s2/enlighten.md) "Materials"): `agents` maps every mesh agent the scene's systems name to its meshes' materials, each with `material` (the resource Symbol) and the five keys `albedoColor`, `albedoIntensity`, `emissiveColor`, `emissiveIntensity` and `transparency`, each a `value` through the material's prop chain and, where a T3MaterialData of the chain maps the key to a runtime name, that `runtime` Symbol (the agent's property under it wins at run time).
- `mcsm slice … --only=enlighten` walks the slice as usual but writes only the `enlighten/` folders; `--only=textures` writes only `textures/`.
- The meshes' `Render Scene Enlighten Data` stays in their agents' `keys` in the manifest and in the `.fscene`'s `telltale.keys` components; its mUVTransform applies to the mesh's UV set 4 (`uv4` in the GLB's `uvSets`).

## scripts/

- Every winning `.lua` of the mount is written decrypted: bytecode as `<name>.luac`, source as `<name>.lua`.
- `index.json` maps each script name to `{file, chunkName, archive, sha256}`; `chunkName` is the bytecode's source name, `archive` the archive file it came from, `sha256` the hash of the bytes written.
- With `--views`, each bytecode chunk also gets a decompiled view at `scripts/view/<name>.lua`, unluac 1.2.2's text made by `decompileLua` of `packages/telltale`.

## shaders/

- S2 slices only; written by the slicer's shader stage (`tools/mcsm/lib/src/slice/slice_shaders.dart`, `shader_bundle.dart`) from the install's `t3fxpack` packs ([shaders](../s2/shaders.md)). No index: names say what each file is.
- `programs/<effect>/<k>/<crc>.q<quality>.s<static>.d<dynamic>.p<pass>.<vert|frag|comp>`: each stage of each program the slice draws with, as GLSL, the editable form. `<effect>` is the exe's effect name, with `.<id>` after it when other effects share the name; `<crc>` is the material CRC (16 zeros for engine programs); `static` and `dynamic` are the feature words in hex; `<k>` is the bundle shard, 25 entries of the effect in name order (a player reads a whole shard for any one of its shaders).
- A program is left out when the renderer's fallback (the family member with the most of its features and no others) would draw it with the same code.
- A native shader's declarations are in its file, its body in `programs/<effect>/bodies/<hash>.glsl`, included by its path from `programs/` (the bundle's include directory); a renderer reads a shader's interface from the declarations: blocks, textures, samplers paired by `<texture>_S`, vertex inputs `vsi<register>_<SEMANTIC><index>`, storage.
- A block the compiler drops is a plain struct in the file, so the file declares what the shader binds.
- `programs/mcsm/<k>/null.frag`: the empty pixel shader depth-only passes draw with.
- `programs/mcsm/<k>/stencil_copy.vert` and `stencil_copy.frag`: the renderer's copy of a depth target's stencil into a uint texture, for the depth reduction's stencil read (a triangle from three clip-space positions; a `StencilCopy` block of one row whose `x` is the value written to `.y`).
- `programs/mcsm/<k>/depth_clamp.frag`: the pixel shader depth-only draws of a depth-clamped vertex stage (the key light's cascades, which write `mcsmDepth` at location 15) draw with: their depth clamped per pixel, as Direct3D's depth clamp does ([s2/lighting](../s2/lighting.md) "The key light's cascades").
- `programs/mcsm/<k>/dof_near4.frag`, `dof_near16.frag`, `dof_reach.frag`, `dof_blur_h.frag` and `dof_blur_v.frag`: the renderer's own depth of field passes, pixel stages drawn with the vertex stage of the game's blur: where near pixels are (per 4 × 4 texels of the blurs' input, then per 16 × 16), each tile's reach (`.r` along the row, `.g` both ways, by BufferPost's near radius), and the game's two blurs over the taps the reach map and the pixel's own circle of confusion leave ([areas/s2](../../areas/s2.md)). A slice without them draws the game's blurs.
- `buffers.glsl`: the frame's constant buffers as named uniform blocks; the renderer fills them by member name at their std140 offsets.
- `bundle/<metal|vulkan>/<effect>.<k>.shaderbundle.gz`: impellerc shader bundles, gzip-compressed, one backend each; an entry is named `<effect>/<file>`.
- A Metal entry carries its MSL source and, when the slice was made on a Mac with Apple's Metal toolchain, that source compiled to a Metal library in `BackendShader.compiled` (engine patch 0004), with the flags the engine's run-time compile of the source uses (MSL 2.3, preserved invariance; the SDK's macOS as target); the engine loads the library and compiles the source only when there is none or it doesn't load (an older macOS). A library is a function of its source, flags and toolchain, so Mac slices of one commit and toolchain stay byte-identical; a slice made elsewhere has source-only Metal bundles.
- `build.log`: the impellerc used, whether the Metal libraries were compiled, and what failed or Apple's compiler refused, as text.
- `not_native.txt`: what is still translated, or a program whose sampler set the code's table doesn't give.

## S2 meshes

- A mesh's buffers as stored go in its glb's binary chunk, with accessors over them under a mesh no node uses, named `<mesh> streams`: a primitive per batch with its index range, the stored position as `POSITION` and the other attributes as `_STORED_<SEMANTIC>_<set>`; batch and mesh values the renderer reads ride in `extras`.

- A mesh's vertex colour is data to S2's shaders (sway weights, a vertex alpha), so its glTF attribute is `_COLOR_<set>`, not `COLOR_n`, which a viewer would multiply into base colour.

## S2 materials

- Each material's record of named values goes under `MCSM_telltale_material` of the glTF material whose T3MeshMaterial handle matches it, or in `materials/<file>.gltf` ([materials](../s2/materials.md) "In a slice").
- The same glTF material holds the material's values as glTF fields, KHR extensions and `MCSM_material`, with its textures as glTF textures of the document ([material extension](material-extension.md)).

## The manifest's records

The slicer writes four records to their own files and, as its last step, folds them into `manifest.json` before its
agents (`slice_records_fold.dart`), so the manifest still ends with its assets, references and unresolved names; an
asset's output that named a record file names `manifest.json`. A slice made before keeps the files, and readers fall
back to them (`sliceRecord` of `mcsm_paths`).

- `resourceSets` (once `resource_sets.json`) is a list, one entry per resource set description: `{name, priority, mode, location, enabled, files}`; `enabled` is true for constant sets and the sets this boot enables, and `files` lists the set's `.lua` and `.prop` files.
- `engineApi` (once `engine_api.json`) is the sorted list of Lua C function names the exe registers through its static initialisers (the `push name; push fn; push eax; mov ecx, obj; call register` sites).
- `symbols` (once `symbols.json`; in the game folder the cook's `cooked/symbols.json`, from the names the episode's own files hold: `cook_symbols.dart`) maps each CRC (16 hex digits) found as `$sym` or `$handle` in `json/` and `flows/` to its name, where one is known; files are read in path order, so the key order does not depend on the file system. The player reads `resourceSets` and `engineApi` with the rest of the manifest; `symbols` and `audit` only the tools and the debug info read.

### audit

`audit` (once `audit.json`) is the clip census: every (animation, agent or skeleton) the game can play, as far as the slice's data says, that the slice has no clip for.

- `{count, byReason, gaps}`.
- A gap is `{animation, agent, skeleton, reason, via}`, grouped by (animation, agent or skeleton, reason) with every via listed.
- Gap reasons:
  - `not in scene (runtime-only)`: a play whose agent no walked scene has (Lua picks it at run time), so no skeleton is known;
  - `not in scene <scene>`: a play whose agent the chore's scene lacks;
  - `conversion failed: <error>`: a bound clip whose conversion threw;
  - `output missing`: a converted clip whose file is not on disk.
- `byReason` counts gaps under `agent runtime-only`, `agent not in its scene`, `conversion failed` and `output missing`.

## In the game folder

- An episode of the game folder (`converted/game/<name>/`) holds the files above that differ from its season's, plus
  `metadata.yml` (its dependencies, its slice arguments as `slice:`, its `format` and `compatible` and how it was
  made). Its manifest is trimmed (`trimManifest`): no `slice`, `converter`, `format`, `arguments`, `references` (the strings bank's `audio/event_symbols.json` holds every event; `eventPath` reads it),
  clips' `via`, voice sample counts or `profile.enabledSets`; the slicer's `warnings`, `audit`, `references`, the
  clips' `via` and the agents' and voice lines' `unresolved` entries are the episode's slice report,
  `$MCSM_DATA/reports/slices/<name>.json`, which the tools read through `sliceRecord`. Its `agents` and `symbols` are
  the cook's (`cooked/agents.json`, the same entries as `agents[]` below; `cooked/symbols.json`); its `assets` and
  `files` are its `assets.json`: a JSON array, one entry a line, each a file it has (`source`), with the walk's
  `type` (a `files` key) where the walk reached it, and an `assets[]` entry's `kind`, `outputs`, `skeleton` and
  `agent` where it was converted (no `status`; `via` and the voice sample counts are the report's); its `unresolved`
  keeps the entries whose reason is `exe cannot load` or `named, but not in this boot`; the [pipeline](../../areas/pipeline.md) "The game folder" has the layout.
- A slice made by the episode check (`--reslice=<root>`) carries no record of its making; the check reports the
  `mcsm game take <slice> --episode=… --at=<commit> --step=…` that adds it to the episode's `provenance:`.

## The .fscene

`scenes/<stem>.fscene` is a scene document of `package:scene` built from the manifest by `buildSliceScene` (`packages/mcsm_convert/lib/src/slice/slice_scene.dart`).

### Identity

- The document id is 16 bytes: the CRC-64 of the scene name, then the CRC-64 of `mcsm-slice`, both little-endian.
- Node ids come from a fixed session, `0x6d63736d` (`mcsm`), so rebuilding a slice gives identical documents.
- The generator string is `mcsm slice (2d-2)`.

### Frame mirroring

- The manifest and every `telltale.*` component hold Telltale's right-handed frame; the `.fscene` node transforms are left-handed.
- The mirror is `T = (x, y, z) → (x, y, −z)` and `Q = (x, y, z, w) → (−x, −y, z, w)`; see [frame](../telltale/visual/frame.md) "Mapping to the `.fscene` frame".
- Vectors read from `telltale.*` components must be mirrored the same way.

### Nodes and components

- Each agent of the scene (in manifest order) is one node, named after the agent, with its mirrored transform and `startVisible`.
- An agent attached to another becomes its child; an attachment to a missing agent, to itself or in a cycle leaves the agent a root with `attachInvalid` (`missing`, `self`, `cycle`) and, when missing, `attachMissing`.
- `telltale.agent`: `kind`, `index` (manifest order), `record` (`../json/scene/<scene>.json`), `props`, `meshes`, `skeleton`, `attachAgent`, `attachNode`, and `missingOutputs` when a rig or mesh output was not written.
- `telltale.light`, `telltale.camera`, `telltale.scene` or, for other kinds, `telltale.keys`: `{keys}`, the manifest's `keys`; non-finite numbers are written as strings.
- `telltale.clips`: `{clips}`, the sorted `../animations/<skl>/<anm>.glb` paths bound to the agent (prop clips have no glTF and are not listed).
- `telltale.altMesh`: on a hidden child that is an alternate mesh, `{mesh: <stem>.d3dmesh}`.

### Prefab instances

- A character node instances its rig, `../rigs/<rig>.glb`, with one `visible` override per manifest mesh.
- A prefab node has the id `LocalId(0x5ce4e5, <glTF node index>)`, the ids of flutter_scene 0.24.3's glTF importer, so an override addresses a rig node as `LocalId(0x5ce4e5, index)`, and the rig's node order must stay stable: joints first, then meshes.
- A rigid agent gets one child node per mesh output (`<agent>/<mesh stem>`), each instancing `../meshes/<stem>.glb` with the mesh's visibility; a single-root GLB merges into its instance node, so a hidden mesh is never the agent's own node.
- Alternate meshes are extra hidden children with `telltale.altMesh`.
- An attachment to a joint (an `attachNode` other than the target's root) is an `Attachment` on the target's rig instance, parented to `LocalId(0x5ce4e5, <joint index>)`.

## Rigs

- A rig is one GLB per (mesh prop, skeleton) among character agents, named after the prop that sets the meshes (`agent_<name>` when the scene sets them); a second skeleton under the same name appends `__<skl stem>`.
- The glTF scene is multi-root: the joint tree's root first, then one node per mesh (glTF wants skinned mesh nodes at the root).
- Joint nodes come first, in skeleton order, each named by its joint symbol (`jointName`: the name, else 16 hex digits); mesh nodes follow, named by mesh stem.
- Skinned meshes share one skin; a mesh without a bone palette stays unskinned.
- Each mesh node carries `extras.visible`: the prop's default `Mesh <stem> - Visible`; per-agent visibility is in the manifest and the `.fscene` overrides.
- Clips name their channels' target joints the same way, so a clip binds to a rig by joint name (Clips, below).

## Clips

- A clip is converted once per distinct (animation, skeleton), against the skeleton of the agent that plays it, into `animations/<skl stem>/<anm stem>.glb` and a sidecar `animations/<skl stem>/<anm stem>.json` (`convertAnimation`, `packages/mcsm_convert/lib/src/anim/anim_convert.dart`).
- An animation played on an agent without a skeleton (a prop) is a prop clip: only the sidecar, at `animations/_props/<anm stem>.json`.
- A clip carries the skeleton's bone tables (`boneScale`, `boneRotationAdjust`, `boneAnimScale`) and the animation's bones the skeleton lacks (`unboundBones`) in its extras, so the runtime can carry it to another skeleton ([runtime](../../areas/runtime.md) "Clips on another rig").
- The bone rule behind the layers is in [animation](../telltale/visual/animation.md) "Animation → bone transforms".

### The GLB

- Its scene holds the skeleton's joint nodes with their rest pose (`translation` = `localPos`, `rotation` = `localQuat`), each named by `jointName`, the same names the rig's joint nodes and mesh skins use; a clip therefore binds to a rig by joint name.
- It holds up to four glTF animations, one per layer that has tracks, named after the animation's stem:

| animation | `extras.layer` | `extras.additive` | `extras.space` |
|---|---|---|---|
| `<name>` | `pose` | false | `local` |
| `<name>#additive` | `pose` | true | `stored` |
| `<name>#root` | `root` | false | `local` |
| `<name>#root+additive` | `root` | true | `stored` |

- Skeleton pose values (uncompressed or `CompressedSkeletonPoseKeys`) give one track per bone; a symbol-0 bone lane (the padding to a multiple of 4) maps to no joint.
- A root value drives joint 0; a single-bone `KeyframedValue<Transform>` drives the joint named like the value; every other value goes to the sidecar.
- Each joint's track is a `translation` and a `rotation` channel over one time input.
- Skeletal tracks are `LINEAR`; a keyframed value whose keys all have interpolation off is `STEP`.
- Key times are strictly increasing (of equal times the last key stays), and rotations are normalised and hemisphere-continuous.
- In a `local` layer the key rotation replaces the rest rotation, and the stored translation Ts becomes the local translation: R·(S·Ts) for a homogeneous value (a pose bone with flag 0x200, or a keyframed value marked homogeneous), A·Ts per axis (A = `animTranslationScale`) for a non-homogeneous one. [EXE 0x692cc0, 0x68d4c0, 0x68cf70]
- In a `stored` (additive) layer the translation stays as stored; the reader composes it with `extras.boneScale` (S) and `extras.boneRotationAdjust` (R) of the file.
- S is |`localPos`| (1 for a zero-length bone); R is the rotation that takes the bone's direction divided per axis by A, normalised, onto the bone's direction (identity when A is uniform); R·v is the exe's quaternion rotation v + w·t + u×t with t = 2·(u×v). [EXE 0x675a00]
- A layer's `extras` may also hold:
  - `nonHomogeneous`: joints keyed by non-homogeneous values, composed with A rather than S and R;
  - `conflicts`: joints keyed twice in one layer (the first track stays);
  - `boneValues`: joints driven by a kind-3 single-bone `KeyframedValue<Transform>`, whose evaluation never reads the controller's mirror bit, unlike skeleton pose values, so a mirrored resource leaves them as they are. [EXE 0x5bdde0, 0x83c6a0, 0x843910]
- The file's top-level `extras` hold `source` (the stem), `skeleton`, `length`, `additiveMask`, `flags`, `unboundBones` (bone symbols the skeleton lacks), and per joint in skeleton order `boneScale`, `boneRotationAdjust` (x, y, z, w) and `boneAnimScale` (A).

### The sidecar

- `{source, length, values}`: the values the glTF does not carry (property values, movers and the rest), each `{name, kind, type, flags, value}` with `value` in typed JSON.
- A prop clip's sidecar has the same shape and holds every value that is not skeletal.

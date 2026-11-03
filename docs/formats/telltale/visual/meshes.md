# Meshes and skeletons: D3DMesh (S1, S2), Skeleton

This file covers the mesh class of both seasons, the skeleton class they share, and the type hashes the symbol tables could not name.
Textures are in [textures](textures.md), animation in [animation](animation.md), the coordinate frame in [frame](frame.md).

## How the layouts are known [LOCAL]

- Readers parsed every sampled file exactly, and every block and section ended where its size said: 900 S1 and 401 S2 meshes, 250 + 250 textures, all 314 S1 and all 268 S2 skeletons, 600 + 600 animations.
- For S2, recomputing each class's version CRC from TelltaleToolKit's member lists reproduces the files' CRCs for every class here, which proves member order and blocking. [SRC TelltaleToolKit]
- The S1 (MSV5) version-CRC formula is unknown, so S1 layouts rest on exact parsing alone.

## Serialization additions for visual classes [LOCAL]

The MetaStream rules (blocking, primitives, containers, handles) are in [archives](../archives.md) "Shared serialization rules".
- `BoundingBox` (6 f32) and `TRange<float>` are not blocked.
- `Sphere` ([u32=20] centre xyz, radius) and `Transform` ([u32=32] quaternion xyzw, translation xyz) are blocked.
- Objects written by custom code are not blocked at the top level: stream headers, S1 `T3IndexBuffer` and `T3VertexBuffer`, S2 `T3GFX*`, and `T3MeshTexCoordTransform`.

## Name hashes [LOCAL]

- `Texture.mNameSymbol` is the crc64 of the texture name without its extension.
- A bone name is the crc64 of the lowercased name.
- `Animation.mName` is the crc64 of the file name with `.anm`.

## D3DMesh, S1 (version 2d80f18c, mVersion 18) [LOCAL] [SRC TelltaleToolLib D3DMeshLegacy.h]

Field names follow TelltaleToolLib.
Everything is in the default section; the debug and async sections are empty.

### Fields, in order

- String name; i32 version (18); u32 flags (0x02340001 static, 0x02b40001 skinned); BoundingBox; Sphere.
- `DCArray<TriangleSet>`.
- DCArray vertex animations (empty).
- `DCArray<DCArray<PaletteEntry>>` bone palettes.
- DCArray skinning data (empty) and bone data (empty).
- `DCArray<DCArray<LocalTransformEntry>>` local transform palettes (only fx_halo* and beam meshes).
- i32 triangle-strip state; i32 animated vertex count.
- `SArray<DCArray<Texture>,14>` textures.
- 5 × Vector2 UV scales (diffuse, lightmap, shadow map, detail, scaled), all (1,1).
- 2 empty tool containers; bool tool props.

### Custom tail

- `T3IndexBuffer{i32 format (101 = INDEX16), i32 count, u32 flags, i32 usage}`, then count × u16.
- 2 vertex buffers, each `{i32 nVerts; i32 stride; u32 flags; i32 usage; [b]SArray<T3VertexComponent{u32 offset; u32 count; i32 type},13>; nVerts × stride bytes}`.
- Triangle lists.

### TriangleSet

- u32 flags; i32 bone-palette index (−1 = none); i32 local-transform palette and index.
- i32 min vertex, max vertex, start index, primitive count.
- BoundingBox; Sphere.
- `SArray<int,14>` per-slot texture index; empty `DCArray<u16>` strips; i32 total indices.
- Material: f32 bump/detail-bump/specular power; Color specular/ambient/toon outline/toon outline invert; f32 toon outline size, toon min/max Z, glow, receive-shadow intensity; i32 alpha mode; f32 reflectivity; i32 toon shades; i32 UV-gen mode; f32 screen-space UV scaling, specular-on-alpha, subsurface radius; Color diffuse.

### Other entries

- PaletteEntry `{u64 bone; BoundingBox; Sphere; i32 nVerts}`.
- Texture `{Handle<T3Texture>; u32 flags; u64 nameSymbol; BoundingBox; Sphere; f32 maxObjAreaPerUVArea; f32 avgObjAreaPerUVArea}`.
- LocalTransformEntry `{Transform; i32 cameraFacingType}`.
- Only three S1 meshes have local transform palettes, all of type 0. [LOCAL full S1 scan]
  `fx_haloWitherstormStageB` and `fx_haloEndermanA` have one identity entry.
  `fx_witherstormDamageLightBeam` has 39 entries along z; the set's vertices pick theirs by slot 4, which holds the entry's register, 3 per 4×3 matrix (0, 3, 6 …).

### How the exe draws a local-transform palette set [EXE 0x69d560, 0x675a00, 0x69b2e0, 0x97fdd0, 0x674b00, 0x674d10, 0x674ed0, 0x672290]

- Each frame, for each entry, the draw 0x69d560 builds P = S_axis · R_face · T(R·t) · S_g · R⁻¹ · S_ga⁻¹ (row vectors).
  t is the entry's translation.
  R is the node's world rotation (node +0x490), applied by 0x675a00.
  S_g is the Render Global Scale (RO +0x34c), S_axis the Render Axis Scale (RO +0x350), and S_ga their product (RO +0x35c, computed by 0x69b2e0).
- P is uploaded as the set's single-matrix skinning palette (0x97fdd0) under the object's world matrix S_ga · R · T(p).
- The vertex therefore lands at p + g·(R_face·(axis ⊙ v) + R·t).
- R_face by type: 0 = 0x674b00 (q_cam · q(180° about Y), the same as the agent `Camera Facing`), 1 = 0x674d10, 2 = 0x674ed0 (untraced, unused in S1).
- Any other type takes the entry's own transform (0x672290).
- The entry's rotation is not read for types 0 to 2.
- The Witherstorm's halo (`light_char_witherstorm_halo`, a 46 × 46 quad 27 units behind the root, alpha mode 5) faces the camera this way rather than turning with the Witherstorm. [LOCAL]

### Vertex component slots

Each slot indexes the 13 components; type codes are 1 F32, 3 U8N, 4 S16N, 8 U8, 11 F16.

| Slot | Meaning | Format | Notes |
|---|---|---|---|
| 0 | Position | F32×3 | |
| 1 | UV0 | F16×2 (or F32×2) | |
| 2 | Normal | S16N×3, padded | |
| 3 | Blend weights | S16N×4 | 298 S1 meshes (characters, some props); 294 of them have multi-bone vertices [LOCAL full S1 sweep] |
| 4 | Blend indices | U8×4 | value = 3 × palette index (a float4x3 register index) |
| 5 | Vertex colour | U8N×4 | present exactly when set flags have 0x20000 or 0x400; byte order (RGBA vs D3DCOLOR BGRA) unverified |
| 6 | unknown | F32×1 | 1 file (`ui_dot`) |
| 7 | Tangent | S16N×4 | present exactly when slot 2 (normal map) is used; TelltaleToolLib has this swapped |
| 8 | Toon-outline smooth normal | S16N×3 | present exactly when set flags have 0x300000 |
| 9 | Lightmap UV | F16×2 | |
| 10 | Detail UV | F16×2 | |
| 12 | unknown | S16N×2 | 22 UI meshes and `obj_dummy` |

### Texture slots

- 0 diffuse (texture type 15), 1 lightmap `<mesh>_000.d3dtx` (DXT1, type 17), 2 normal map (type 3), 3 environment (type 12), 4 detail, 11 emissive (type 18 or 15).

### Textures the data names but the game never shipped [EXE 0x666d67, 0x470cd0, 0x475440, 0x470c70] [LOCAL]

- Every shader sampler parameter (Sampler_sDiffuseMap, sLightMap, sNormalMap, sEmissiveTextureMap, sEnvironmentMap and the rest) starts with the static black texture as its default.
  The table is set up from 0x666d67 with the getter 0x470cd0.
- The static black texture is `ttcache:static_black_texture.d3dtx`, made RGBA (0, 0, 0, 0) at 0x475440; the static white one (0x470c70) is RGBA 1.
- That a null slot texture takes the parameter default when the draw binds it is inferred; for the emissive map below either path draws the same. [INF]
- Ep104's `obj_pigLauncherWitherA_redstoneLineOn.d3dmesh` (the pig launcher in SorenCourtyard104Destroyed) names `obj_gunGatlingRedstone_glow.d3dtx` (crc64 25053ec890c32630) as its emissive map, and it is in neither season's archives.
- A black emissive map adds nothing: the colour term is `+ emissive·alb·2` and the glow term `+ emissive.r·I/2`.
- Of the 290 hashed references whose names are not in the install in the Ep101 to Ep104 slices, 16 names are known (catalog stems × suffixes × extensions).
  None of them shipped in S1; two ship only in S2: `minecraftGM_face_browsFurrow.anm` and `skM1_action_jesseClimbsDownLedge.anm`.

### Skinning [LOCAL]

- A vertex's bones come from the palette of the triangle set that indexes it: bone k = `palettes[set.bonePaletteIndex][blend[k]/3]`.
- Without a weights stream (slot 3 absent) a vertex has one bone.
  Set flag 0x1000000 marks single-matrix skinning.
- With slot 3 a vertex has up to 4 bones, with S16N weights (take |w| and normalise).
- Positions are model-space bind pose.
- Across all 3,148 skinned S1 meshes, each palette set's `[mMinVertIndex, mMaxVertIndex]` equals the span it indexes and is dense, sets with different palettes never overlap, and no vertex is bound differently by two sets. [LOCAL full S1 sweep]

### Alpha modes [SRC]

- 0 normal, 1 alpha, 2 alpha + test, 3 alpha test, 4 inverse test, 5 add, 6 multiply, 7 inverse multiply, 8 alpha add, 9 alpha subtract, 10 alpha + inverse test.
- How the exe blends them is in [materials](materials.md).

### Pitfalls [LOCAL]

- The stored bounding-box max is max(vertex max, 0) per axis, so every box has to be recomputed from the vertices.
- UVs are used as stored, with no V flip for glTF: row 0 of the texture data is v = 0.
- UV sets are sparse: 108 S1 meshes have a detail UV (slot 10) but no lightmap UV (slot 9), while glTF needs TEXCOORD_n contiguous from 0. [LOCAL full S1 sweep]
- 13 S1 meshes store (0,0,0) tangents on 48 vertices.
- 477 S1 meshes (8,953 vertices) store a (0,0,0) normal, mostly on degenerate triangles left by the authoring tool.
- Palette-less character meshes are empty: `skM1_jesse_hairHelmetVR`, `skM1_jesse_timArmorMeshes` and the sheep mouth visemes have 0 vertices.
- Slots 6 and 12 have no glTF semantic.

## D3DMesh, S2 (version 45238eef, mVersion 45; one file 9de722c0 v46) [LOCAL] [SRC TelltaleToolKit]

The layout is proven by the version CRCs.
Every winning mesh and every copy in the archives (23,271 copies, 6,849 skinned) reads with it, writes back byte for byte and converts. [LOCAL research/2026-11-03/s2a1 s2_sweep.dart, mcsm json --check]

### Members

- String name; i32 version; bool tool props.
- v45: i32 lightmap-UV type, f32 texel area, f32 global scale, i32 texcoord version, u32 width/height.
- v46: f32 global scale, i32 texcoord version, u64 LOD-param CRC. [SRC TelltaleToolKit global.vdb.json]
- The one v46 mesh, `obj_logoMinecraftSMJapan201`, also stores T3MeshLOD at version c73ac2d7: S2's 7db8ec92 members plus Flags `mFlags` after the sphere and u32 `mTextureAtlasWidth`, `mTextureAtlasHeight` after the batch count; that member list reproduces the CRC and reads the file exactly. [LOCAL vcrc solve]

### Custom part

1. Materials as internal resources: `u32 n × {u64 name; u64 typeCrc(PropertySet); [b]PropertySet}`; the PropertySet holds a `T3MaterialData`, whose members are followed by `u32 n × {u32 index; T3MaterialCompiledData}` (a BinaryBuffer inside is `u32 size; bytes`).
2. u32 tool-data flag.
3. [b]T3MeshData:
   - LODs: [b]DCArray<T3MeshLOD>, always 1; each LOD has:
     - [b] default and shadow batches;
     - stream bitset, BoundingBox, Sphere;
     - u32 vertex-state index, primitive count, batch count;
     - f32 pixel size;
     - [b]DCArray<Symbol> bones (the skinning palette).
   - Textures: always empty; textures live in the materials.
   - Materials: [b]DCArray<{[b]Handle<PropertySet> internal resource; u64 baseName; u64 legacyProp; BoundingBox; Sphere; u32 flags}>.
   - Empty material overrides and local transforms.
   - Bones: [b]DCArray<{u64 bone; BoundingBox; Sphere; i32 nVerts}>.
   - Material requirements (3 [b] bitsets) and a [b]u32 vertex-stream bitset.
   - BoundingBox (exact in S2); Sphere; i32 endian.
   - Position scale (1,1,1), W-scale 0, offset 0: positions are not quantised.
   - f32 texel area; u64 property key base; u32 vertex count; u32 flags (0x21 = skinned).
   - Not blocked:
     - UV transforms: `u32 n × {u32 set; Vector2 scale; Vector2 offset}`.
     - Vertex states: `u32 n × {u32 verticesPerInstance; u32 nIdx; u32 nVtx; u32 nAttr; nAttr × {i32 semantic; i32 format; u32 set; u32 buffer; u32 offset}; buffers × {i32 resourceUsage; i32 format; u32 usage; u32 count; u32 stride}}`.
4. Async section: per vertex state, index payloads then vertex payloads (count × stride), ending exactly at the end of the file.

### T3MeshBatch

- BoundingBox; Sphere; u32 usage.
- u32 min/max vertex, base index (0), start index, primitive count, index count.
- [b] T3MeshTextureIndices: u32 (type, index) pairs until a u32 with bit 31 set; every shipped batch has none.
- `BitSetBase<N>` (vertex streams, material requirements) is N blocked u32 words.
- i32 material index; u32 adjacency start.

### Index buffers

- Indices are U16.
- Buffer 0 (usage 10) holds the default batches; buffer 1 (usage 2) holds the shadow batches.

### Vertex attributes [LOCAL research/2026-11-03/s2a1 s2_mesh_stats.dart, every S2 mesh] [SRC TelltaleToolLib]

An attribute is `{i32 semantic; i32 format; u32 set; u32 buffer; u32 offset}`.
Semantics: 0 position, 1 normal, 2 tangent, 3 blend weight, 4 blend index, 5 colour, 6 texture coordinate.
Formats: 2 F32×2, 3 F32×3, 23 SN16×2, 24 UN16×2, 25 SN16×4, 26 UN16×4, 32 U8×4, 37 SN8×4, 38 UN8×4; index buffers are format 16 (U16), stride 2.

| Attribute | Format | Notes |
|---|---|---|
| Position | F32×3 | |
| Normal (set 0) | SN16×4 (environment) or SN8×4 (skinned) | unit length; w always 0 |
| Normal (set 1) | SN16×4 or SN8×4 | on 117 meshes; meaning open [INF] |
| Tangent | SN16×4 or SN8×4 | w = ±1 |
| Blend weights | UN16×4 | sum to 1, some all-zero vertices; mostly one bone |
| Blend indices | U8×4 | direct index into the LOD's bones (no ×3), always below the palette size |
| Colour 0/1 | UN8×4 | |
| UV0 | UN16×2 (characters), SN16×2 (blocks) or F32×2 | quantised ones have a UV transform |
| UV1–3 | F32×2, SN16×2 or UN16×2 | material UVs |
| UV4 | SN16×2, −1 to 1, no transform | 960 meshes; Enlighten's: the agent's mUVTransform places it in its system's output ([enlighten](../../s2/enlighten.md) "Settings and mesh data") [LOCAL dxbc_disasm.py] [LOCAL uv_check.dart] |
| UV5 | SN16×2, 0 to 1, no transform | the lightmap UV, 2,869 meshes ([textures](textures.md) "Lightmap atlases") |

### UV dequantisation

- uv = raw/65535 (UN16) or raw/32767 (SN16), × scale + offset of that set's UV transform.
- TelltaleToolLib divides by 65536, which fits the data worse.

### Materials

- Materials are embedded PropertySets with flags 0x4000000, with parents such as `material_character_base.prop`.
- Keys: `Material - Diffuse Texture` / `Normal Map Texture` / `Specular Map Texture` / `Emissive Texture` / `Environment Map`, `Material - Emissive Color/Intensity`, `Enable Glow`, `Light Group Key`, `Enlighten Precompute`, `__T3MaterialData__` (compiled shader data).
- Of the 220 distinct keys in S2's mesh materials, 29 are named by the exe's strings, alone, after `Material - ` or between that and ` Texture`; the rest are hashes only. [LOCAL]
- Unused slots point at `color_000.d3dtx`, a 4×4 DXT1 placeholder.
- A batch's textures are found by material index → `Handle<PropertySet>` → internal resource → texture handles.

## Skeleton (S1 faa1dab0, S2 5d2bab5b; same layout) [LOCAL every file]

The class is `[b]DCArray<Entry>`; each Entry is:
- u64 joint name; u64 parent name; i32 parent index (−1 = root; always less than the entry's own index).
- u64 mirror bone name; i32 mirror bone index.
- Vector3 local position; Quaternion local rotation (rest pose relative to the parent).
- [b]Transform rest transform.
- 3 × Vector3 translation scales: global, local, anim.
- [b]Map<String,float> resource-group membership (e.g. `AG_LegLeft`).
- [b]BoneContraints `{i32 type; Vector3 hinge axis; [b]SArray<TRange<float>,3>}`.
- u32 flags.

### Mirror bones [EXE 0x83c200, 0x843600] [LOCAL all 314]

- The mirror bone index points into the same skeleton and is always the named joint's.
- Centre bones name themselves, and pairs are symmetric.
- It is −1 only where the mirror bone is not in the skeleton (19 S1 entries, the Witherstorm halves).
- Mirrored playback reads it at Entry +0x20, with entries 0xe8 bytes long (0x83c200, 0x843600); see [animation](animation.md) "Animation → bone transforms".

### Translation scales [LOCAL all 314]

- On every bone anim = global ⊙ local.
- The scales are not always 1: 30 S1 skeletons have a non-unit `mAnimTranslationScale`, 26 of them non-uniform (Axel (1.1, 0.911, 1.1), Petra (1, 1.17, 1), horses, cow, …).
- Jesse's are all 1.

### Rest pose [LOCAL]

- local = T(pos) · R(quat).
- Inverse bind matrices come from the global rest pose.
- Jesse's rig has 53 bones.

## ScriptEnum type hashes [LOCAL]

- `ScriptEnum:<Name>` types contain a colon, which the exe-derived symbol table cannot produce; their names come from script and prop strings.
- One hash, from one S1 chore, is still unknown.

| Hash | Name |
|---|---|
| `9f60b383c5b65967` | ScriptEnum:DialogMode |
| `1c0688fd6a78c6d1` | ScriptEnum:ReticleActions |
| `45420f3d44ed112d` | ScriptEnum:GamepadButton |
| `4e5257dab0661351` | ScriptEnum:ControllerButtons |
| `6f2e039e6740e40e` | ScriptEnum:LightComposerNodeLocation |
| `d99415980dae50f8` | ScriptEnum:PropPresetDepthofFieldSAMPLE |
| `07053d1d5732e4d5` | ScriptEnum:QTE_Type |
| `524d5d17bcdd3ce2` | ScriptEnum:LightComposerLightSourceQuadrant |
| `631987af82113cfc` | ScriptEnum:LightComposerCameraZone |
| `73e6a067abdbd2d9` | ScriptEnum:BlendTypes |
| `890fbc61216787a2` | ScriptEnum:StruggleType |
| `fdebd0ddcec6ee6f` | ScriptEnum:ChaseForwardVector |
| `3437131536412935` | ChorecorderParameters |
| `691c7ae3b992f499` | still unknown (one S1 chore) |

## Creeper eyes [LOCAL]

- The creeper's eyes are 2×2 dark texels at (48–49, 21–22) and (52–53, 21–22) of `skM0_creeper.d3dtx`.
- `skM0_creeper_eyelids` sits 0.003 behind the face, and its four eyelid bones rest open (upper y 0.4499, lower 0.2866); `skM0_action_creeperDies` closes them to 0.384 and 0.338.
- The exe draws them with the same recessed look. [ORACLE ep102 env_templeHub_cs_barricade_new_3]

## Open

- What S1 vertex slots 6, 11 and 12 mean (6 and 12 occur in the data). [INF]
- S1 vertex colour byte order: U8N×4 as RGBA, or D3DCOLOR BGRA. [INF]
- The triangle-set flag bits beyond the TriangleSet mFlags table in [materials](materials.md) "TriangleSet mFlags". [INF]

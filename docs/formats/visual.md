# Visual formats: mesh, texture, skeleton, animation

**World frame [LOCAL; research/2026-10-10/REPORT-slice-2d.md §2]:** right-handed, +Y up, characters face +Z. This is the glTF frame, so converted GLBs use Telltale coordinates as they are.
- **Evidence:** UV triple-product sign on characters and UI text (−1 on 375 of 400 meshes), and Jesse's left leg at +x while he faces +z.
- **`.fscene`** documents are left-handed. Convert node transforms with `T.z → −T.z`, `Q → (−x, −y, z, w)`.
  - This is the same conversion flutter_scene's glTF importer applies (`F = diag(1,1,−1)`, `coordinate_policy.dart:36-62`), so mirrored agent transforms and imported prefab content agree.
  - Rendering the treehouse in flutter_scene confirms it: in-game banner text reads correctly, and furniture and characters sit where they should. Left/right against the original game is still unchecked. [LOCAL; research/2026-10-10/REPORT-flutter-scene-2f.md]
- **Cameras** look along their local +Z in the Telltale frame, the same as characters, which is local −Z in the mirrored `.fscene` frame. Up is local +Y. A camera agent's `Field of View` × `Field of View Scale` (degrees) is applied as a vertical angle of FoV·scale·π/240 rad (0.75×), with aspect = `Aspect Ratio` if > 0, else the viewport, which S1 forces to 16:9 (pillarbox or letterbox beyond 0.01; every scene camera has `Aspect Ratio` 0) [EXE 0x5f4320, 0x672740, 0x489720; footage 25.75° vs 25.76° at 70 mm; research/2026-10-11/sp3f/REPORT-camera-fov.md]. CameraLens.lua writes the 35 mm full-frame diagonal angle `fToFov(f) = 2·atan(43.2666/2f)` into `Field of View` every frame on the current camera, so a lens camera's own `Field of View` is overwritten (70 mm → 34.347° → 25.760° vertical). [LOCAL CameraLens.lua]
- **Clip planes:** a camera agent's `Clip Plane - Near` / `Clip Plane - Far` feed Camera +0x174 / +0x178 (setters 0x5f38d0 / 0x5f3930, registered at 0x5fa58d / 0x5fa5f9; both mark the projection dirty, +0x163), which `_BuildProjectionMatrix` 0x5f4320 uses [EXE]. Project.lua sets module_camera's defaults (far 600, near 0.25); Camera.lua warns in tool builds above 1500 [LOCAL]. Ep101 cameras override far a lot: TownFair's 48 cameras 750, WildernessMine's 1000, others 610–1500 (manifest local keys) [LOCAL]. The skydomes are 300 × `Render Global Scale` 2.5 = 750 from their centre, so with a fixed 600 the horizon sky was clipped to the clear colour (TownFair; WildernessMine's black dome below the stars). Port: `CameraView.near/far` (director: the agent's keys; player: `cameraClipPlanes`) → the PerspectiveCamera. The 0.1 clamp in the near setter only applies while [0xd892f4] < 0x18 (untraced; not modelled).
- **Depth buffer:** the projection 0x5f4320 maps the camera's own near/far to depth 0..1 (the standard D3D mapping), and the frame's depth is a 24-bit fixed-point D3D9 buffer [INFERRED: the PC D3D9 depth formats are D24S8/D24X8; the shadow maps are D24X8]. So two surfaces whose depths differ by less than one 2^-24 step tie, and the depth test settles the tie the same way every frame. Port (2026-10-17): the 3D hosts render with flutter_scene's `reversedDepth` and `fitNearPlane` off. A float32 buffer holds [0.5, 1) (everything past twice the near plane) in steps of 2^-24, the D24 step. With the defaults (reversed float depth, a near plane fitted to the content each frame) depth was far finer than the exe's, and coplanar block faces of two meshes, whose depths differ only by their transforms' rounding, flickered against each other (Ep102 NetherTransition lava walls against netherrack, run 20261017-144809 dumps 8, 9, 11, 14). The flicker that was left (dump 14, and the user's run 20261018-153222) was not a depth question: the tunnel pieces of `group_netherTrainTile` (`obj_tunnelXXLTheNetherTransitionB` and others) stayed visible after the tunnel and overlapped the real walls; with the chore values written in agent creation order (engine-api.md "Chore-written values", 2026-10-18) they are hidden as in the exe, and the dump 8/9/11/14 moments show no fighting surfaces (recorded frames and captures; the exe's frames of the same Axel-branch shots, from the oracle, match). Treehouse D1: the 10.53 s frame and the events are unchanged; the 40 s frame changes in 3 pixels. [LOCAL]

**Tags:**
- **[LOCAL]**: verified on our files (the claim says how).
- **[SRC]**: reference only. TelltaleToolLib (TTL) @ecf45ba; TelltaleToolKit (TTK) @07447b6.
- **[EXE]**: read from the game executables' machine code and checked on data.

**How this was verified (2026-10-10):** throwaway Python readers, kept in [`research/2026-10-10/`](../../research/2026-10-10/README.md), parsed every sampled file exactly. Every block and section ended where its size said.

| | S1 | S2 |
|---|---|---|
| Meshes | 900 | 401 |
| Textures | 250 | 250 |
| Skeletons | all 314 | all 268 |
| Animations | 600 | 600 |

**Version-CRC proof (S2 only):** recomputing the version CRC from TTK's member lists reproduces our files' CRCs for every class below. That proves member order and blocking. The S1 (MSV5) CRC formula is unknown, so S1 layouts rest on exact parsing alone.

The MetaStream encoding rules (blocking, primitives, containers, handles) are in [narrative.md](narrative.md#serialization-rules-shared-by-all-metastream-classes). Additions specific to visual classes:
- `BoundingBox` (6 f32) and `TRange<float>` are not blocked.
- `Sphere` ([u32=20] centre xyz, radius) and `Transform` ([u32=32] quaternion xyzw, translation xyz) are blocked.
- Objects written by custom code are **not** blocked at the top level: stream headers, S1 `T3IndexBuffer`/`T3VertexBuffer`, S2 `T3GFX*`, and `T3MeshTexCoordTransform`.

**Name hashes:**
- `Texture.mNameSymbol` = crc64 of the name *without* extension.
- Bone names = crc64 of the lowercased name.
- `Animation.mName` = crc64 of the file name with `.anm`.

## D3DMesh, S1 (version 2d80f18c, mVersion 18) [LOCAL; field names SRC TTL D3DMeshLegacy.h]

Everything is in the default section; the debug and async sections are empty.

**Fields, in order:**
- String name; i32 version (18); u32 flags (0x02340001 static, 0x02b40001 skinned); BoundingBox; Sphere.
- `DCArray<TriangleSet>`.
- DCArray vertex animations (empty).
- `DCArray<DCArray<PaletteEntry>>` bone palettes.
- DCArray skinning data (empty) and bone data (empty).
- `DCArray<DCArray<LocalTransformEntry>>` local transform palettes (only fx_halo*/beam meshes).
- i32 triangle-strip state; i32 animated vertex count.
- `SArray<DCArray<Texture>,14>` textures.
- 5 × Vector2 UV scales (diffuse, lightmap, shadow map, detail, scaled), all (1,1).
- 2 empty tool containers; bool tool props.

**Custom tail:**
- `T3IndexBuffer{i32 format (101 = INDEX16), i32 count, u32 flags, i32 usage}`, then count × u16.
- 2 vertex buffers, each `{i32 nVerts; i32 stride; u32 flags; i32 usage; [b]SArray<T3VertexComponent{u32 offset; u32 count; i32 type},13>; nVerts × stride bytes}`.
- Triangle lists.

**TriangleSet:**
- u32 flags; i32 bone-palette index (−1 = none); i32 local-transform palette and index.
- i32 min vertex, max vertex, start index, primitive count.
- BoundingBox; Sphere.
- `SArray<int,14>` per-slot texture index; empty `DCArray<u16>` strips; i32 total indices.
- Material: f32 bump/detail-bump/specular power; Color specular/ambient/toon outline/toon outline invert; f32 toon outline size, toon min/max Z, glow, receive-shadow intensity; i32 alpha mode; f32 reflectivity; i32 toon shades; i32 UV-gen mode; f32 screen-space UV scaling, specular-on-alpha, subsurface radius; Color diffuse.

**Other entries:**
- PaletteEntry `{u64 bone; BoundingBox; Sphere; i32 nVerts}`.
- LocalTransformEntry `{Transform; i32 cameraFacingType}`.
- Texture `{Handle<T3Texture>; u32 flags; u64 nameSymbol; BoundingBox; Sphere; f32 maxObjAreaPerUVArea; f32 avgObjAreaPerUVArea}`.

**Vertex component slots** (index into the 13 components). Type codes: 1 F32, 3 U8N, 4 S16N, 8 U8, 11 F16.

| Slot | Meaning | Format | Notes |
|---|---|---|---|
| 0 | Position | F32×3 | |
| 1 | UV0 | F16×2 (or F32×2) | |
| 2 | Normal | S16N×3, padded | |
| 3 | Blend weights | S16N×4 | 298 S1 meshes (characters, some props); 294 of them have multi-bone vertices [LOCAL, review sweep] |
| 4 | Blend indices | U8×4 | value = **3 × palette index** (a float4x3 register index) |
| 5 | Vertex colour | U8N×4 | present exactly when set flags have 0x20000 or 0x400; byte order (RGBA vs D3DCOLOR BGRA) unverified |
| 6 | unknown | F32×1 | 1 file (`ui_dot`) |
| 7 | **Tangent** | S16N×4 | present exactly when slot 2 (normal map) is used; TTL has this swapped |
| 8 | **Toon-outline smooth normal** | S16N×3 | present exactly when set flags have 0x300000 |
| 9 | Lightmap UV | F16×2 | |
| 10 | Detail UV | F16×2 | |
| 12 | unknown | S16N×2 | 22 UI meshes + `obj_dummy` |

**Texture slots:** 0 diffuse (type 15), 1 lightmap `<mesh>_000.d3dtx` (DXT1, type 17), 2 normal map (type 3), 3 environment (type 12), 4 detail, 11 emissive (type 18/15).

**Skinning:** a vertex's bones come from the palette of the triangle set that **indexes** it: bone k = `palettes[set.bonePaletteIndex][blend[k]/3]`.
- **Without a weights stream** (slot 3 absent): one bone per vertex. Set flag 0x1000000 marks single-matrix skinning.
- **With slot 3:** up to 4 bones, weights S16N (take |w|, normalise).
- Positions are model-space bind pose.
- **Invariant across all 3,148 skinned S1 meshes:** each palette set's `[mMinVertIndex, mMaxVertIndex]` equals the span it indexes and is dense; sets with different palettes never overlap; no vertex is bound differently by two sets. The converter still assigns by index and rejects conflicting bindings. [LOCAL, review sweep]

**Alpha modes:** 0 normal, 1 alpha, 2 alpha + test, 3 alpha test, 4 inverse test, 5 add, 6 multiply, 7 inverse multiply, 8 alpha add, 9 alpha subtract, 10 alpha + inverse test. [SRC]

**Pitfalls:**
- **Bounding-box quirk:** the stored max = max(vertex max, 0) per axis. Recompute every box from the vertices.
- **UVs:** use them as stored; **no V flip** for glTF (row 0 of the texture data is v = 0).
- **UV sets are sparse:** 108 S1 meshes have a detail UV (slot 10) but no lightmap UV (slot 9). glTF needs TEXCOORD_n contiguous from 0, so the converter numbers present sets in slot order and records the mapping in mesh `extras.uvSets` (`uv0`/`lightmap`/`detail` → n). [LOCAL: full S1 sweep]
- **Zero tangents:** 13 S1 meshes store (0,0,0) tangents on 48 vertices. The converter substitutes a unit vector perpendicular to the vertex normal, keeps the handedness (w), normalises all other tangents, and records the count in `extras.repairedZeroTangents`. [LOCAL]
- **Palette-less character meshes are empty:** `skM1_jesse_hairHelmetVR`, `skM1_jesse_timArmorMeshes` and the sheep mouth visemes have 0 vertices. [LOCAL]
- **Unmapped slots:** slots with no glTF semantic (6, 12, or blend data when converted without a skeleton) travel as float custom attributes `_SLOT<n>`, so nothing is dropped.
- **Zero normals:** 477 S1 meshes (8,953 vertices) store a (0,0,0) normal, mostly on degenerate triangles left by the authoring tool. glTF needs unit normals; the converter substitutes the area-weighted face normal of the triangles using the vertex (+Y if they're all degenerate) and records the count in `extras.repairedZeroNormals`. [LOCAL]

## D3DMesh, S2 (version 45238eef, mVersion 45; one file 9de722c0 v46) [LOCAL; proven by version CRCs]

**Members**
- String name; i32 version; bool tool props.
- v45: i32 lightmap-UV type, f32 texel area, f32 global scale, i32 texcoord version, u32 width/height.
- v46: f32 global scale, i32 texcoord version, u64 LOD-param CRC.

**Custom part**
1. **Materials** as internal resources: `u32 n × {u64 name; u64 typeCrc(PropertySet); [b]PropertySet}`.
2. u32 tool-data flag.
3. **[b]T3MeshData:**
   - **LODs:** [b]DCArray<T3MeshLOD>, always 1. Each LOD has:
     - [b] default and shadow batches;
     - stream bitset, BoundingBox, Sphere;
     - u32 vertex-state index, primitive count, batch count;
     - f32 pixel size;
     - [b]DCArray<Symbol> bones (the skinning palette).
   - **Textures:** always empty; textures live in the materials.
   - **Materials:** [b]DCArray<{[b]Handle<PropertySet> internal resource; u64 baseName; u64 legacyProp; BoundingBox; Sphere; u32 flags}>.
   - Empty material overrides and local transforms.
   - **Bones:** [b]DCArray<{u64 bone; BoundingBox; Sphere; i32 nVerts}>.
   - Material requirements (3 [b] bitsets) and a [b]u32 vertex-stream bitset.
   - BoundingBox (**exact** in S2); Sphere; i32 endian.
   - Position scale (1,1,1), W-scale 0, offset 0: positions are not quantised.
   - f32 texel area; u64 property key base; u32 vertex count; u32 flags (0x21 = skinned).
   - **Not blocked:**
     - UV transforms: `u32 n × {u32 set; Vector2 scale; Vector2 offset}`.
     - Vertex states: `u32 n × {u32 verticesPerInstance; u32 nIdx; u32 nVtx; u32 nAttr; nAttr × {i32 semantic; i32 format; u32 set; u32 buffer; u32 offset}; buffers × {i32 resourceUsage; i32 format; u32 usage; u32 count; u32 stride}}`.
4. **Async section:** per vertex state, index payloads then vertex payloads (count × stride), ending exactly at end of file.

**T3MeshBatch:**
- BoundingBox; Sphere; u32 usage.
- u32 min/max vertex, base index (0), start index, primitive count, index count.
- [b] texture-index pairs (empty; ends with a u32 that has bit 31 set).
- i32 material index; u32 adjacency start.

**Index buffers:** U16. Buffer 0 (usage 10) is the default batches; buffer 1 (usage 2) is shadows.

**Vertex attributes:**

| Attribute | Format | Notes |
|---|---|---|
| Position | F32×3 | |
| Normal / tangent | SN16×4 (environment) or SN8×4 (skinned) | tangent w = ±1 |
| Blend weights | UN16×4 | still rigid: (1,0,0,0) |
| Blend indices | U8×4 | **direct** index into LOD bones (no ×3) |
| Colour 0/1 | UN8×4 | |
| UV0 | UN16×2 (characters), SN16×2 (blocks) or F32×2 | |
| UV1–3 | F32×2 or SN16×2 | |
| UV4–5 | SN16×2 | probably lightmap/Enlighten; unverified |

**UV dequantisation:** uv = raw/65535 (UN16) or raw/32767 (SN16) × scale + offset of that set's transform. TTL divides by 65536, which fits the data worse.

**Materials** (embedded PropertySets, flags 0x4000000):
- Parents such as `material_character_base.prop`.
- Keys: `Material - Diffuse Texture` / `Normal Map Texture` / `Specular Map Texture` / `Emissive Texture` / `Environment Map`, `Material - Emissive Color/Intensity`, `Enable Glow`, `Light Group Key`, `Enlighten Precompute`, `__T3MaterialData__` (compiled shader data).
- Unused slots point at `color_000.d3dtx` (a 4×4 DXT1 placeholder).
- To get a batch's textures: material index → `Handle<PropertySet>` → internal resource → texture handles.

## T3Texture [LOCAL; SRC TTL T3Texture.h]

**S1** (version 687e7952, mVersion 5), fields in order:
- i32 version.
- [b]u32 sampler state: bits 0–3 wrap U, 4–7 wrap V (0 clamp, 1 wrap, 2 border), bit 8 filtered, 13 gamma, 14–21 mip bias.
- [b]i32 platform (2 = PC); [b]String name; [b]String import name.
- f32 import scale, f32 import specular power; bool tool props.
- u32 mips, width, height.
- i32 surface format, layout, gamma (1 = sRGB, 0 = linear), resource usage, type, normal-map format.
- f32 specular gloss exponent, HDR lightmap scale, toon gradient cutoff.
- i32 alpha mode, colour mode; Vector2 UV offset, UV scale.
- [b] empty toon regions.
- Stream header, not blocked: `i32 nRegions; i32 nAux (0); i32 totalSize; nRegions × {i32 face; i32 mip; i32 mipCount; i32 dataSize; i32 pitch}`.
- The **async section** holds the region payloads in header order. **Mips are stored smallest first.** No PC swizzle; data is linear row-major.

**S2** (version a730ab61, mVersion 9) differs from S1:
- Removed: import specular power, normal-map format.
- Added: u32 depth and u32 array size after height; i32 multisample after gamma; a [b]4-byte swizzle (identity) after type; [b]DCArray<Symbol> array frame names before toon regions.
- Region headers gain a 6th field, slice pitch.

**Surface formats seen:** 0x00 ARGB8 (stored **B,G,R,A**), 0x0A RGBA8 (R,G,B,A), 0x10 A8 (alpha only; 5 UI and alpha-tile masks; D3D9 samples D3DFMT_A8 as (0, 0, 0, a), so convert as **black** + alpha: ui_dialog_mouse, the PC choice buttons, is half-alpha black = dark gray in the game; tile_trackMinecartBlack), 0x11 L8 (luminance, 1 file; grey, opaque), 0x40 DXT1/BC1, 0x42 DXT5/BC3. [LOCAL: all 6,185 S1 textures]

**Row pitch:** an uncompressed region's `pitch` can exceed width × bytes per pixel. `smaa_search_lookup` (L8, 66 × 33) has 68-byte rows, so `dataSize = pitch × height`. Drop the padding per row. [LOCAL]

**Texture types:** 3 normal map, 8 detail, 10 HDR lightmap, 12 environment, 15 standard, 17 scaled HDR lightmap, 18 emissive, 22 normal-gloss, 37 lightmap atlas, 39 flat lightmap atlas.

**Sampling:** sampler 0x11 (wrap, point) for characters and blocks, so keep them **nearest-filtered**; 0x100 (clamp, filtered) for lightmaps.

**Address modes** [EXE 0x67def0; LOCAL]: the sampler apply 0x67def0 sets D3DSAMP_ADDRESSU and ADDRESSV (SetSamplerState, device vtable +0x114) from the sampler state's wrap fields through the table 0xdd3aa8 (0 → D3DTADDRESS_CLAMP). So a texture whose sampler state says clamp clamps at its edges whatever its UVs or its animated Move/Scale keys do. Ep101: 845 of the slice's 1,996 textures clamp. Port: the slice sidecar's `wrapU`/`wrapV` → `TtMaterial.diffuseClampU/V` → the TtMesh diffuse sampler. The GLB's own sampler can't be used, because flutter_scene's fscene document path drops glTF samplers (repeat comes back). Before 2026-10-16 every diffuse map repeated: `ui_peek_arrow` (clamp) with its idle's Move U ≈ 0.35 showed the back ends of a second chevron past the quad's far edge.

**Lightmaps:**
- S1: per mesh `<mesh>_000.d3dtx` (DXT1, type 17, HDR scale e.g. 1.6), via mesh texture slot 1 + UV slot 9. How the HDR scale is applied isn't confirmed.
- S2: per scene `adv_<scene>_lm_atlasNN_{hq,mq,lq}.d3dtx`, DXT5 2D array of 3 slices, type 37/39, linear. Meshes don't reference them; the mapping is in scene data (`MeshSceneLightmapData`, not yet decoded).

## LightProbeData `.probe` (S1) [EXE: research/2026-10-10/sp3e/REPORT-look-re.md §4; LOCAL: `telltale` `LightProbeData`]

- MSV5 header; `[b]String mName` (empty); `i32 mVersion` (1; a legacy member path 0x6ccfb0 exists, not seen); `i32 mTetrahedraCount` T; `i32 mProbeCount` P; then one blob of 72·T + 80·P bytes (serializer 0x6cd4b0), ending the file:
  - T × 72-byte tetrahedra: `f32 M[3][4]` (row-major), `i32 neighbour[4]`, `u16 point[4]`. Inner cells: M's 3×3 is the inverse of `[v0−v3 | v1−v3 | v2−v3]`. Outer cells (`point[3]` = 0xffff cubic, 0xfffe quadratic) are hull prisms extruded along the hull rays. `neighbour[j]` is across the face opposite `point[j]`;
  - P × 12-byte positions (Telltale world), P × 12-byte hull rays (unit outward on hull vertices, else 0);
  - P × 56-byte ProbeSH: `i16 R[9], G[9], B[9]` + 2 pad bytes; value = i16 × 32/32767; coefficient order = the shader's (1, y, z, x, xy, yz, z², xz, x²−y²).
- Sampling (0x6cc200) and the LightEnv SH constants: REPORT-look-re §4; ported in `packages/mcsm_look` (`ProbeSet`).
- **The walk** (0x6cc200, traced 2026-10-15) [EXE]:
  - Start: the render object's cached cell (sample state +0xa0, set to −1 by 0x6ad2d0); out of [0, T) reads as 0 (0x6cc21d).
  - Inner cell, all float32 SSE (0x6cc792..0x6cc82c): `d = p − v3`, `w_r = (M[r][1]·dy + M[r][0]·dx) + M[r][2]·dz`, `w3 = ((1 − w0) − w1) − w2`. The port keeps this order bit for bit; outer cells stay in doubles (REPORT §4).
  - Stop when all four weights are ≥ 0, else step across the face opposite the most negative weight (ties to the later index, 0x6cc858). Stop when that step would go back to the cell just left (0x6cc888), or after T steps (0x6cc89f). After T steps the cell is the one just stepped into and the weights are the last evaluated cell's.
  - No guard for bad cells: no clamp, no renormalisation, no degenerate-cell test. Accumulation adds `max(w_i, 0)·SH_i` (0x6ccaca), 3 points for an outer cell. The final cell goes back to +0xa0 (0x6cce1e), so the next walk's start, and the result where the walk stops early, depend on the object's history.
  - The loader (0x6cd4b0 → 0x6cc180) only points into the raw blob; nothing is post-processed.
- **Ep101's `adv_townFair.probe`** (PC_P_M101, T = 37,139, P = 6,051) has a west hull wall of collinear probes at x = −92.32, y = 1.5 (6040/6044/6050…), so its cells there are slivers. Below y ≈ 0.2 west of x ≈ −30 the ground is outside the probe hull. Walks from there end in a sliver cell with weights up to 1e5..1e7. For example, the books booth's root (−39.77, 0, 15.5) lands in cell 21332 with weights (292628.03, −731573.5, 438945.41, 1.0625) from cell 0 and from ordinary starts (from the sliver region it stops in 21273 instead, weights −26..23). A 2-unit sweep at y = 0 gives 496 / 1,850 such points; at y = 0.75 and at head height (1.54) it gives none. Ep102+'s file (PC_P_M102, T = 14,779) is sane at the booth. [LOCAL: float32 replica + `lightenv_townfair_data_test`]
- **The slice** writes `probes/<scene>.json` (`source`, `version`, `tetrahedra`, `probes`, `blob`, `layout`) and `probes/<scene>.bin` (the raw blob), converter tag 3e.
- **Ep101's treehouse probe** (the episode-mounted file, SP2h order) has T = 39,127 (38,529 inner, 167 cubic, 431 quadratic) and P = 6,288. Another archive's `adv_forestTreehouse.probe` (the one REPORT-look-re sampled) has T = 124,262, P = 20,347; the runtime uses the mounted one. [LOCAL]

## Render Quality [EXE 0x46d0e0–0x46d670, 0x72cf90–0x72d220, 0x66c930, 0x983230; LOCAL Project.lua, project_settings.prop; ORACLE 2026-10-18]
- **Where S1 keeps it:** the prefs key `Render Quality` (int32; Symbol 4344f72eaec1940e), default **7** in `project_settings.prop` (a parent of the prefs). The PC prefs file is `Documents\Telltale Games\<game>\prefs.prop` (`ttcache:prefs.prop`); the oracle VM's holds no Render Quality key, so it runs on the 7. The exe never reads the key itself (no such string in the binary): `Project.lua`, once per process, runs `RenderSetCurQualityLevel(prefs["Render Quality"])` (−1 would take the last of `RenderGetQualityLevels()`), then `RenderAfterEffectsOnOff(q >= 7)` and `RenderSetFXShadowsRenderingQuality(q >= 7 and 2 or 0)`; both of those read their argument and do nothing in the PC exe (0x72d4a0, 0x72d470). [LOCAL; EXE]
- **No menu control in S1.** S1's Graphics menu (`Menu_Options.lua` `Menu_Graphics`) has Texture Quality, FX anti-aliasing, Windowed and Resolution only; no S1 script but Project.lua and the tool-only Tools.lua/Assets.lua touches Render Quality. S2's `Menu_Options.lua` adds a `renderQuality` list toggle (`label_renderQuality`, a `Render Quality` key callback `OnRenderQualityChange`) and its GameOverrides a debug button. Settings go to the prefs file through `Settings_Commit` → `SavePrefs()` (0x743c10 → 0x408260, returns whether it saved). [LOCAL]
- **Lua API:** `RenderGetQualityLevels()` (0x72cf90) → `{1..n}`, n = 9 with caps bit 6 of `[0xdd9060]`, else 6. `RenderSetCurQualityLevel(n)` (0x72d080) → level = ftol(n) < 7 ? 1 : 0 (0x46d120; a change calls 0x66c930). `RenderGetCurQualityLevel()` (0x72d010) → 9 at level 0, else 1. `RenderSetFeatureEnabled(name, on)` (0x72d0d0) clears/sets a feature in the disable mask (+0x8). `RenderSetScale(x)` (0x72d170) → +0x6c clamped to [0.1, 1]. `RenderUseLightsRadiusForDistances`, `RenderSetIphoneEmulation`, `ResetShaderEmulation` do nothing. [EXE]
- **The state** (`[0xdec370]`, built by 0x46d2d0): +0x0 level-0 feature mask, +0x4 level-1 mask, +0x8 disabled features, +0x10 eleven feature Symbols (0 normalmap, 1 shadows, 2 shadowshq, 3 dof, 4 glow, 5 motionblur, 6 brush, 7 lowresalpha, 8 lineardepth, 9 shadowlineardepth, 10 particlelineardepth), +0x68 the level (0x46d100), +0x6c the render scale, +0x70 + 4·platform the allowed levels per platform (PC = platform 2: levels 0 and 1; the start level is the lowest allowed, so 0 before Lua runs). Masks (0x46d220): level 0 = 0xff (+0x100 lineardepth with caps bit 2), level 1 = 0x9f (+0x600 with caps bit 18, +0x40 brush with caps bit 17). A feature is on when its bit is in the current level's mask and not disabled (0x46d570). Oracle (WARP, caps 0x1f3fc0): masks 0xff / 0x6df, so level 1 loses motionblur only, level 0 has no lineardepth. [EXE; ORACLE]
- **Every reader of the level** (0x46d100's 19 callers):
  - **Depth of field:** the constants (0x659c21: level 0 sDofResolutionFraction 1, far 0.5, far radius 4; else 0.5, 1, 2), the far pass pair (0x66e381: effects 62/63 at level 0, 60/61 else) and the targets (0x98456b in the RT table 0x983230, rebuilt on a level change): NewDofNearH / NearV / FarH1x / FarV1x are 1/2 × 1/2 at level 0 and 1/4 × 1/2, 1/4 × 1/4, 1/4 × 1/2, 1/4 × 1/4 at level 1; FarH2x 1/4 × 1/2 → 1/4 × 1/4; FarV2x 1/4 × 1/4 both; NewDepthOfFieldHalf 1/2 both. With the half step on quarter-wide targets the blurs reach as far on screen as at level 0 (2 back-buffer pixels per tap, the far 2× pass ±8 pixels at both levels), at lower resolution. Read from the exe's RT records (0xe1fd14…0xe1fe18) at Render Quality 7 and 6. [EXE; ORACLE]
  - **The post table and back buffer** (0x66c930(level)): level 0 builds the post chain on the RGBM back buffer RT2 (FX_CreateBufferRGBM after the scene), level 1 on RT1 directly (oracle: 0xe04bd4 = 2 / 1); level-1 programs output linear depth in the colour target's alpha and FX_PostColor/DOF prepare skip the RGBM decode. [EXE; ORACLE; LOCAL fxpack]
  - **The frame** (0x482ba0, `[ebp−0x2c3]` = level 0): only level 0 runs the G-buffer pass, the scene Glow pass after it, the deferred shadow occlusion passes (0x680fa0 with the occlusion target) and FX_OcclusionFilter (0x4857f3). Level 1 draws the main passes, then shadows as their own pass over the frame (0x680fa0(…, 0, 0) after Main_PostShadows and again for alpha), a linear-depth pass when particle/shadow linear depth is on, and the Glow pass alone with a clear (0x4859d0–0x4859f7). Brush (feature 6 with the scene's brush keys) adds MESH_BRUSH to the main passes only at level 1 (0x4817a0). [EXE]
  - **Shadow maps:** 1024² at level 0, 512² at level 1 for light types 3, 4 and 9 (0x681a96, 0x681dd6, 0x6812e7; also 0x67f9f0) [EXE]. Projector lights take the level-0 flag too (0x682ee0).
  - **Final anti-aliasing** (0x66c8f0): with the prefs' `FX anti-aliasing` on (`[0xdd3d74]`, default **true** in project_gamewindow.prop, on in the oracle VM) and `FX anti-aliasing Type` 0, level 0 runs SMAA (post entry 0x11), level 1 FXAA (0x12); off, a copy (0x13). [EXE; ORACLE for the prefs values]
  - **Shader programs:** every program is keyed by (effect, features, level) (0x65eb40, 0x46dab0 masks the features per effect and level). The S1 pack has both sets: 41,500 programs; Mesh at level 1 has MESH_BRUSH where level 0 has VAR_SHADOW (shadows come from the separate pass), and the level-1 programs differ for Mesh, Particle (soft depth), FX_PostColor, the glow chain, DirectionalLightShadow(_High), ProjectedTexture*, the outlines and DOF prepare (55/57) — mostly the LDR target, depth in alpha and simpler shadow filtering. Render objects, particles and caches rebuild their programs when the level changes (0x6a9830, 0x6ac8c1, 0x7f2110, 0x99df04). [EXE; LOCAL fxpack census]
  - 0x66e05f and 0x980f44 read the level and drop it.
- **Oracle frames** (2026-10-18, treehouse opening from the debug menu, female Jesse, Render Quality 6 then the restored 7; `data/reference/oracle/renderquality/`): the two levels look alike at 1024×576 at a glance (lighting, fog, glow); per-frame differences were not measured (the shots are not frame-aligned).
- **Port:** `GameSession.renderQuality` (the level) is set by S1's own Project.lua through the bound `RenderSetCurQualityLevel`; the prefs are the user store's `props/prefs.prop.json` (`SavePrefs` and the player's control write it; `--saves=off` and captures keep it in memory). The player's F1 panel has a Render Quality control (the prefs value 1–9; saved, applied at once, as S2's menu does); `--render-quality=<1-9>` pins what Lua passes without touching the prefs. The look applies the DOF switches (constants, far pair, target sizes). **Not modelled at level 1:** the level-1 frame (no G-buffer, shadows as their own pass, 512² maps, no occlusion filter), the level-1 shader programs, and the AA choice (the port has no SMAA; see Anti-aliasing). So level 1 in the port is the level-0 look with level-1 depth of field. [LOCAL]

## Anti-aliasing [EXE strings and prop defaults; LOCAL]

S1 renders its 3D frame deferred on D3D9, without multisampling. Its only anti-aliasing is the FXAA post effect (`ScreenSpaceFX/FullScreenFXAA.fx`, `FX_FXAA`), switched by the scene key "FX anti-aliasing" (`module_scene.prop`: false; true in a few UI key-art scenes such as `ui_keyArt`, `ui_diorama`, `ui_cubeStat`); `project_gamewindow.prop` carries "Fullscreen anti-aliasing quality" 0 and "FX anti-aliasing Type" 0. Port: each scene host's `Scene.antiAliasingMode` is none, or FXAA when the scene's key is on. flutter_scene's default MSAA shaded a partly covered edge pixel at its centre outside the triangle, so a flipbook quad's top edge read the previous frame's bottom row: rows of dashes along `fx_fireBlockFlames`' quad tops at the templeHubNight camp (reported as rain clusters and a grid on the floor). The treehouse D1 capture changes only at geometry edges (10.53 s: 1.2 % of pixels; 40 s: 0.9 %); its events and audio are unchanged.
- **Correction (2026-10-18, Render Quality trace):** the frame's last post entry is chosen by 0x66c8f0 from the **prefs**, not the scene: the prefs key `FX anti-aliasing` (Symbol beed7749f979c4b9, default **true** in project_gamewindow.prop; the Graphics menu's "aa" toggle; setter 0x47f600 → `[0xdd3d74]`) and `FX anti-aliasing Type` (e170e1f058d5223c, default 0; 0x47f610 → `[0xdd3d78]`). On with type 0 at Render Quality level 0 → SMAA (post entry 0x11, effects 26–28 FX_SMAA_EdgeDetect/BlendWeight/Final; `smaa_search_lookup` is in the slice); on otherwise → FXAA (0x12); off → a copy (0x13). The oracle VM runs with `[0xdd3d74]` = 1 and type 0 at level 0, so the shipped PC game draws SMAA by default. The scene key of the same name (setter 0x4935d0) is a different value; what reads it is untraced. The port has no SMAA yet (open). [EXE; ORACLE]

## S1 shading (the "Mesh" effect as GameApp.exe draws it) [EXE: research/2026-10-10/sp3e/REPORT-look-re.md (LRE), research/2026-10-10/sp3e2/REPORT-shadows-specular.md; LOCAL: `mcsm_look` tests and `mcsm_player` pixel tests]

- **Gamma:** "Gamma Correct" is false in `project_render_system.prop`, so no sRGB sampling or writes and no gamma ramp; all shading is in display space and the backbuffer gets `sat(col)`. FX_PostColor is the identity only while the scene selects none of its features (below). [EXE] Our `.fmat` outputs `SRGBToLinear(sat(col))` with linear tone mapping, and the resolve's encode gives back the D3D9 byte (pixel tests within ±1). [LOCAL]
- **Lightmapped** (ps 908/1306): `(lm.rgb·mHDRLightmapScale·lm.a)² + (c5 + ambient + 4 slot lights per vertex)`, times `diffuseTex·diffuseColor`, `+ emissiveTex·alb·2` (texture-instance "Light Intensity Emissive" default 1, ×2), fog, ×2^Exposure. The scene's "HDR lightmaps Enabled/Intensity" is dead. [EXE]
- **Vertex-lit** (programs 12–23): the whole light term per vertex: `[max(SH9(N), sSHMin) if VAR_SH else c5] + Σ wrap·att·colour + ambient (+ vertex colour)`. **Skinned:** the same per pixel. Lights: `diff = sat(N·L̂·1/(1+w) + w/(1+w))`, `att = sat(inv·d + min)²` with (min, inv) = (1 + Min/(Max−Min), −1/(Max−Min)), or (256, −256/Max) when Max − Min ≤ 0.01, or (0, 0) when Max ≤ 0.01. [EXE]
- **Fog:** `f = clamp((viewDepth − near)/max(far − near, 1e-6), 0, 1)·FogColor.a` on planar view depth, applied after lighting and before exposure; "Fog Override settings" swaps in the agent's Fog Mesh Enabled/Near/Far. **Alpha test:** discard when `tex.a·COLOR0.a·vertexAlpha ≤ alphaRef` (agent "Render Sorted Alpha Ref", default 0.5). [EXE]
  - **Fog blocks and Fog Mesh Color** [EXE, traced 2026-10-15]: each view builds a fog constant block (slot 1, 0x65ac08–0x65acd5): colour = the scene's Fog Color when Fog Enabled (scene +0x378, colour +0x37c), else 0; near/far at block +0x30/+0x34 (scene +0x38c/+0x390). The mesh draw builder (0x6abee7–0x6abf38) takes the agent's override (RO +0x415 Fog Override settings, +0x416 Fog Mesh Enabled, +0x428/+0x42c Near/Far; setters 0x69b410–0x69b520) only when its enabled, near or far differs from the scene's; then (bit 0x2, 0x6ac5e6–0x6ac6b6) it copies the view's block and replaces the colour with **Fog Mesh Color** (RO +0x418, setter 0x69b470) and near/far with the mesh's, or zeroes the colour when the mesh's fog is off. So an override with the scene's own enabled/near/far keeps the scene colour, and a skydome's override (mesh fog off) draws unfogged. Ep101: the Nether lava grounds fog toward (0.69, 0.05, 0) over 10–150 (scene: (0.25, 0, 0) over 100–220), forestStage's clouds toward (0.84, 0.79, 1). The draw sets VAR_FOG (+0x70 |= 0x40) only when fog is on and the object reaches the fog's near plane (0x6ac550–0x6ac56f). Port: `materialParams` (pack.dart), `AgentLook.fogMeshColor`.
- **Light selection per object × light group** (0x6b8ee0 → 0x688350 → 0x980f10/0x9f3070): only point lights take the 4 slots (key lights first, then weight `att̄·((SpecI+1)/2 + B + w)`; the previous slot 0 ×10; the 4th slot fades as the 5th catches up; slots 1..3 by the light agent's name Symbol — `mcsm_look` sorts by name as a stand-in [LOCAL]); the rest, the faded remainders and directional lights fold into L2 SH with constants 4/17, 12/17, 60/17, 5/17, 15/17; the nearest local ambient and the scene ambient add to the DC term; a lightmapped object packs zero colour for lights without "Dynamic on LightMap" (they still take slots). Groups: a material's group is `Render Lighting Groups[diffuse texture]`, else the agent's most frequent group (ties to the lowest Symbol), else "default". [EXE; LOCAL tests]
  - **The object's C and r** (traced 2026-10-17) [EXE]: each render object keeps one 0xd0-byte state per light group (render object +0x2c4 count, +0x2cc array; built at 0x6a5380–0x6a56c6). Its sphere (state +0x98 centre, +0xa4 radius) is recomputed by 0x69d9c0: zeroed, then each material entry (render object +0x1f4 count, +0x1fc array, stride 0x100; the entry's own sphere at +0x40 is its batches' mBoundingSpheres merged by 0x69b0c0) is merged in order by 0x999ff0 (0x69bf00). 0x999ff0 is a sphere union: an empty sphere (r = 0) takes the other; one that holds the other (r·1.0001 ≥ d + r') keeps itself; else c += d̂·(r' + d − r)/2, r = (r + d + r')/2. 0x688350 places the centre by the agent's transform (0x675a00 + translation) and scales the radius only by 1.0, or 1.1 when render object +0x324 is set. So lightmapped and vertex-lit sets of one group share one sphere. The port (`mcsm_look` `mergeSphere`, `LookBinding._bound`) merges the group's sets in set order, lightmapped or not; until 2026-10-17 it used the mean of the set centres and the largest reach, per lightmapped split. For a mesh with one far set that sphere is far too big: `adv_townFairDestroyed_meshesJ` (the town's streets, bridge and the grass hills out to x = −887) got (−175, 3.6, 48), r 742 instead of (−441, −0.7, 161), r 454, which put `light_char_witherstorm_colorsuck` (type 8 Local Ambient Falloff, Intensity −2, Min 16, Max 32, on the Wither's root) inside it at att̄ 0.5: DC −1, the streets and bridge black and the hills a flat fog-blue band (run 20261017-103705 dumps 1 and 2; run 20261015-185315 dumps 15/16). With the exe's sphere the light is out of reach (att̄ 0). [LOCAL] **The 1.1 factor** (traced and checked 2026-10-18): 0x6acb9c reads byte +0x324 of the object 0x6aa970 works on (edi = the render object + 0x10, so render object +0x334), which 0x69c080 sets when any of its meshes' entries (stride 0x19c) has +0x197 set, and 0x6a0ce4 copies that from D3DMesh flags bit 23 (0x800000: 0x02b40001 skinned, 0x02340001 static). So an agent with a skinned mesh lights with its group spheres' radius × 1.1f (0xc4b194), others × 1.0. [EXE; ORACLE: breakpoint at 0x6acb9c in TownFair, 35 of the first 60 spheres had the byte set, 25 clear, and +0x31c..+0x330 of that base are not the box floats of [ebp−0x100] = render object] Port (fix-llook): `_GroupBound.deformable` when any of the agent's sets is skinned. [LOCAL]
  - Real-time check (2026-10-15, the player's frame recorder; HEAD fec2837, the user's Wilderness route 20261014-231701). The shots were the firstHit cutscene ("I've got you", 44.8–46.8 s) at 1280×720 and 1800×1039, combat at 43.5–46.8 and 46.5–48.5 s, and the treehouse at 38–41 s. [LOCAL]
    - Every character object keeps one slot set on every frame: `lightrig_light_char_shared_key` at fade 1, no slot changes.
    - Within a shot, the characters' SH moves by at most 0.0063 per frame (Wilderness; Zombie01's teleport at 45.976 s) and 0.029 (treehouse, Olivia). The exceptions are the cuts, where the composer moves the rig (key x 185.49 → 193.54 during the RenderDelay hold), and the chore-keyed fire and torch dimmers (`light_CHAR_TreeFire`, `light_CHAR_Torch*`), which re-solve every frame, so the solve is never reused in the Wilderness.
    - Every object's constants equal its materials' parameters at tick and at paint. No material is shared between objects.
    - So no per-frame lighting-input flip was found. The image of the zombie's shirt and arm changes at most 3.4 levels per frame in the cutscene, with motion only, at both sizes and on the pre-occlusion-filter shadows (73ce95d) too. The user's lit/dark/lit frames were not reproduced.
- **LightEnv:** the probe SH at the "Render LightEnv Node" bone (default `head`), re-sampled past √0.001 of motion, `C_k = (L + Sat·(s − L))·Tint·I` straight into c5..c13 (see LightProbeData above). [EXE; LOCAL: matches probe.py]
  - **Sample point** (0x6a8570, traced 2026-10-15) [EXE]: the agent node's object data is searched for its SkeletonInstance (type 0x4e9860). 0x690710 then compares each joint's Symbol (joint +0x70, stride 0xe0), then the instance's extra node list (+0x2c, next +0xe4), with the key's Symbol (render object +0x3e8). The node is joint +0x60. With no skeleton or no such joint, the agent's own node is used. The choice is cached at +0x3f0 and never looked up again. The point is the node's global translation (+0x4c).
  - Slice rigs name joints by Symbol when the converter has no string (`65d5ebe568bb61ab` = `head`). Until 2026-10-15 the binding matched by string only, so every character sampled at its root (y = 0). In TownFair that sent Jesse and the crowd into the sliver cells above and turned them solid white, flickering as the walk's start changed. `isLightEnvNode` now matches the name or the Symbol, within the agent's own rig. [LOCAL]
  - **One sample per render object** (the agent), taken before its light groups (0x6acac0 → 0x6a8570), and gated by scene +0x329 (LightEnv Enabled) and the agent's Render LightEnv Enable. The cell cache, point and SH are at +0x3c0 / +0x3f4. Every group and set of the agent shares them, lightmapped sets included. [EXE]
  - **Lightmapped sets get no LightEnv.** 0x69d2d0 fills a light group's two BufferLights. The lightmapped one (+0x14; fill struct +0x88 = 1 at 0x69d47e, which gates lights by Dynamic on LightMap, light +0xa1) keeps the SH pointer at 0 (0x69d39e). Only the other one (+0x10) gets the render object's sample (+0x3c0 at 0x69d505), when the gate byte is set. So lightmapped props ignore LightEnv even with Render LightEnv Enable (the TownFair booths: Enable, Intensity 1.3). Before 2026-10-15 the port added it to them, which turned `obj_boothTownFairBooks` white. [EXE]
  - The lightmapped fill's struct +0x6c..+0x84 gets other scene keys (+0x334..+0x344 × agent +0x404, gated by scene +0x328 and the handle at +0x32c, and 6.0): probably the LightEnv reflection. [INFERRED; untraced]
- **Light composer** (Lua: CameraCutDetector.lua, LightComposerCommon.lua, LightComposerCamera.lua): on a camera switch `RenderDelay(4)` holds 4 frames unrendered (max-extended). Then, on a cut whose speed is ≥ the rig's `Cam Cut Detection Velocity` (150 u/s), `UpdateRig` restores the rig's pre-adjust rotation if the rig still has the rotation it last gave it (`VectorCompare` on `AgentGetRot`'s Euler angles), moves the rig to the camera, and compares the XZ forwards: `angle = acos(|c·r|)`, `T` = the key clamp (facing the key, `c·r ≥ 0`) or the fill clamp. **It turns the rig only when `angle ≤ T`** (bytecode pc 103 `LT 0 T angle` then `RETURN`: it returns when `T < angle`), by `T − angle` degrees about the rig's local Y (`AgentIncYRot`, 0x77de90: `q ⊗ axis`), sign from `cross(c, r).y` and the facing, then the two 0.0012345° nudges. Within one camera a cut is ≥ 25 u/s or a forward turn > (fov + lastFov)/2. Clamps: rig props (camLightComposer_rig.prop: key 60, fill 80, 150 u/s), instances override them (treehouse key 110; townFair key 120; townFairDestroyed key 122, fill 44). Observed in D1: holds at 0.03, 12.83, 18.05, 25.10, 28.87 s. [EXE bytecode; LOCAL]
  - The rig is an ordinary agent, so chores move it too, and the composer's restore then fails and keeps the chore's rotation as the new base. TownFair's `use_boothSlime_2` keys `lightrig_rig`'s absoluteNode (rotation (−0.690, 0.556, 0.340, 0.315)); after the player uses the slime booth every later townFair cut turns the rig from that rotation. TownFair's authored rig is tilted (its local Z points almost straight up) and its key and fill sit at local (15, −10.3, 14.4) and (15, −35.3, −385.6), not the template's (0, 25, 200) and (0, 0, −200), so the XZ test there is ill-conditioned and the result depends strongly on that history. [LOCAL: data, mcsm_game trace]
  - Port: mcsm_game runs these scripts (the shipped bytecode) and the scene binding writes `lightrig_rig`'s transform to its node like any agent's; the look reads the light nodes. Until 2026-10-16 the look also ran its own Dart copy of the composer (from research/2026-10-10/sp3e/composer/composer_ref.py, REPORT-look-re §5) that overwrote the game's rig every frame. That copy turned the rig when `angle > T` (the comparison inverted) and never saw chores or the restore history. In TownFair after the slime booth it left the key 16 units above and behind the camera's subjects: Sigge at "My poultry!" (run 20261015-185315, 254.7–257 s) and Ivy were lit from behind (beard 93/51/1, shirt 1/20/41 against the footage's 141/78/2 and 0/34/82, ep101-gamezard-3028-3058s at 24 s); with the game's rig they are 142/80/2 and 3/39/81. In the treehouse D1 the Pig at 51 s (Reuben, "Okay. I'm not saying…") was over-lit by the key (snout 232/149/103; footage at 316 s 151/90/67; now 166/97/76); the 10.53 s frame is unchanged. [LOCAL; footage]
- **Frames:** a light's buffer position for types 0/3/9 is `rot·(0,0,1)·1000`; for the shadow path `rot·(0,0,1)` is the light's travel direction (the shadow camera's eye is upstream of the caster). [EXE; research/2026-10-11/sp3g/REPORT-pig-shadow.txt §1.1]
- **Specular** (VAR_SPECULAR_LIGHT; S2 §2) [EXE; LOCAL pixel test]: per slot `sat(sat(R·L̂)·A + B)²·att`, R = 2(N·V)N − V, × the light's `final × fade × Light Intensity Specular`, × `sat(specColour·0.765625 − 0.015625)` × `mfReflectivity × Render Specular Intensity`, added after the albedo multiply; A/B are the minimax fit of `x^(mSpecularPower/4)` (P 20 → 1.136544, −0.136544); the variant needs a slot light with specular intensity and a non-black, non-zero material term, and then lights per pixel.
- **Shadows** (type 3 "Directional shadows"; S2 §1, sp3e3) [EXE; LOCAL pixel and integration tests]:
  - one 1024² orthographic map per Cast-Shadow agent that passes the cast-group test, fitted to the caster's box: skinned agents — every bone-palette sphere with vertices (hidden meshes included) through its bone's agent-root skinning matrix; rigid — the stored D3DMesh mBoundingBox; corners through the agent transform with its render scale (Render Axis × Global Scale, which also scales the agent's meshes in the main pass: world = T + R·(scale ⊙ c), 0x674320 [SRC sp3e3 Q1]); eye = C − dir·0.7·|c0 − c7| (the local XY diagonal); the light-view box padded by half a texel and snapped to texels of N = 1022; the map holds only that caster's own sets (below);
  - **each map holds only its own caster** [EXE; traced 2026-10-16]: render objects submit their draws per frame through vtable slot 2 (0x6aa970, vtable 0xc4b768), called by 0x481810 for every render-list entry (stride 0x18) with `&entry+0x10`, the entry's own list of passes (a chunked list, 4 per chunk, appended by 0x4865e0). 0x6aa970 walks that list (0x6ac118..0x6ac83b), keeps each pass (frustum test only when the object's +0x335 and the pass's +0x48 are set), and 0x6a4540 → 0x6a1ba0 adds each triangle set to every kept pass; a set goes into a pass's caster step (step type 10, pass mask +0x5c bit 10) when the object has Cast Shadow (+0x40a) and the set has CastShadows (mFlags 0x100) (0x6a3cfa..0x6a3d8a). Main views are appended to every entry their camera does not cull (0x481860 → 0x5f9d90). A type-3 light's per-caster map (0x681a00: "ShadowMap %s" pass from 0x680e10 → 0x65a950, step type 10 at 0x680f52, pass +0x48 = 0) is appended **only to the caster's own entry** (0x681c47..0x681c62: `0x4865e0(casterEntry+0x10)` ← the map's pass). So no other object, characters inside a large static caster's box included, is drawn into a caster's map, and there is no per-map culling of the caster's own sets (only the clip volume). The sp3e3 Q2 inference ("every Cast-Shadow object inside the caster's box") was wrong. Type 9 (0x6819a0 → 0x681250) and type 4 (0x681d40) append their passes at 0x6818ed and 0x682013 (untraced which entries). Every Ep101 TtMesh set has mFlags 0x100, so the per-set gate is not modelled yet.
    - Port (`TtShadows`, 2026-10-16): each caster's map draws only its own visible items. Before, every visible caster was drawn into every map: `obj_templeHubNight_treeHutA` (Cast Shadow, box 13 × 14 × 12 m, ~2 cm per texel) drew Lukas into its map, and its coarse self-shadow against Light Shadow Bias 0.05 put stable bands on his cheek (run 20261015-185315 dump 55). [LOCAL]
  - the caster list comes from the frame's render list (0x680450): an entry is taken if Cast Shadow is set (+0x40a, 0x680492), the visible flag is set (+0x3c & 0x10000, 0x68049b) and it passes the cast-group test (0x6a7100); there is no caster cap. That the flag is the agent's visibility and the list is camera-culled is INFERRED.
    - Port (`TtShadows`): a caster is its visible render items (`Runtime: Visible` hides drawables, not nodes), and with the camera's view-projection, casters wholly out of view are skipped (real time and `--capture` alike). The atlas still caps at 3×3 maps; the Wilderness combat has at most 4 casters in view (Jesse, Zombie01–03; sampled 10–120 s), so the cap is not reached there. Without the camera cull it saw 20 (pigs, creepers and the dragon off in the distance). [LOCAL]
    - Hidden agents (Petra, Reuben, a spider) took slots and self-shadowed Jesse and the zombies, flickering with their idles' boxes.
    - Toon-outline hulls (the converter's primitive for effect 11) cast nothing: the caster pass draws the triangle set itself. Drawn into the maps, a hull's vertex hook (built for the render camera) pushed it off the mesh, and the targeted (outlined) zombie took a dark band along its arm and body that popped as the target changed. [LOCAL: Wilderness combat 40 s]
    - The slope-scaled bias (below) halves the raw speckle where the light's Shadow Bias is small (the Wilderness's 0.015). What remains of it on slanted faces (Jesse's sleeve; the light is 28° above the horizon), where the PCF reach (the bilinear 2×2 plus the 1-texel sampling shift) spans about 2.5 texels against the bias, is per-pixel noise from the random_lookup rotation. The exe never shows it: FX_OcclusionFilter blurs it away (below). An earlier note here called the speckle "in the shipped game too"; that was wrong — the footage of the same combat (ep101-gamezard-1580-1630s t = 38–42 s, "Get back" / "I've got you": the zombie's shirt and Jesse's sleeves) shows smooth self-shadows with soft edges and no grain. [EXE, footage]
  - the map holds the faces the material's culling keeps as seen from the light camera — the light-facing faces (first depth): the shadow camera is a right-handed look-at + OrthoOffCenterRH like every camera (0x674820, 0x672880), and the SceneShadowMap state mask 0x20003f leaves CULLMODE and its invert to the material (0x6a32ae; the invert is never set). Caster pass: SLOPESCALEDEPTHBIAS +1.0, DEPTHBIAS 0 (0x987e1f): D3D9 writes `z + 1.0·max(|∂z/∂x|, |∂z/∂y|)` per map pixel. Port: TtMesh's shadow depth surface is replaced by `shaders/tt_shadow_caster.frag` (`loadTtMaterial`). It writes `min(gl_FragCoord.z + max(|dFdx z|, |dFdy z|), 1)` into the r32Float atlas. A triangle's depth is linear, so the quad derivatives give its exact slope, and it keeps TtMesh's alpha test. The one difference: the pass depth-tests the unbiased z, while D3D9 tests the biased one. That matters only where two casters are within one slope term of each other (INFERRED negligible). Opaque casters with other materials, if there are any, still draw flutter_scene's unbiased depth. In the treehouse (bias 0.15) it changes 45 pixels at D1 40 s (all lighter, at most 22 levels) and none at 10.53 s. In flutter_scene the light NDC is `fit.viewProj · F` with no x mirror; a mirror keeps the light-away faces and, with the 0.15 bias, leaves a lit strip under contacts (Reuben's head). [EXE; LOCAL; footage 312.6 s]
  - drawn by a [1, 1023) viewport (the gutter keeps the clear depth) and sampled without the intended 1-texel offset (an integer-division bug): a 1-texel shift; bias = Light Shadow Bias world units (treehouse 0.15);
  - occlusion (effect 48 DirectionalLightShadow_High, program 41425 = VAR_PCF_SAMPLE, ps 5610) is computed per screen pixel, not in the receiver: the apply passes write RT10 "Occlusion" (RGBA8, full size; usage 1 at 0x9836e3, record 0xe1f978): rg = the linear depth (view depth / far) packed as x = frc(d) − frc(255d)/255, y = frc(255d) (read back as x + y/255), b = the view-space normal's x (UNORM8, so negatives store 0), a = occ, where occ = 4 taps rotated by `random_lookup.d3dtx` (screen × 20/size), kernel kᵢ = (−sin(iπ/2), cos(iπ/2))·0.375(i+1)/1024, each a bilinear 2×2 hardware compare (D24X8 with a linear sampler); × `sat(N·L + doublesided)` × Light Intensity; MAX over casters (BLENDOPALPHA MAX). [EXE]
  - **FX_OcclusionFilter** (effect 33, "ScreenSpaceFX/FullScreenOcclusionFilter.fx"; post pass 22, RT10 → RT10 in place, added right after the apply passes at 0x4857f3; the post table built by 0x66c930): two passes, ps 5556 horizontal then ps 5557 vertical (pass 1 reads pass 0's output, as every multi-pass post effect, 0x66de05). Per pixel: step = min(sBackbufferParams = 1 pixel, sCameraFilterSize / d) with d = sLinearDepthMap and sCameraFilterSize = 1/(800 · sCameraParams · far) (BufferCamera floats 38/39, 0x67c11f..0x67c142; sCameraParams.xy = 2·tan(fov/2) = 2/P00, 2/P11; far 600) — one pixel, or 1/800 world unit where that is smaller; taps at ±3 and ±6 steps (LINEAR, CLAMP); wᵢ = max(1 − 2|n.x − nᵢ.x| − 8000|d − dᵢ|, 0) (dᵢ the tap's packed depth); a = (a + Σ wᵢ·aᵢ)/(1 + Σ wᵢ), rgb kept. It removes the rotation noise and softens shadow edges over ~6 px while keeping depth and normal edges. With VAR_SHARP_SHADOWS ("FX Sharp Shadows Enabled", ps 5558/5559) the taps are at ±1, ±2 steps; that key is false in every Ep101 scene. [EXE shader bytecode, 0x485700–0x485809]
  - receivers (Receive Shadows and the light in the material's group) read RT10.a at their own pixel (program 22, ps 19: texld at (vPos + 0.5)·sBackbufferParams) and apply `lerp(ShadowColor, col, 1 − occ·ReceiveShadowIntensity)` before fog (lightmapped receivers too). [EXE]
  - The per-caster fit is refitted every frame from the animated bounds and 0x987f80 snaps to texels of the frame's own extent ((max − min)/N after the half-texel pad), so the snap doesn't stabilise the map between frames; the filter is what keeps the result steady. [EXE 0x987f80]
    - Real-time check (2026-10-15, a mirror build dumping consecutive presented frames and the occlusion buffer): with the game state frozen, 12 consecutive real-time frames are bit-identical (also with flutter_scene pacing forced to 1 frame in flight), so there is no GPU race in the maps, the info ring or the occlusion targets; each paint follows exactly one tick and draws the maps, the occlusion pass and the scene with the same camera and transforms; the caster order, the light's direction/intensity/bias and the occlusion buffer's registration with the presented frame were stable per frame. Self-shadow on a face can still toggle from frame to frame while the caster moves (Jesse's face under his hair at the Wilderness light's 28° elevation and 0.015 bias: occlusion 2 → 8 → 11 → 2 levels on consecutive frames); holding every caster's fit fixed removes it, holding only the texel size and a world-anchored grid does not, so it follows the caster's own motion (INFERRED: the exe does the same). Only `obj_grassTallA`'s skin was drawn by the occlusion pass before its joints uploaded (fixed below). [LOCAL]
  - Port (`TtShadows`): after the maps, an occlusion pass draws every opaque TtMesh item from the render camera (flutter_scene's shadow encoder with the camera in place of the light; TtMesh's shadow depth surface swapped for `shaders/tt_shadow_occlusion.frag` for that pass) into an RGBA32F buffer holding the RGBA8 values (r = the unpacked depth, the filter's centre depth; g = the packed one; b = n.x; a = occ), then `shaders/tt_shadow_filter.frag` twice (H into a second RGBA32F target, V into the RGBA8 buffer the receivers read; manual LINEAR taps). The render camera (screen right, planar depth row, 1/far) rides in tt_shadow_info row 15 (`ScreenCamera.fromViewProjection`). `tt_mesh.fmat` and the outline materials read `tt_occlusion` at their pixel; `mcsm_look`'s `occlusion_filter.dart` is the CPU reference. Not drawn in the occlusion pass: outline hulls (the exe's G-buffer has them, effect 12) and opaque non-TtMesh materials. Wilderness combat (route at 40.00–40.15 s and the "Get back" cutscene at 5 s, 1280×720): isolated-pixel speckle of the occlusion (|occ − median3×3| > 4 levels) 0.20 % → 0.11 % and 1.65 % → 0.25 % of the crop; the treehouse at 10.53 s is unchanged, at 40 s 604 pixels change by > 8 levels (max 66, softer arm-shadow edges on Olivia). CPU: the shadow pass 1.5 → 3.1 ms per frame (combat, real time). [LOCAL]
  - Port consistency rules (`TtShadows`, 2026-10-15) [LOCAL; flutter_scene 0.24.3 source; `look_shadow_pass_test`]:
    - Every pass of a frame sees that frame's pose. Originally, `render` uploaded every skin the tick posed (`RenderScene.flushJointUploads`) before the maps and the occlusion pass: flutter_scene uploads joints only once `Scene.render` commits to the frame, so skinned non-casters (the Wilderness `obj_grassTallA_*`) were drawn by the occlusion pass from a ring slot whose upload came after the submit. Since 2026-10-15 (vendored flutter_scene P4), each skin's matrices are computed and uploaded when a pass first binds it (`RenderItem.flushJoints`), before that pass is submitted, and skins no pass draws cost nothing.
    - Inputs since 2026-10-15 (perf plan D): the caster and occlusion surfaces take a 6-member `TtDepthParams` block, gathered per draw from the material's block, and only the samplers they read. TtShadows binds them (`ShadowEncoder.surfaceBinder`). The atlas, `tt_shadow_info` and `random_lookup` are no longer TtMesh samplers. A non-receiver's occlusion draw binds the placeholders the material bound before, so its `tt_shadow_info` reads black and its r (depth) is 0: HEAD behaviour, kept. Whether the exe's G-buffer depth differs there is untraced. The maps, the occlusion pass and the glow mask draw TtMesh through the geometry's engine vertex shader: the same position body, and TtMesh's `Vertex()` only lights. Captures are byte-identical.
    - A texture-hidden set (`MeshPrimitive.visible` false) neither casts nor writes occlusion. flutter_scene's shadow encoder tests only the node's visibility (`shadowCasterAccepted`), not `RenderItem.primitiveVisible`. The mesh pass skips such a set [0x6a1ed4]; the exe's caster pass for it is untraced (INFERRED the same). No drawn caster had a hidden set in the Wilderness combat checked.
    - Without the frame's occlusion buffer (no render camera, size or shaders), receivers get `shadow.x` = 0 casters. `_push(casters: 0)` used to write the count.
    - Casters' items, skins and palette bones are re-collected whenever the render layer's `structureRevision` changes (a mount or unmount: props attached, meshes swapped, agents created). They were frozen at the first render, so removed items still cast and new ones didn't.
    - A frame flutter_scene re-presents (GPU pacing: `maxGpuFramesInFlight` frames still running) runs no maps. The player's painter asks `sceneHoldsFrame` first: the same test as `renderViews`' `holdFrame` (the display-frame key, `priorFramesInFlight`, a previous image of this size). It is exact within one paint, because completions arrive through the event loop. The maps on held frames were wasted, and they advanced the casters' joint rings and the info ring under frames still in flight. Their submissions were also counted as frames in flight, so pacing fed itself: with 1 frame in flight, Wilderness 46–58 s at 1280×720, d9fe7ba, 93–97 % of paints were held (3–7 drawn frames in 2 s); with the fix 49–51 % (about 50). At the player's default of 2, no paint was held in these runs. RenderDelay holds don't paint at all, so they ran no maps already.
    - Real time before/after (d9fe7ba vs the fix, frame recorder plus a mirror-only dump of the occlusion buffer each paint, 1280×720, Wilderness route 20261014-231701 at 47–49, 52–54 and 57–59 s, two runs each). Occlusion "blink" is the share of pixels whose occlusion jumps by more than 24 levels and comes back on the next drawn frame. Before → after: 0.008 → 0.007 %, 0.54 → 0.53 % (fast swings and hit flashes) and 0.062 → 0.057 %. The pixels changing by more than 24 levels per frame (0.11, 2.6 and 0.57 %) were unchanged. No ring hazard was detected (a slot rewritten while a drawn frame that read it was still running) in any run, before or after. In these windows the five bugs weren't the visible flicker. What remains in the slow windows is one-pixel shadow-edge jitter from the per-frame refit, and nearest-texel shimmer on the moving sword. [LOCAL]
  - View culling of skinned agents (perf, 2026-10-15) [LOCAL; `AgentBounds`, `SkinnedMeshBounds`]:
    - flutter_scene draws every skinned item in every pass (`unculledSkinned`: it can't bound a posed mesh). The exe bounds a skinned agent per frame by its palette spheres (0x6a8910 → 0x69dac0, sp3e3 Q1); that the same box culls its views is INFERRED. The port culls by its own exact box instead, so culling changes no pixel: each skinned mesh's per-joint box of `inverseBind · v` over the vertices the joint skins with a weight > 0 (read from the GLB at load), placed per frame by the joints' world transforms, plus a margin. A linear-blend vertex (weights sum to 1, checked) lies in the hull of those placed boxes, joint scales included.
    - The palette spheres can't be used for that: in the ep101 rigs (`skM1_*`), 238 of 95,261 dominant-bone vertices lie outside their bone's sphere (by up to 0.073) and 2,272 of 5,355 minor-weight ones (up to 0.29). Positions, palette centres and inverse binds in the GLB share a frame; flutter_scene's importer bakes the GLB into its native frame (`GltfCoordinatePolicy.bakeNative`: positions z-negated, matrices F·M·F), so a runtime joint box is the read one with z negated. [LOCAL]
    - An agent wholly outside a pass's frustum by that box is skipped: in each shadow map (its tile's light frustum, near and far included; TownFair 1,854 → 199 map draws), the occlusion pass and the glow mask (camera frustum), and the colour pass (its items' render layers are 0 between `LookBinding.beforeRender` and `afterRender`). `--cull=off` turns it off; `--cull=ab` captures each frame both ways from one state (TownFair route 88–122 s and the treehouse 10.53/40 s: identical).
  - Capture nondeterminism (HEAD and after alike) [LOCAL; cause INFERRED]: repeated `--capture` runs of one build differ by a few pixels (treehouse 40 s: two variants, 3 pixels ±1; TownFair route 107.9–122 s: 2–3 variants per frame, up to ~16 pixels). flutter_scene sorts the shadow-encoder and colour-pass draws by `identityHashCode` of material and geometry, which differs per run, so draws at equal depth (coplanar sets, the caster and occlusion passes' ties) land in a different order. In-process comparisons (`--cull=ab`) are exact. **Fixed 2026-10-15** [LOCAL]: the vendored flutter_scene keys those sorts by first-use order (`third_party/flutter_scene/PATCHES.md` P1). Repeated captures are now byte-identical (TownFair route ×3, treehouse D1 ×3), and every frame is one of HEAD's variants. The exe's order among equal-depth surfaces is untraced.
- **Glow** [EXE, footage; `research/2026-10-11/sp3g/REPORT-glow.txt`]: on PC HQ the chain runs every frame the scene has `After Effects Enabled` (treehouse: true); `FX Bloom Intensity` 0 doesn't turn it off. Mask: the G-buffer writes alpha 0, then the glow meshes write g = mGlowIntensity × vertex alpha with MAX over LESSEQUAL depth (alpha only). CreateBufferRGBM T2 = E(√C·0.25) (E: a = ⌈255·sat(max(v, 1e-6))⌉/255, (v/a, a) in RGBA8; D(t) = (rgb·a·4)²), GlowPrepare L1 = E(c·m·0.5) at W/2 with m = max(sat(lum − FX Bloom Threshold)·FX Bloom Intensity, G), three separable 5-tap blurs of the raw RGBM channels (1/16, 1/4, 3/8 at ±1.5/±3.5 destination texels, RGBA16F) at W/4, W/8, W/16, then out = sat(D(q8(E(√(D(T2) + Σ 2·Lk.rgb·Lk.a)·0.25)))) in display space before PostColor and AA. Emissive-mapped materials glow too: SceneGlow's emissive variants (ps 3949–3951, dp3 swizzles `.xxxx`/`.yyyy`) write g = mGlowIntensity × vertex alpha + emissive.r · sMaterialEmissiveIntensity/2 (vertex alpha scales only the constant), × ⌈sat(diffuse.a − 0.5)⌉ for alpha test or × diffuse.a for variable alpha [EXE shader bytecode]; that the Glow pass (0x4824b0 → 0x4820e0) submits glow-0 emissive materials is INFERRED from the variants and the footage (the treehouse torch heads, `obj_torchA_glows`, glow white with a warm halo). The only constant-glow material is the sun (0.25); no D1 camera sees it (the cutscene camera's frustum holds it at 60.7–62.6 s and from 65.1 s, behind the treehouse wall). Ours (`TtGlow`, afterToneMapping) matches the numpy reference within ~1 level of the halo profile on a sun view; the footage halo (t = 376.5) is ~1.5–2× narrower and weaker than the chain at 1080p (capture resolution, INFERRED).
- **Projector lights: types 5 "Gobo Shadows" and 6 "Gobo Color"** [EXE; traced 2026-10-16, `GameApp.exe` 0x682e90–0x683e5c, shaders from the S1 t3fxpack]:
  - Names (enum strings 0x841fb0–0x84203c): 0 Directional, 1 Point Light, 2 Local Ambient Light, 3 Directional shadows, 4 Point shadows, 5 Gobo Shadows, 6 Gobo Color, 7 Point Light Simple, 8 Local Ambient Falloff, 9 Directional scene shadows, 10 Lightmap Specular. The light gather (0x6b8ee0) skips 5 and 6; IsShadowLight (0x6bc5e0) counts them with 3, 4, 9.
  - Keys (light object, setters 0x6bc430–0x6bc520, 0x6bcdc0/0x6bcdf0, 0x6bfdc0): `Light Spot Inner Radius` +0x60 (not read by either pass), `Light Spot Outer Radius` +0x64, `Light Spot Alpha` +0x68, `Light Spot Texture` +0x6c, `Light Spot Alpha Mode` +0x70 (a BlendMode), `Light Spot Texture Translate/Scale/Shear/Shear Origin/Rotate/Rotate Origin` +0x74..+0x9c. module_light.prop defaults: Outer 0.9, Alpha 1, Alpha Mode 1, Scale (1, 1), origins (1, 1).
  - The shadow-light dispatch 0x682e90 walks the scene's light list (appended in creation order, 0x4953f0) and, for each light that is on, jumps by type (table 0x68308c): 5 → 0x682100, 6 → 0x682760. Both first load `Light Spot Texture` (0x6843f0, 0x40de10) and **build nothing when it doesn't load** (0x682194, 0x6827f1).
  - **Every Ep101 Gobo Color light projects nothing**: light_spotlightSpot and light_spotlightWitherA (townFairHall), light_spotlightWitherA/B/C (townFairDestroyed, wildernessTile) and light_diorama_episode5WitherConeA/B (ui_diorama) all name texture handle 9b0f546faa71e7ad, which no file of the S1 install hashes to (the catalog's 194,290 names; the slice lists it under `unresolved`), and no chore keys another. The wither and spotlight beams light the scene only through their ordinary lights (light_spotlightConeWither, light_spotlightCone, light_CHAR_spotlight) and the cone meshes. [EXE, LOCAL]
  - Projection (both types): the light's view (0x6800e0: the inverse of its world rotation and position; it looks along its local +Z) × PerspectiveFovRH(fovY = Outer Radius × π/180, aspect 1, near 1, far 300) (0x672740). Clip w = −z is negative in front of the light. The pixel's position comes from the G-buffer's linear depth (VS 5608 rays, PS adds row 3). Inside iff x − w, y − w, −x − w, −y − w are all ≥ 0 (a square frustum, no near/far test); uv = ((x, y)/w, 1)·T, sampled with texldp. T (sShadowTextureMatrix0/1 = m00, m01, m10, m11, m30, m31) comes from 0x67c620: scale, shear about Shear Origin, rotate about Rotate Origin (a quaternion about +Z; the sense is INFERRED), + Translate, then u = x/2 + 1/2, v = y/2 + 1/2 (no flip).
  - Passes: an "Apply Deferred Light" pass per light with the shadow passes' state (0x680be0: stencil NOTEQUAL 0 under mask 0x80, so only that light's receivers, i.e. Receive Shadows and the light in the material's light group; cull none; z LESSEQUAL), tiled over its receivers' screen bounds (0x680890).
  - Type 5 (effect 49 ProjectedTextureShadow, ps 5630; list 0, drawn into RT10 "Occlusion" right after the shadow light's apply passes, same blend: RGB ONE/ZERO, alpha MAX): inside, rg = s0.xy (INFERRED the G-buffer's encoded normal, as effect 48's s0), b = a = gobo.r × `Light Intensity` (c0.w; no ×0.5 for types 5/6, 0x6839e6); outside, 0. Receivers darken by it exactly as by shadows. Because RGB is overwritten, the shadow light's packed depth and normal under a projector's receivers are lost when the projector follows it in the light list, so FX_OcclusionFilter's tap weights there go to 0 (the occlusion stays unfiltered). Ep101: light_ShadowEntrance_GOBO/01 (townFair) and light_ShadowBridge/HallEnt/HallExit*_GOBO (townFairDestroyed), all fx_bridgeShadow2_GOBO (a soft white disc), Intensity 0.5–0.6, Outer Radius 90, group b756933e692222b9 (the characters'), each after lightrig_light_char_shared_shadow.
  - Type 6 (effect 50 ProjectedTextureColor, ps 5633; list 1, drawn into the colour buffer by 0x680fa0(…, 1, …) after Main_Alpha and before Glow): oC0 = inside ? gobo × (rgb = (dark + (colour − dark)·dimmer)·intensity, a = Light Spot Alpha) : gutter, gutter = 1 for the multiply modes (6, 13, 14), else 0 (0x682d8d). Blend from Light Spot Alpha Mode through 0x4f67a0 without alpha test: 5, 8, 11, 12 SRCALPHA/ONE; 6, 13, 14 DESTCOLOR/ZERO; 7 ZERO/INVSRCCOLOR; 1 SRCALPHA/INVSRCALPHA; colour writes RGB only when blending (0x682dd3).
  - Port: type 5 in `TtShadows` (`addGobo`; `tt_shadow_occlusion.frag`, rows 16+ of `tt_shadow_info`, `mcsm_look` `goboClipRows`/`goboTextureMatrix`), one projector texture per scene, up to 8 projectors, only in scenes with a type-3 light (Ep101's all have one). Type 6 (fix-llook): `TtGoboColor` (`mcsm_look_scene` `gobo_color.dart`, `shaders/tt_gobo_color.frag`, `mcsm_look` `goboColorUniforms`/`goboColorComposite`), one custom pass per light whose texture is in the slice, after tone mapping (display space, where S1 blends) and added before the glow pass. The position comes from flutter_scene's linear depth (it also holds translucent surfaces that write depth, which the exe's G-buffer depth does not); the stencil is a mask of the visible receivers (every opaque TtMesh surface drawn flat, the light's receivers white; per primitive, not per material). The blend is done in the shader on the display colour; modes the table above doesn't list draw unblended (INFERRED). Proven only with a synthetic gobo (integration_test/look_surface_maps_test.dart): no Ep101/102 Gobo Color light has a texture. [LOCAL]
- **Toon outline** [EXE, footage; `research/2026-10-11/sp3g/REPORT-outline.txt`]: an inverted hull per triangle set with bits 20+21 (SceneToonOutline2, effect 11), drawn when `Render Color Write` and `Render Toon Outline` hold. COLOR1.x = 1.0: the engine binds a default COLOR1 stream of 1.0f to every mesh without slot 6 (0x475527) — the earlier "zero width" reading was wrong — and the CPU uploads mToonOutlineSize × 0.5 (0x6a2b08). VS 4002 pushes each vertex in NDC along the projected toon normal by (k/(0.606693·aspect·dc), k/(0.606693·dc)), k = size·0.5·0.05, dc = clamp(view depth, MinZ 2, MaxZ 5), and back by |P22·n.z|·0.001: at 1080p a size-0.8 band is 8.90 px at d ≤ 2 and 3.56 px beyond 5 (footage 3.32–3.38). Colour = `Toon Outline Color` when `Override Toon Outline Color`, else mToonOutlineColor; VAR_SHADOW lerps toward the invert colour, then fog, × exposure. Single-sided sets cull front faces, 0x10 sets nothing; alpha-blend sets draw translucent without depth write. The converter (3g-r2) emits the hull primitive (the set's indices/positions/skin, NORMAL = the unit toon normal); `tt_outline*.fmat` move the vertex in the hook. D1 draws none: the creepers inherit `Render Toon Outline` = false from skM0_creeper.prop.
- **Environment maps (ENV_TEXTURE)** [EXE: t3fxpack programs 1360–1504 (ps 645, 655, 716, 723), 2720–2739 lightmapped (ps 1413); sampler slots from the registration at 0x666d71: 14 sDiffuseMap, 16 sNormalMap, 20 sReflectionMap, 21 sLightMap, 25 sProjectedMap, 30 sEnvironmentMap]: the mesh's slot-3 texture is bound to sampler slot 20 sReflectionMap. Per pixel, R = 2(N·V)N − V with the interpolated world normal and the vertex shader's unit view vector; uv = R.xy·(0.5, −0.5) + 0.5 (a 2D map, only R.xy, so the z mirror of our frame doesn't matter); term = env(uv).rgb × env(diffuse UV).a × sMaterialSpecularIntensity (= mfReflectivity × Render Specular Intensity × the instance's factors). It is added after the albedo multiply; with VAR_SPECULAR_LIGHT it shares the intensity: (spec·sat(colour·0.765625 − 0.015625) + env·a)·intensity (ps 723); with VAR_SHADOW it is scaled by 1 − occ·sMaterialShadowIntensity like the lit colour (ps 1413), so it can be added before the shadow lerp; with VAR_ALPHA the alpha also gets dot(spec + env, sMaterialSpecularOnAlpha) (not ported: every Ep101/102 set has mSpecularOnAlpha 0). The lights stay per vertex on vertex-lit sets. No program has ENV_TEXTURE with BUMP_TEXTURE. Ep101: 135 sets (glass blocks and panes, beacon pieces, the town fair windows, nether station/temple hub glass; maps env_environmentMapForestStage/NetherStation/WindowGlassTownFairB/C), Ep102: 211 (+ env_environmentMapGoldSorenCourtyardC). [EXE; LOCAL]
- **Normal maps (BUMP_TEXTURE)** [EXE: vs 294 / ps 295 (diffuse), ps 299 (+ SH + specular), ps 1175 (lightmapped)]: the vertex shader normalises (world tangent, w) as a 4-vector, then writes three rows (2b·B, 2b·T, 2N, −b·B − b·T − N) per world axis, B = (N × T)·w, b = sMaterialBumpDepth = mfBumpHeight × 2.6 (× the normal-map instance's +0xac, 1). The pixel shader dots them with (nm.a, nm.b, nm.g, 1) and normalises: n = b·B·(2a − 1) + b·T·(2z − 1) + N·(2g − 1), which with a unit tangent and |w| = 1 weights T by 1/√2 and B by 1/2. Every slot light and the SH take that normal per pixel; the specular uses it too and is × nm.r (a gloss mask). With a lightmap the decoded lightmap is × sat(dot(0.57735, normalize(2b·a − b, 2b·z − b, 2g − 1))). The normal map is read at the diffuse UV. Ep101: 15 sets, Ep102: 18, all water (fx_waterStill_nm01, fx_waterFlow_nm; RGBA ≈ (255, 254, 128, 128): red 1, so the specular is unmasked), bump 0.6 (b 1.56). The port takes B from flutter_scene's tangent sign (it flips w under a negative-determinant transform, the exe doesn't). [EXE; LOCAL]
- **Port (fix-llook):** TtMesh `aux` (x ENV, y BUMP, z bump depth) and one `aux_map` sampler for whichever map the set has (`mcsm_look` `surface_maps.dart` is the CPU reference); a bumped set lights per pixel. Integration test `look_surface_maps_test.dart`. [LOCAL]

### Scene post effects: FX Color and FX_PostColor [EXE; research/2026-10-14/postfx; LOCAL `mcsm_look` post_fx tests, Python reference]
- **FX Color** is not a post pass: it is the mesh variant VAR_COLOR_CORRECTION (feature 54), drawn in the scene's meshes, outlines and particles.
  - Keys: scene `FX Color Enabled` / `Tint` / `Opacity` (+0x17d, +0x180, +0x190; module_scene.prop false, (1, 0, 0, 1), 0.5). A camera that becomes the scene's camera pushes its own `FX Color *` keys into an override slot (+0x194/+0x198/+0x1a8, 0x5f3990); on = scene or override, and an enabled override supplies tint and opacity (0x493be0, 0x493c00, 0x493c20).
  - sColorPlaneColor (BufferScene[0], 0x97ece0) = (tint.rgb, opacity) when on, else 0; the render view sets variant bit 0x80 (0x65ab82–0x65abba). An agent's `Render FX Color Enabled` (default true) masks the variant off its draws (0x6abf40, 0x6ac01f).
  - Mesh PS (ps 22, 30, 918): after fog and before exposure, `c += (1 − w)·plane.a·(lum(c)·plane.rgb − c)`, lum = (0.3, 0.59, 0.11), no clamp. w is the light term's alpha: Σ slot `diff·att²·sLightColorCorrection` (lane = Light Color Correction × fade × Light Intensity Diffuse, zero with the colour) + SH9(N).w of the folded lights' Light Color Correction (the SH accumulator is RGBA) and the nearest local ambient's + sMaterialAmbientColor.w = the agent's `Render Color Correction` (+0x388). The scene Ambient Color adds no alpha (zeroed at 0x69d4c2); vertex colour adds rgb only. So lights with Light Color Correction ≥ 1 (wilderness moon 1.25, fire 1.0) keep their pixels out of the night tint.
  - Outline PS 4005/4007: the same pull with no (1 − w) factor, after fog. Particles (effect 1) have the variant too (untraced alpha source).
- **FX_PostColor** (effect 22, post pass 0, RT2 → RT0) runs after the glow combine and before AA, only with `After Effects Enabled` (0x4854ee). Features (0x66e040; feature table 0xdeda78): POST_TONEMAP (Tonemap Enabled), + POST_TONEMAP_FILMIC if Type = 2, else + POST_TONEMAP_INTENSITY if Intensity > 0.01; POST_TONEMAP_RGB (RGB Enabled); POST_LEVELS (Levels Enabled and not white 1/black 0/intensity 1); POST_VIGNETTE_TINT (Vignette Tint Enabled); camera radial blur and DOF variants.
  - Order in the combined shader (ps 4149): decode RGBM → RGB filmic → luminance tonemap → vignette → levels; the RGBA8 target saturates.
  - RGB filmic per channel (ps 4088): x = min(Tonemap White Point, c) (sTonemapRGBWhitePoint is the luminance tonemap's white point, 0x97de03); `(x·c0 + c1)/max(x·c2 + c3, 1e-4)` with the toe coefficients below the pivot and the shoulder ones from it. Coefficients (0x9f2880) from black b ≥ 0, pivot p = max(pivot, b + 0.001), white w = max(white, p + 0.001), t = min(max(1 − Toe Intensity, 0), 0.99), s = min(max(Shoulder Intensity, 0), 0.99), and the sign (stored as `x < 0`, 0x493ea0): sign +, k = (p−b)(1−t)/((w−p)(1−s) + (p−b)(1−t)), toe ((1−t)k, −kb(1−t), −t, p − (1−t)b), shoulder (ks + 1 − k, kw(1−s) − p, s, (1−s)w − p); sign −, k = (p−b)(1−s)/((w−p)(1−t) + (p−b)(1−s)), toe (k, −kb, t, (1−t)p − b), shoulder ((1−k)(1−s) − ks, kw − p(1−s), −s, w − (1−s)p). Each curve is 0 at b, k at p and 1 at w.
  - Luminance tonemap (sTonemapParams, 0x97db3c): Intensity I = max(key, 0), White W = max(key, 1e-6), Black B = max(key, 0). With POST_TONEMAP_INTENSITY: `(c·x + y)/(lum + 1/I)`, x = (1/I + W)/(W − B), y = −B(1/I + W)/(W − B), lum taken after the RGB curve; otherwise `(c − B)/(W − B)`.
  - Vignette (ps 4124): q = uv·2 − 1, `v = (Center + max(Corners − Center, 0)·sat((½|q|²)^Falloff))·Tint.a`, `c += v·(Tint.rgb·lum − c)` with lum from before the luminance tonemap. A negative Center brightens the middle.
  - Levels (ps 4073): `sat(c/(W − B) − B/(W − B))^(1/max(Intensity, 0.01))`.
  - Ep101: every 3D scene has After Effects on; the treehouse selects nothing (D1 is unchanged). See the census in research/2026-10-14/postfx.

### Depth of field [EXE 0x659a28–0x659e84, 0x66e040, 0x97e23e–0x97e416; t3fxpack effects 55–63 and ps 4593; LOCAL `mcsm_look` depth_of_field.dart, `mcsm_look_scene` TtDepthOfField]
- **Which DOF**: Project.lua sets the preference `Use Legacy DOF` false, so 0x66e040 takes the "new" path (`[0xd89592]` = 0, 0x66e1ff → 0x66e29e). The render feature "dof" (index 3, 0x46d570(3)) is on at PC quality 0, and the whole post step needs `After Effects Enabled` (0x4854ee).
- **Keys.** Camera (registered at 0x5fa77a–0x5faaf8, defaults 0x5fb65e–0x5fb7dc): `Depth Of Field Enabled` +0x228 (false), `Depth of Field - Near` +0x208 (2), `- Far` +0x20c (4), `Depth of Field Fall Off - Near` +0x210 (1), `- Far` +0x214 (4), `Depth of Field Max - Near` +0x218 (1), `- Far` +0x21c (1), `Depth Of Field Debug` +0x220 (0), `Depth Of Field Coverage Boost` +0x224 (1.5); `Depth Of Field Type` (1) and `Depth Of Field Blur Strength` (1) are registered but the new path reads neither. Scene (setters 0x493fa0–0x494180): `FX DOF Enabled` +0x2e0, `FX DOF FOV Adjust Enabled` +0x2e1, `FX DOF Auto Focus Enabled` +0x2e2, `FX DOF Near` +0x2e4, `Near Falloff` +0x2e8, `Far` +0x2ec, `Far Falloff` +0x2f0, `Near Max` +0x2f4, `Far Max` +0x2f8, `Debug` +0x2fc, `Coverage Boost` +0x300, `Vignette Max` +0x304.
- **Who sets the camera keys**: S1's own Lua. Camera.lua turns `Depth Of Field Enabled` on for every camera that inherits cam_lensKit in a scene whose agent inherits `scene`, unless the scene record has the key local. CameraLens.lua derives `Depth Of Field - Near/Far` from the lens (focal length, aperture, circle of confusion 1.9e-5, hyperfocal distance) and `Lens - Focus Distance`, and the fall-offs and maxima from the lens's `DOF Settings Min/Max Zoom` sets interpolated by the focus distance; AutoFocuser.lua racks the focus onto the shot's subjects. lens_default's min-zoom settings have every Blur Max at 0, so a camera on the default lens gets no blur; chores key `Lens - Current Lens` (lens_70mm, lens_85mm, …) per shot. The port runs these scripts unchanged; `tool/dof_probe.dart` prints the camera's keys along a route. [LOCAL]
- **The view's block (0x659a28)**: the camera's eight values when its DOF is on (getter 0x5f3af0), else the scene's when `FX DOF Enabled` (else no DOF). Clamps: fall-offs ≥ 0.01, maxima in [0, 1], coverage ≥ 0, a far plane ≤ 0 becomes the far clip (+0x178). With m = max(back-buffer width, height) and f = 5/m: sDofNearBlurryPlaneZ = −(near − nearFalloff), NearSharp = −near, FarSharp = −far, FarBlurry = −(far + farFalloff) (camera-space z, negative in front); sDofNearScale = f/nearFalloff·0.2m (= 1/nearFalloff), FarScale = 1/farFalloff; sDofNearBlurRadiusPixels = m·f = 5 (0 when < 2), Inv = 1/5, sDofMaxCocRadiusPixels = 5, sDofFarRadiusRescale = f/max(f, 1e-4) = 1; quality 0 (0x46d100 = 0): sDofResolutionFraction 1, sDofFarResolutionFraction 0.5, far radius 4. sGaussianWeights[i] = exp(−i²/18)/√(18π) for i = 0..5, sDofFarGaussianWeights for i = 0..4 (0x97e2af, 0x97e327). VignetteMax always comes from the scene (+0x304).
- **Passes** (0x66e29e; post table: 39–47; render targets 29–36, all RGBA8): pass 39 FX_NewDepthOfFieldPrepare (RT2 → RT29) when caps bit 15 is set, else pass 40 PrepareAndMerge (adds RT8 AlphaMeshLinearDepth: depth = lerp(opaque, alpha-mesh depth r + g/255, a²(3 − 2a))); the oracle VM's caps word is 0x1f3fc0 (bit 15 clear, so Merge) [ORACLE]. Then 41 PrepareHalf (RT29 → RT30 at 1/2, one bilinear tap), 42 BlurH (→ RT31 near, RT33 far), 43 BlurV (→ RT32, RT34), and when `Max - Far` > 0.5 (0x66e367) 46/47 the far 2×4 blur (RT35 at 1/4×1/2, RT36 at 1/4); FX_PostColor then gets POST_NEW_DEPTH_OF_FIELD. All of it runs after the glow combine and before FX_PostColor's colour features.
- **Prepare** (ps 5639): colour = the decoded back buffer; z = linear depth·sZRange + sZNearClip; near = z ≥ near ? 0 : (min(NearBlurry, −z) − NearSharp)·NearScale; far = (max(−z, FarBlurry) − FarSharp)·FarScale; coc = (far − z ≥ 0) ? near : far ∈ [−1, 1]; alpha = coc·0.5 + 0.5.
- **Blurs** (effects 58/59 at 1/2, 11 taps ±5 target texels × ResolutionFraction; 62/63 9 taps ±4 × FarResolutionFraction of the 1/4-wide target): a tap's a = A.a·2 − 1. Near H: Σ w·(A.rgb·α, α)/Σw, α = sat(4·a·MaxCoc·InvNear); near V: Σ w·N/Σw. Far (both passes and 62/63): c = (0.25 − a·MaxCoc ≥ 0) ? w : 0, s = sat(4·b·MaxCoc) with b the centre's coc, k = s + (1 − s)·c, out = (Σ k·A.rgb/Σ k, centre alpha).
- **Composite** (ps 4593, the DOF part of FX_PostColor): r = RT29.a·2 − 1; x = clamp(2·r·(r ≥ 0 ? 1 : FarRadiusRescale), −1, 1) (the shader's dp2add doubles r); x > 0.1 → min(1.5x, 1); far = lerp(RT34, RT36, FarMax > 0.5 ? 2(FarMax − 0.5) : 0); c = lerp(C, far, 2·min(FarMax, 0.5)·|x|); α = sat(N.a·CoverageBoost), c = c(1 − α) + N.rgb·(N.a ≥ 0.001 ? 1/N.a : 1000)·α; c += (1 − NearMax)·α·(C − c). The blur radius is in back-buffer pixels (5 half-size texels), so it is the same pixel size at every resolution.
- **Checked against the oracle** (2026-10-18, Ep102 NetherTransition `cs_ghastEscape_1`, the "THE MINECARTS!" close-up and the shots after it; a breakpoint at 0x659a68 dumping camera +0x208..+0x224 at frozen frames): the exe's camera keys equal the port's Lua-computed ones to every printed digit (near 3.0481706, far 3.3060825, fall-offs 55.312431 / 54.423294, maxima 0.054087345 / 0.45492721; then 9.3953619 / 12.446065 / 25.169361 / 147.17119 / 0.40189198 / 0.16509002), clip planes 0.25 / 1200. In that close-up Max - Near is 0.054, so the foreground netherrack block stays almost sharp in the exe too, and the frame (block edge, plank, wall) matches ours at the same chore time. The VM's debug button for "w/Axel" plays the Olivia branch; the chore and its camera are shared. [ORACLE]
- **Quality levels** (0x659c21, 0x66e381): at quality 0 (PC at its top Render Quality; the oracle VM runs there) sDofResolutionFraction 1, sDofFarResolutionFraction 0.5, far radius 4 and the 2×4 far blur (effects 62/63); any other level halves the blur step (0.5), uses FarResolutionFraction 1, radius 2 and the 2×2 far blur (effects 60/61, 5 taps). At level 1 the blur targets are also a quarter wide (see "Render Quality"); the port follows the game's Render Quality (default top, `--render-quality`).
- **Treehouse opening against the oracle and the footage** (2026-10-18): the exe's camera keys through the opening (pre-rack 0.49586609 / 0.50420344 / 40 / 70 / 0.2 / 0.45, the rack to the no-subject focus 14.425873 / 32.594414 / 15 / 250 / 0.4 / 0, cam_olivia_OTS 1.4924538 / 1.579703 / 38.673283 / 79.552361 / 0.21061374 / 0.42611909) equal the port's, and the rack starts 3.6 s before the OTS cut in both. At 1024×576 the exe's Gabriel-poster frames and ours carry the same background blur [ORACLE]. The YouTube footage (ep101-gamezard, 1080p) blurs less: it matches the port at quality 1 (half-step blurs), not quality 0, so the footage was most likely recorded below the top Render Quality (INFERRED; the glow chain's footage halo was likewise narrower than the chain at 1080p). Correction (2026-10-18, Render Quality trace): that comparison used the level-0 target sizes with the level-1 half step, which halves the blur on screen; the exe's level 1 also makes the blur targets a quarter wide, so its blur reaches as far as level 0's. The footage's weaker blur is therefore not explained by Render Quality; the cause is open (the blur is a fixed 5 back-buffer pixels, so a 1080p frame blurs half as much of the picture as a 576p one).
- **Ep102 ghast reveal, Axel branch (2026-10-18; run 20261018-153222):** the exe's shot (`data/reference/oracle/ep102-axel/exe_ghastReveal.png`, Render Quality 7, level 0 — the same level as ours) blurs the ghast and keeps the foreground sharp, while the port's 115.5 s frame does the opposite. Not a DOF difference: `env_theNetherTransition_cs_axelArrival_1` (started 109.68 s) keys the camera directly from its 4.769 s cut — Near 25, Far 0 → 108.3 over 4.769–5.85 s, Max Near 0.083 → 1 over 4.769–6.132 s, Max Far 0.433, auto focus off — so the shot starts with a far plane at ~14 units (ghast blurred) and racks to the foreground. The port's frame at 114.50 s matches the exe's framing and blur (`cmp_ghast_exe_topleft_ours_114.50_….png`); the exe screenshot was taken at the start of the shot. [LOCAL; ORACLE frame]
- **Port** (`TtDepthOfField`, a render pass after `TtGlow`, before `TtPostColor`): the same passes with one output per draw (near and far separately), RGBA8 targets, flutter_scene's planar linear depth for z (it already holds world units; translucent surfaces that write depth stand in for the Merge pass's alpha-mesh depth, INFERRED close). `LookBinding.update` sets it from the active camera's keys (`DofKeys.camera`) or the scene's.

### Per-texture animated keys [EXE 0x697a60, 0x6a5920; LOCAL fx_blockBreak]
- Every texture instance registers `<texture stem> - Alpha` (1), `- Move U` / `- Move V` (0), `- Scale U` / `- Scale V` (1), `- Scale Origin U/V`, `- Shear U/V`, `- Shear Origin U/V` (0x697b0c–0x697da1) as agent properties. Move U/V's change callbacks (0x69e4e0, 0x69e510) store the instance's +0x6c/+0x70 and mark dirty 4 (0x6bc120).
- Chores key them: `fx_blockBreak_breakGeneric.chore` steps `fx_mcBlockBreak - Move V` 0 → 0.5625 by 0.0625 every 0.1 s; `fx_blockBreak.d3dmesh`'s UVs span V ∈ [0, 0.0625], one cell of the 16×256 crack atlas (10 stages, 6 empty).
- The Nether portal is the same kind of flipbook: `obj_portalNetherEffect.d3dtx` is a 16×512 strip of 32 frames, and `obj_PortalNetherEffect_idle.chore` / `obj_PortalNetherEffect1_idle.chore` step `obj_portalNetherEffect - Move V` (symbol 109c6233e4055e77) 0 → 0.96875 by 1/32 every 1/16 s (2 s loop). The scene agent has no idle of its own in `adv_theNetherTransition.scene` (it has one in `adv_magnusCourtyard.scene`); on the Axel branch the idles play nested in `env_magnusVillage_cs_netherAxel_1` (block 0–14.09 s, cut at the chore's 11 s) and `env_theNetherTransition_cs_exitAxel_9` (0–4.8 s), not in `env_magnusCourtyard_cs_netherAxel_2`. The exe's Move V callback 0x69e510, logged with cdb on the Axel branch (2026-10-18, `tools/oracle/vm/movev.cdb`), writes the portal's instance every frame through netherAxel_1, writes 0 when that chore ends, writes nothing through netherAxel_2 (the portal is still), and animates again through exitAxel_9; the port does the same (route_bench MCSM_TRACE_PROPS: 175 changes in netherAxel_1, 0 in netherAxel_2, 63 in exitAxel_9). The portal draws opaque and point-sampled in the exe, not translucent; its mean colour in the exitAxel_9 shot is (130, 19, 226) in the exe and (128, 18, 224) in the port. [ORACLE; LOCAL]
- The instance keys' callbacks store, in order, Move U/V +0x6c/+0x70 (0x69e4e0, 0x69e510), Scale U/V +0x74/+0x78, Scale Origin U/V +0x7c/+0x80 (0x69e5a0, 0x69e5d0; default 0, 0x697c4b), Shear U/V +0x84/+0x88, Shear Origin U/V +0x8c/+0x90, Rotate +0x94 (0x69e790), Rotate Origin U/V +0x98/+0x9c (registration 0x6a5a4e–0x6a60ae, key strings 0xc4b09c–0xc4b12c). The draw builder copies them into a block [0x6a2deb–0x6a2e9c] (Scale × the render object's +0x214/+0x218) and the texture-matrix builder 0x67c620 multiplies, in D3D row-vector order, T(−scale origin) · Scale · T(scale origin) · Shear (u += Shear U·(v − Shear Origin V), v += Shear V·(u − Shear Origin U)) · T(−rotate origin) · R(Rotate) · T(rotate origin), adds Move to the translation row [0x67c94d–0x67c966], then the texture's own uvOffset/uvScale. So uv' = (uv − o)·s + o + m without shear or rotation. Port (`AgentLook.textureTransform`, TtMesh `uv_xform`): scale s and move m + o·(1 − s), exact without shear and rotation, which are not applied (Ep101 keys them only in `adv_wilderness_burningTree_fireShear`, `adv_wilderness_wildernessBushReuben_chicken` and the account-linking menu's `ui_menu_connectActive_idle`). Before 2026-10-16 the origin was dropped too: `ui_peek_arrow.chore` scales V by 0.67–0.75 about 0.5, and scaled about 0 the down/up peek arrows lost one arm's end (dump 10). Whether lightmap/emissive slots move too is untraced. [EXE; LOCAL]

- **Texture instance draw keys** [EXE 0x697a60 registers them for slot 0 (Alpha also for slot 4, Light Intensity Emissive for slot 11); callbacks set via 0x6a6100..0x6a63a0; read by the mesh draw builder 0x6a1ba0]:
  - `<stem> - Alpha Mode` (BlendMode, default −1) → instance +0x68 (0x69e7d0); ≥ 0 replaces the set's mAlphaMode (0x6a1fa0).
  - `<stem> - Alpha` (default 1) → +0xa0 (0x69e350); multiplies sVertexAlpha: Constant Alpha × Multiply when set (else 1) × instance Alpha (0x6a2470–0x6a248a).
  - `<stem> - Alpha Ref` (default −1) → +0xa4 (0x69e390); ≥ 0 replaces the agent's Render Sorted Alpha Ref (0x6a1fb3).
  - `<stem> - Glow Intensity` (default −1) → +0xa8 (0x69e3d0); ≥ 0 replaces the set's mGlowIntensity (0x6a1fd0).
  - `<stem> - Light Intensity` (default 1) → +0xbc (0x69e250); multiplies all four channels of the diffuse constant (0x6a2211, 0x6a24d6–0x6a2558).
  - `<stem> - Light Intensity Emissive` (slot 11, default 1) → +0xb8 (0x69e1e0); sMaterialEmissiveIntensity = 2 × it.
  - Ep101 data: the light volumes (`obj_spotlightCone`: color_FFFFFF Alpha Mode 8, Alpha 0.3, Glow 1; the tractor-beam cones: Glow 1 with Render Constant Alpha 0.1, so 0x4f6360 makes mode 0 → 1), the potion (`obj_bottleIvorAGlow - Glow Intensity` 0.2–0.6 from its glow idle chore), the command block (`obj_blockCommandALightsBeams - Alpha Mode` 8 and Glow keyed by its twinkle chore), the beacon beam, the stained-glass lights, clouds' Alpha, UI.
  - **The draw's mode** (0x6a1fa0–0x6a2107): instance mode ≥ 0, else the set's; 0x4f6360(mode, forced): forced (Constant Alpha set with Constant Alpha × Multiply in [0, 1), or SoftDepthTest without +0x454) maps −1/0 → 1 and 5 → 8, else −1 → 0; then modes 1–3 become 0 when not forced, the set lacks eFlagVertexAlpha and the diffuse texture's mAlphaMode is 0. It is evaluated every draw, so chores and keys move a set between the opaque and alpha paths.
  - Port: `AgentLook.textureInstance`, `drawAlphaMode`/`drawBlendOf` (mcsm_look); `LookBinding` re-evaluates the mode when a key changes and swaps the set's TtMesh variant (opaque / blend / add; loaded on demand, the material state copied over). Not modelled: the translucent path for mode 0 with Constant Alpha exactly 1 (drawn opaque), modes 2 (drawn alpha-tested opaque), 6/7, 9/10. The glow mask's translucent sets add with `g + m − g·m` (Flutter GPU has no MAX blend; exact where they don't overlap another glow) and read tex.a without the UV transform. [LOCAL]
- **`<diffuse stem> - Visible`** (bool, default true) is also registered per slot-0 texture instance [EXE 0x697a60, 0x698121–0x698151].
  - Its callback sets the instance's hidden byte +0x24 [0x6a6549 → 0x6ad110]. The mesh pass skips a triangle set whose diffuse instance is hidden [0x6a1ed4–0x6a1f10]; shadow, glow and outline handling of a hidden set is untraced.
  - The QTE prompt meshes (`ui_action_promptKeyboard*`) are layered this way: FillX, ProgressX, Text, Arrow and pointer are one disc. The `ui_action_promptFacebutton*` props pre-hide the Progress and pointer layers, and the show chores key the rest.
  - Port: `AgentLook.textureVisible` → `MeshPrimitive.visible` (and no glow) per draw.
- **`<stem> - Texture`** (Handle<T3Texture>, default the instance's own) is registered per texture instance, every slot but 1 [EXE 0x697aa7–0x697ada]. Its callback 0x6a4790 loads the handle and 0x6a0870 swaps it in when it differs from +0xf4 [EXE 0x6a5945].
  - Chores key it (61 in Ep101). `ui_action_arrowCurvedSucceed` sets `ui_action_arrow - Texture` to `ui_action_arrowSuccess` (the yellow fill), then back. Others: the water and lava flipbooks (`fx_waterStill_idleFrames`, `fx_lavaFlow*`), the creeper's white flash, the hearts' lose/regain chores, and menu button states.
  - Port: `AgentLook.textureKey` → the binding's per-frame `_showTexture`. A set key wins over a Shader* override (both write through 0x6a4790; last writer wins in the exe, INFERRED order).
- **`<stem> - Light Color Diffuse`** (Color, rgb only, default white) is registered per texture instance [EXE 0x6980b1–0x6980de]. Its callback stores rgb at +0xc8 [0x69e0a0], and the draw builder multiplies it into the diffuse constant along with the set's mDiffuseColor and the agent's Render Diffuse Color [0x6a21f9, 0x6a24a2–0x6a2558]. `ui_heartContainer.prop` sets the heart outline black, and `ui_health_heartHitFlash` flashes it white. Port: `AgentLook.textureDiffuse` → `materialParams` diffuse_color; also in the binding's per-object inputs.
- **`ShaderOverrideTexture`** (0x7386d0), **`ShaderOverrideAllTextures`** (0x73a7c0), **`ShaderRestoreAllTextures`** (0x73a950) and **`ShaderHideTexture`** (0x7383c0) work on one agent's slot-0 texture instances:
  - an override swaps the instance's texture via 0x6a4790 (also the `<stem> - Texture` key's callback); restore passes an empty handle;
  - hide sets +0x24 like `- Visible`;
  - port: `GameSession.textureOverrides` (per agent, keyed by each instance's own texture stem — Button.lua always passes the mesh's original as `old`; INFERRED) → `LookBinding.applyTextures` swaps the draw's diffuse map (slice `textures/<stem>.png`) and hides sets; `luaNamedFiles` slices Lua-named `.d3dtx` (Reticle.lua's actionTriggerRight_keyboard, Inventory.lua's hintInputMouse and item icons).

### Alpha draw order within a mesh [EXE 0x6a4704–0x6a4742, 0x6a37bb–0x6a37c6, 0x67a990]
- The alpha sort key is kind · (layer + 0x8000) · n (12 bits, the object's view depth from the per-view entry +0x6c) · sub (10 bits, clamped to 0x3ff). The mesh-draw loop passes each triangle set's index + 2 as sub, so a mesh's blended sets draw in set order after the depth (ascending, back to front, INFERRED).
- `ui_heartContainer`'s background (set 0), outline (1) and fill (2) stack this way. With no per-set order, flutter_scene drew them reversed (dark hearts).
- Port (`LookBinding`):
  - an unskinned mesh with a blended set gets one child node per set;
  - each blended node's renderOrder = Render Layer + 0.4·(n·1024 + sub)/2²², where n = ⌊(1 − clamp(d, 0, 200)·0.005)·4095⌋ and d is the camera's distance to the node's bounds centre (INFERRED: +0x6c is untraced);
  - flutter_scene's depth only breaks exact ties, and Text2's +0.45/0.5/0.6 still sorts after.

### Blending in display space and alpha modes [EXE: research/2026-10-13/REPORT-crack-alpha.md]
- **S1 blends in display (gamma) space:** "Gamma Correct" is false, the back buffer (RGBA16F) holds gamma values, and every blend mixes them. Port: the Tt materials write gamma-space colour (`max(col, 0)`), and `installTtLook` adds a decode pass (`tt_display_decode.frag`, before tone mapping), so the resolve's sRGB encode gives the gamma bytes back. Opaque pixels round-trip exactly; a dark overlay at alpha 0.7 over grey 0.5 gives byte 50 (linear blending gave 74).
- **Alpha mode:** the instance override (+0x68) when ≥ 0, else the set's mAlphaMode (+0x13c); 0x4f6360 maps −1/0 to 1 when alpha is forced (eFlagSoftDepthTest, or Render Constant Alpha in [0, 1)) and 5 to 8, else −1 to 0 [0x4f6360; call 0x6a1fa0–0x6a1ff7].
- **Demotion:** modes 1–3 draw opaque when alpha isn't forced, the set lacks eFlagVertexAlpha (0x400) and the diffuse T3Texture's mAlphaMode (+0xbc, 0x669400) is 0 (eTxNoAlpha) [0x6a20e2–0x6a2107]. Not modelled yet.
- **Blend states** (0x4f67a0, table 0x4f6eec → D3D9 0x98793f–0x9879dc): mode 1 SRCALPHA/INVSRCALPHA (op ADD); 5/8 SRCALPHA/ONE; 6 DESTCOLOR/ZERO; 7 ZERO/INVSRCCOLOR. Mode 2 is blend plus alpha test, drawn translucent (our `materials.dart` treats it as alpha test only).
- **Modes 5 and 8 (add)** [EXE, traced 2026-10-15]: the jump table 0x4f6eec sends both to 0x4f6c04, which packs blend enable 1, op 0 (→ c62fb8[0] = D3DBLENDOP_ADD), src 4 (→ c62fcc[4] = D3DBLEND_SRCALPHA), dst 1 (→ D3DBLEND_ONE); the fields' D3D states are 0x1b ALPHABLENDENABLE, 0xab BLENDOP, 0x13 SRCBLEND, DESTBLEND (0x98793f–0x9879d2). 0x4f6360(mode, forced, 0) keeps 5 unless the draw's alpha is forced (Constant Alpha set with Constant Alpha × Multiply in [0, 1), or the set's eFlagSoftDepthTest without render object +0x454; 0x6a1cd2–0x6a1d15), then 8. **VAR_ALPHA:** 0x4f6f90 sets template bit 0x400 for modes 1, 2, 8–10 and 0x200 for 2–4, 11–14 (byte table 0x4f6fd4); the feature records (0x20 bytes from 0xdee058, VAR_DIFFUSE_LIGHT = bit 0; 0x46ed55–0x46f0ba) make 0x200 ALPHA_TEST (0xdee178) and 0x400 VAR_ALPHA (0xdee198). Mode 5 has neither: Mesh ps 12 (program 15, VAR_SH+VAR_FOG) writes `oC0.w = 1`, ps 82 (program 111, +VAR_ALPHA) `tex.a · COLOR0.w` [LOCAL MCSM_pc_Shaders_mem.t3fxpack via fxdump.py]. So mode 5 adds the shaded, fogged rgb at full strength; black texels add nothing. Translucent path (mode ∉ {0, 3}, or Render Constant Alpha set (+0x470), or Force As Alpha; 0x6a2005–0x6a2028): depth-sorted, z-test LESSEQUAL, z-write per effDWA. Translucent sets are not in the G-buffer, but they do draw the glow mask: the Glow pass entry (pass 8, 0x6a3f2c) is added for every set with a glow (> 0) or the emissive set flag, with no translucency test, and gets the draw's alpha mode, so VAR_ALPHA sets take SceneGlow's g × tex.a variant [EXE 0x6a3f2c–0x6a3f9c]. (Earlier text here said translucent sets draw no glow mask; that was wrong.) The caster list is gated by the set's CastShadows flag, not by translucency (0x6a3cfa–0x6a3d20); the port's blended TtMesh casts nothing (unchanged).
  - Ep101 sets: the skydome star and twilight sets (obj_skydomeTownFair #1, obj_skydomeWildernessMine #1/#2, obj_skydomeTempleHub*/NightTownFairHall), fx_haloWitherstormStageB (5); fx_laserPointerSpot (8). The stars texture (obj_skydomeStarsTownFairNight, 1024², point-sampled) is black with white stars: drawn opaque (the old port) it covered the night sky with flickering black texel blocks.
  - Port: `TtMaterial.additive`/`varAlpha`, `AgentLook.alphaForced`, `tt_mesh_add.fmat` (flutter_scene `blending: additive` = rgb·a added, alpha 0; misc.w = VAR_ALPHA, else a = 1).
- **Translucent draws:** mode ∉ {0, 3} or "Force As Alpha" (+0x346); z-test LESSEQUAL, z-write "Render Depth Write Alpha" (default false), cull back unless DoubleSided; depth-sorted list 2.
- **The alpha path's z-write (effDWA)** [EXE 0x6a1ba0 at 0x6a1d1c–0x6a1d6a; research/2026-10-14/REPORT-ui-traces.md (c)]: with Constant Alpha set (≥ 0), "Render 3D Alpha", "Render Depth Write" and a = Constant Alpha × Multiply exactly 0 or 1 → write; else "Render Force As Alpha" → "Render Depth Write"; else "Render Depth Write Alpha". ui_mask (and the four face-button prompts) set Depth Write Alpha: an invisible alpha-0 draw that writes depth, so the dialog timer bar drawn later fails under it. Port: `AgentLook.blendDepthWrite` picks `tt_mesh_blend_depth.fmat` at attach.
- **Render Layer** (RO+0x20, setter 0x6bc170, sym "Render Layer" 0xdd64b0) [EXE; REPORT-ui-traces (c)]: the render list's sort key above depth for opaque and alpha draws (alpha key kind · (layer+0x8000) · far→near depth · sub); Text2 sorts after the alpha meshes of its layer. Authored in 3D scenes too (skydomes −100, clouds, glass) and throughout the UI scenes. Port: `Node.renderOrder` = layer for an agent's mesh nodes (kept current), Text2 at layer + 0.45 (box) / 0.5 (shadow) / 0.6 (glyphs).
- **Camera Facing** (RO +0x337, setter 0x69bb10; `Camera Facing Type` +0x338, 0x69bb20; default false / 0 in module_renderable.prop) [EXE, traced 2026-10-15]: the mesh draw builder (0x6ac6ca–0x6ac7d0) replaces the render object's world matrix with Scale(RO +0x35c..+0x364 = Render Global Scale × Render Axis Scale, 0x69b2e0) · R · Translate(the node's world position, RO +0x4a0, copied from the node at 0x6a9845): the node's own rotation is dropped. R by type: 0 = q_cam · q(180° about Y) (0x674b00: Hamilton product with the constant at 0xdd4d78, axis (0, 1, 0) from 0xd89374 and angle π from 0xc2e030, built at 0xc00cc0), where q_cam is the view camera's world rotation (Camera +0x9c, refreshed by 0x5f42c0; the camera is the per-view item's +0x24); 1 (0x674d10) and 2 (0x674ed0, with RO +0x490) are untraced. So a type-0 mesh's local X and Z are the camera's −X and −Z and its Y the camera's up: a quad in local XY faces the viewer. Ep101 uses only type 0: the moons (`obj_moonFullTempleHubNight` in templeHubNight and wilderness), `fx_fireballGhast`, `ui_dot`. Port: `SceneBinding.faceCamera` sets the agent's own mesh nodes to R_A⁻¹ · R_cam · diag(−1, 1, −1) · scale (flutter_scene frame; F commutes with diag(−1, 1, −1)) each frame, after the camera is known and before the look update; attached agents keep the node's transform.
- **TriangleSet mFlags** (enum 0x4cab50–0x4cad00): 0x1 Selected, 0x2 ToonRendering, 0x4 ToonEnvLighting, 0x8 VertexAnimation, 0x10 DoubleSided, 0x20 BumpAsNormalMap, 0x40 DetailBumpAsNormalMap, 0x80 ReceiveShadows, 0x100 CastShadows (gates the caster list, 0x6a3d18; port `TtShadows.nonCasting`, fix-llook; all 7,344 Ep101 and 7,694 Ep102 sets have it), 0x200 SelfIlluminated, 0x400 VertexAlpha, 0x2000 Override3DAlpha, 0x4000 UVScreenSpaceZoom, 0x10000 TriangleStrips, 0x20000 VertexColor, 0x40000 DistanceFieldLightmap, 0x80000 ShadowInvertDetailmap, 0x100000 NewToonOutline, 0x200000 HasToonOutline, 0x400000 ViewDependentDetailMap, 0x800000 SharpDetailMap, 0x1000000 SingleMatrixSkinning, 0x2000000 SpecularGloss, 0x4000000 VertexColorSubtract, 0x10000000 SoftDepthTest.

## Skeleton (S1 faa1dab0, S2 5d2bab5b; same layout) [LOCAL: every file]

`[b]DCArray<Entry>`, where each Entry is:
- u64 joint name; u64 parent name; i32 parent index (−1 = root; always < own index).
- u64 mirror bone name; i32 mirror bone index: an index into the same skeleton, always the named joint's; centre bones name themselves and pairs are symmetric; −1 only where the mirror bone isn't in the skeleton (19 S1 entries, the witherstorm halves) [LOCAL, all 314]. Mirrored playback reads it at Entry +0x20 (entries 0xe8 bytes) [EXE 0x83c200, 0x843600]; the slice writes it as `mirror` in `skeletons/*.json`.
- Vector3 local position; Quaternion local rotation (rest pose relative to the parent).
- [b]Transform rest transform.
- 3 × Vector3 translation scales: global, local, anim; anim = global ⊙ local on every bone. **Not always 1:** 30 S1 skeletons have a non-unit `mAnimTranslationScale`, 26 of them non-uniform (Axel (1.1, 0.911, 1.1), Petra (1, 1.17, 1), horses, cow, …). Jesse's are all 1. [LOCAL, all 314]
- [b]Map<String,float> resource-group membership (e.g. `AG_LegLeft`).
- [b]BoneContraints `{i32 type; Vector3 hinge axis; [b]SArray<TRange<float>,3>}`.
- u32 flags.

**Rest pose:** local = T(pos) · R(quat). Inverse bind matrices come from the global rest pose. Jesse's rig has 53 bones.

## Animation (S1 04892c21 v4; S2 195c41f6 v5) [LOCAL: 600 + 600 files]

```
i32 version; u32 flags; u64 name; f32 length (s); f32 additiveMask; bool toolProps;
[block] { u32 nValues; u32 bufferSize (hint); u32 nTypes; nTypes × {u64 typeCrc; u16 count; u16 0};
          values grouped by type (each in its own format); u32 flags × nValues; u16 namesOmitted (0); u64 name × nValues }
```

- An empty animation still has the buffer size, nTypes = 0 and the u16.
- The top byte of a value's flags is its kind: 8 skeleton pose, 4 mover, 9 root, 5 property.
- The compressed pose types never appear in the MetaStream class table.

**Value types** (files containing each, out of 600):

| Type | S1 | S2 |
|---|---|---|
| SkeletonPoseValue | 317 | 2 |
| CompressedSkeletonPoseKeys | 245 | 0 |
| CompressedSkeletonPoseKeys2 | 0 | 548 |
| KeyframedValue<Transform> (mover/root) | 145 | 242 |
| KeyframedValue<String> | 438 | 351 |
| KeyframedValue<LocationInfo> | 25 | 68 |
| KeyframedValue<bool> | 20 | 55 |
| KeyframedValue<Vector3> | 13 | 5 |

**KeyframedValue<T>:** `[b]{[b]{u64 name; i32 flags}}; T min; T max; [b]{u32 n; n × {f32 time; bool interpolate; i32 tangentMode; T value}}`.

**SkeletonPoseValue (uncompressed, S1):**

```
[b]{u64 name; i32 flags}
[b]{u32 n; n × {u64 bone; u32 flags}}
[b]{u32 m; m × {f32 time; f32 reciprocal; [b]DCArray<Transform> (n × 7 f32, unblocked); [b]DCArray<int>}}
```

Every sample is a full pose, at 30 fps steps.

### Animation → bone transforms [EXE GameApp.exe 0x692cc0, 0x68d4c0, 0x68cf70, 0x68c960; LOCAL; research/2026-10-10/REPORT-anim-translation.md]

Skeletal values (SPV, CSPK, root `KeyframedValue<Transform>` kind 9) store each bone's local transform in a **bone-normalised space**. The engine applies the per-bone scale after evaluating and mixing every animation, when it writes the bone's local transform. Per bone b, with `P = mLocalPos`, `L = |P|`, `A = mAnimTranslationScale`:

- **Scale:** `S = L` if `L > 1e-6`, else **1**. It is a scalar, not per-axis. Zero-length bones (Jesse's eyes) take the stored translation unscaled, not × 0.
- **Rotation adjust:**
  - If `L > 1e-6`: `n = P/L`, `m = normalize(n / A)` (per-axis divide). If `n·m < 1`, R rotates m onto n (axis `normalize(m × n)`, angle `acos(n·m)`); otherwise R = identity.
  - If `L ≤ 1e-6`: R = identity.
  - R is the identity whenever A is uniform (284 of 314 skeletons).
- **Homogeneous values** (flag 0x200; every S1 SPV, CSPK and kind-9 value). Where the engine reads the flag differs by value type:
  - SPV: per `BoneEntry` (0x83cea0); the value-level flag is not used.
  - CSPK and `KeyframedValue`: on the value, and it applies to the bone named after the value (0x7dc520).
  - local T = R · (S · Ts);
  - **local Q = Qs**: the full local rotation, replacing `mLocalQuat` (absolute, not a delta);
  - a bone no value animates is not written: it **holds its current transform** (rest until something first poses it), it does not return to rest [EXE 0x68cf70; research/2026-10-12/sp4e/REPORT-property-restore.md Q6b].
- **Non-homogeneous** (0x200 clear; only 18 kind-3 values in S1): T = A ⊙ Ts, R = identity. A bone keeps the mode of its first value; a conflicting value is refused.
- **Additive values** (flag 0x10000, `*_add.anm`) compose in the stored space before scaling: `T' = T + Q·Ta`, `Q' = Q ⊗ Qa`, then the scale. With weight w: `Qa ← slerp(identity, Qa, w)`, `Ta ← w·Ta`.
- **Blending** (weight w, in stored space): `T = lerp(cur, Ts, w)`; `Q = Qs` if w > 0.999999, else nlerp. S and R are linear, so they apply after. `cur` is the node's value from the previous frame, stored before the additive layer (0x68cd07): a layer that ends drops at once, and bones under total weight 1 blend from where they were.
- **Mirroring** (a chore resource with `mFlags & 0x10000` → controller bit 0x8000000, 0x6ed34e) [EXE; research/2026-10-14/REPORT-mirror.md]:
  - only the skeletal pose values read the bit: SPV (0x83c6a0), CSPK (0x843910) and `SkeletonPoseCompoundValue` (0x7e4750; built at run time, not a serialized S1 type). `KeyframedValue<Transform>` (kind 3 bone, kind 4 mover, kind 9 root; 0x5bdde0) and properties ignore it;
  - each bone's value goes to its skeleton entry's `mMirrorBoneIndex` (0x83c200, 0x843600; −1 drops it), with **T.x, Q.y and Q.z negated in stored space** after evaluation and normalisation (SPV sign −1.0 at 0xc2d028 in 0x83c310; CSPK sign vector 0xc5a910 at 0x844425); additive deltas likewise;
  - the bone written then applies its **own** S and R (`localT = R_m·(S_m·T')`); its homogeneous mode comes from the value's per-name list (0x690db0), so it is the written bone's [INFERRED: the list is by name and not remapped; every mirrored S1 bone is homogeneous];
  - the per-bone weights (resource-group mask, contribution) are the written bone's (0x843600 tests `w[mirror index] > 0`; 0x83c385 / 0x83c538 read `w[mirror index]`).
- **Value kinds:**
  - kind 4 (mover) never reaches the skeleton; its translations are agent-space world units;
  - kind 9 (root) drives skeleton node 0 through the same rule.

Data checks: Jesse's lowest heel sits at y −0.001 and his head 1.455 above it. Unscaled, the figure would be 11.1 tall. The R correction reproduces rest offsets to about 1e-6 on Axel, Petra, horse and cow; without R the error reaches 12.5 cm.

### CompressedSkeletonPoseKeys (S1) [EXE GameApp.exe: deserialise 0x843510, evaluate 0x843910; LOCAL 132/132 exact]

| Offset | Content |
|---|---|
| 0x00–0x5f | Vector4 MinDeltaV, RangeDeltaV, MinDeltaQ, RangeDeltaQ, MinVector, RangeVector |
| 0x60 | i32 B (bones, a multiple of 4), i32 S (samples), i32 V (absolute samples), i32 K (runs) |
| 0x70 | 16 zero bytes |
| 0x80 | B × u64 bone symbols (bone b = group b/4, lane b%4). **Padding lanes:** B is rounded up to a multiple of 4 with trailing lanes of symbol 0, which hold garbage T and Q. 10,654 of 10,783 S1 values are padded (3 lanes: 9,325; 2: 1,189; 1: 140). Symbol 0 maps to no bone; ignore those lanes. [LOCAL, 2c review] |
| A = 0x80+8B | V × B × 16 bytes absolute samples |
| A+16BV | (S−V) × B × 8 bytes delta samples |
| T | S × f32 sample times (ascending) |
| T+4S | K × u32 run lengths |

**Sample order:** for j in 0..K−1, emit `runs[j]` delta samples, then absolute sample j if j < V. Runs + V = S.

**Absolute group** (4 bones, 64 bytes): four 4-lane u32 words W0..W3.
- Translation: x = (W0 & 0x3ff) | (W1 & 0x3ff) << 10 (20 bits); y = (W0 >> 10 & 0x7ff) | (W1 >> 10 & 0x7ff) << 11 (22 bits); z likewise from bit 21 (22 bits).
- Rotation x, y, z: the same three fields from W2/W3.
- Dequantise:
  - t = raw · RangeVector / (2^20−1, 2^22−1, 2^22−1) + MinVector;
  - q.xyz = raw · 2/(2^n−1) − 1;
  - w = +√max(0, 1−x²−y²−z²).

**Delta group** (32 bytes): a 4-lane word X0 for translation and X1 for rotation, each with 10/11/11-bit fields (bits 0–9, 10–20, 21–31).
- ΔT = field · RangeDeltaV/(1023, 2047, 2047) + MinDeltaV.
- ΔQ likewise with MinDeltaQ/RangeDeltaQ, and w = √(…).

**Combine:** T = T_prev + ΔT, **Q = Q_prev ⊗ ΔQ** (Hamilton). The initial state is T = 0, Q = identity.

**Playback:** binary-search the times; lerp translation; hemisphere-corrected nlerp for rotation. glTF LINEAR is close enough.

### CompressedSkeletonPoseKeys2 (S2) [EXE Minecraft2.exe: evaluate 0x14068acc0; LOCAL 271/271 exact]

TTL's header struct is wrong for this type.

| Offset | Content |
|---|---|
| 0x00–0x47 | Vector3 MinDeltaV, RangeDeltaV, MinDeltaQ, RangeDeltaQ, MinVector, RangeVector |
| 0x48 | f32 time scale |
| 0x4c | u16 B |
| 0x4e | u16 0 |
| 0x50 | u32 value-stream size (sds) |
| 0x60 | value stream (sds bytes) |
| 0x60+sds | B × u64 bone symbols |
| then to end | u32 key headers |

**Key header word w:**
- time = (w & 0xffff)/65535 × time scale;
- bone = (w >> 16) & 0xfff;
- bit 30: rotation (1) or translation (0);
- bit 31: delta from the previous key on that channel (1) or absolute (0);
- bits 28–29: component order `sel` (absolute rotation only).

**Values** come from the stream in packs of 4, through four separate queues (absolute T, delta T, absolute R, delta R). When a queue is empty, read the next pack at the current stream position: 32 bytes for an absolute pack (4 low words, then 4 high words), 16 bytes for a delta pack.
- **Absolute T:** 20/22/22-bit fields · RangeVector/(2^20−1, 2^22−1, 2^22−1) + MinVector.
- **Delta T:** 10/11/11-bit fields · RangeDeltaV/(1023, 2047, 2047) + MinDeltaV, added to the previous key.
- **Absolute R:**
  - a = A·1.349e-6 − 1/√2, b = B·3.37e-7 − 1/√2, c = C·3.37e-7 − 1/√2, d = √(1−a²−b²−c²);
  - with arr = (a,b,c,d): q.x = arr[sel], q.y = arr[sel^1], q.z = arr[sel^2], q.w = arr[sel^3].
- **Delta R:** 10/11/11 bits · RangeDeltaQ + MinDeltaQ, w = √(…), then Q = Q_prev ⊗ dQ.

Before a bone's first key the state is T = 0, Q = identity. About a third of tracks start with a delta.

**Playback:** keep previous and next keys per bone and channel. Maps directly to glTF LINEAR samplers with separate time arrays per channel. Apply the translation scaling rule above.

## Particles (S1) [EXE GameApp.exe: research/2026-10-13/REPORT-particles.md (RP); LOCAL: `telltale` codec, `mcsm_particles` tests]

**`.particle` (`ParticleProperties`)** [LOCAL 102/102 byte-exact]
- After its 4 members a custom tail (SerializeAsync 0x9e63a0): per animation an optional embedded `Animation` (unused in S1) and optional `ParticlePropertySamples` (`i32 n`, `n × 48` bytes), then up to 4 embedded `T3Texture` headers (pixels in the async section).
- Samples: 1024 × 12 f32 per animation over normalised life (sample k at t = k/1023): floats 0–2 position offset (added before the world matrix), 3 unused, 4–7 a 2×2 corner matrix (o0,o1 | o2,o3; scale s = (s,0,0,s)), 8–11 an RGBA multiplier. The textures are GPU copies of them (≤ 0.002) [LOCAL]. The slice writes them to `particles/<name>.json`.
- `.sprite` (`ParticleSprite`): atlas `mTextureX × mTextureY`, `mSpriteSize` (× the quad size), `mBlendMode` (what Alpha Mode −1 uses), `mAnimations` (start, count) [LOCAL 101/101].

**Emitter** (`module_particleemitter.prop`, 79 keys; update 0x7f1bd0) [EXE; RP §2]
- Rate: Max > 0 and Rate < 0 → Max/LifeMax × Life Update per second, pool Max; Rate > 0 → Rate × Life Update, pool trunc(LifeMax × rate) (**Max ignored**). An accumulator gets rate × dt; enabling adds rand × 0.99 (Spawn Randomize Initial). Particle i of a frame starts aged `t − (i+1)·t/acc`.
- AddParticles pre-advances `pos += vel·age0 + ½·G·age0²·SpeedWeight` (the `vel·age0` term ignores Speed Weight).
- Simulation 0x9a85b0: `pos += vel·dt·SpeedWeight`, `vel += G·dt`, `vel += vel·(−Drag/maxSize·dt)` (negative drag accelerates), swap-remove at life. It runs on the raw frame dt (not scene-time scaled; through a pause). `Runtime: Visible` false hides but keeps simulating; `Emitter - Enabled` false stops spawning.
- Enums: geometry 1 Sprite, 2 Quad, 3 Streak; sort 1 None, 2 ByDistance, 3 YoungestFirst, 4 OldestFirst (sorted descending); colour 1 Constant, 2 Random_Lerp, 3 Random_Discrete, 4 BurstLife_Lerp.

**Drawing** [EXE; RP §3]
- Blended particles draw in pass 5 `Main_Alpha`: z-test on, z-write off, RGB writes. They are unlit and fogged, and are not in the glow mask.
- Colour = 2 × (spawn colour × 0.5, clamped as a byte) × the colour curve × the texture. The quad half-extent is scale × sprite size, so a side is 2 × scale.
- Streak: the long axis is the velocity D, the side is normalize(D × toCamera), and Geometry Rotation 90° puts texture up along D. Sprite: view-plane aligned.
- UV: `((col + (1+cx)/2)/nx, (row + (1−cy)/2)/ny)`. Frame = start + fmod(rate·age, count), where rate = count × Cycles / life when Cycles > 0.
- Near fade hides particles closer than Fade Near End (0.5 m by default).
- No live-count cap [EXE]: the spawn loop 0x7f23e0–0x7f3165 never compares the bucket with Max (its one compare with +0x184 wraps the counter, 0x7f3142); AddParticles 0x9a9050 grows the array (size + max(4, size)). Pulsed bursts (fx_blockBreakEmitter: Max 2, Burst 0.02 s, Enabled 0.025 s of every 0.1 s) spawn Max per pulse while earlier chunks live.
- Port rulings (`mcsm_particles`): one bucket per emitter; buckets draw after the scene's blended meshes, sprite buckets before streaks (smoke behind flame).
- Spawn shapes (0x7f06d0) [EXE; LOCAL `mcsm_particles` tests]: the volume is Spawn Volume Size/Offset (or the Extent Min/Max box, centre Min + size/2), × Effect Scale; the box scales its unit point by **half** the size (the × 0.5 sits in the box branch, 0x7f0cd7), the sphere and cylinder by the **whole** size. With t = counter/(Max − 1) and one sweep per axis `s_k(c) = t·Sweep_k·c·(1 − Rand_k) + rand·Sweep_k·c·Rand_k`: cylinder (0x7f0946) angle a = s_x(2π), height z = s_z(2) − 1, radius r = 1 − Thickness + Thickness·frac(s_y(1)) (linear, not area-uniform), point (r·sin a, r·cos a, z); sphere (0x7f0ac5) the same angle, polar angle acos(s_z(2) − 1), the unit direction (sin a·sin p, cos a·sin p, cos p) rescaled to r. The rand calls go angle, height, radius. fx_rainEmitter's 20 × 20 × 2 cylinder spawns over a 40 m disc, ±2 m high.
- Not modelled yet: the quad/rotation-3D geometry, affectors, smooth frame blending, camera-angle alpha.

## Font and world Text2 (S1) [EXE: research/2026-10-13/REPORT-text2-render.md (RT); LOCAL: `convertFont`, `layoutText` tests]

**`.font` (`Font`)** [LOCAL, 10/10 S1 fonts round-trip byte-exact]
- Members: `mName`, `mbUnicode`, `mHeight`, `mBase`, `mWiiScale`, `mFontScale`, `mGlyphInfo` (Map<u32 codepoint, GlyphInfo{mTexturePage, mChannel, mGlyph TRect (UV), mWidth, mHeight, mXOffset, mYOffset, mXAdvance}>), `mTexturePages` (embedded T3Textures, pixels consecutive in the async section), `mIsDistanceField`.
- Pages are T3Texture surface format 4 = A4R4G4B4: little-endian words, alpha in the top nibble.
- Different copies of a font name differ. The slice's winning `mojangBitmap_noFilter.font` is "Mojang Bitmap_72" (height 72, base 66, 2 pages, proportional advances); another archive holds a 72-page Unifont_74.
- The slice writes `fonts/<name>.json` (metrics, page size, glyph rows) and `fonts/<name>/<page>.png`.
- `mFontScale`, `mWiiScale` and `mChannel` are not read by Text2 [EXE RT §2.1].

**Text2 layout** (RT §3–4) is in layout pixels, y up:
- **Metrics:** glyph metrics × glyph scale (Text Glyph Scale or `^glyphScale^`); advance = mXAdvance × gs × Kerning.
- **Wrap and lines:**
  - Text Width × 100 is the wrap width (0 = none); the wrap is greedy at whitespace and fires at ≥.
  - Line height = (above − below) × Leading, with descents aligned to the smallest truncated descent; the page applies Leading again.
  - Horizontal 1/2/3 puts a line at x0 = 0 / −w/2 / −w; vertical 1/2/3 puts the block at y0 = 0 / H/2 / H.
- **Quads:**
  - top = y + H·gs − yo·gs; UVs are offset by half a texel.
  - The shadow is a copy at (+h, −h) px in Shadow Color, using texture alpha only. All shadows are drawn before all glyphs.
- **Markup:** `^tag:value^`, `^tag^`, `^^`, `\x`, `<image:dy>`.

**WorldXYZ (orientation 2)** (RT §2.3, §5):
- **Placement:** the mesh lies in the agent's local XY plane at `pos + rot·(Text Offset + the Selectable Extents snap)`, scaled by NonProp × Text Scale / Pixels Per World Unit. Any vertical alignment snaps the anchor to the middle, top or bottom of the Extents box.
- **Draw state:** Main_Alpha, alpha blend, z-test only with Depth Test, no z-write. Unlit, not fogged, × sExposure; Alpha Multiply in a constant.
- **Visibility:** `Runtime: Visible` and alpha × Alpha Multiply ≥ 1e-6 gate the draw.
- The vertex colour is UBYTE4N in RGBA order.

## Formerly unresolved type hashes (resolved 2026-10-10)

`ScriptEnum:<Name>` types contain a colon, which the exe-derived symbol table can't produce. They should be harvested from script and prop strings instead.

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

## Open

- The S1 version-CRC formula.
- S1 vertex slots 6/11/12 (meaning; 6 and 12 seen, carried as `_SLOT<n>`).
- S1 vertex colour byte order (U8N×4 as RGBA, or D3DCOLOR BGRA).
- How S1 applies the HDR lightmap scale.
- How S2 maps lightmap atlases to meshes (scene data).
- Whether S1's 18 non-homogeneous kind-3 values ever take effect (depends on the order values are added).
- **Interpolation:**
  - S1 skeletal data uses only tangent modes 2 and 1. SPV bone-samples: mode 2 ×10,032,023, mode 1 ×7,362 (6,087 of them on the last key). Kind-9/3 keys: mode 2 ×289,381, mode 1 ×187.
  - The spline modes 3/4 (0x83c6a0) don't occur in `.anm` clips. Chore `SkeletonPoseValue`s use all four (`narrative.md` "Chore").
  - Mode 1 appears mid-clip on 1,275 SPV samples and 27 keys. Clips play these LINEAR. [LOCAL, 2c review] **Now traced (0x83c6a0):** a mode-1 lo sample **holds** until the next sample, and a lo-2/hi-1 segment (the 6,087 last-key cases) is a reflected-end spline (T identical to linear, Q slightly off the slerp). Our clip converter diverges on both; the effect is single-frame holds at 30 fps. Open: bake STEP or spline segments in SP2c. [EXE; research/2026-10-13/REPORT-skeleton-pose-value.md §6]
- ~~Root mixer (0x693a10) vs pose update order on node 0.~~ **Resolved: the pose layer drives joint 0.** The full skeleton update (`SkeletonInstance` 0x692470) calls only the pose mixer (0x68e030). The root mixer (0x693a10) runs only on a root-only path (0x6939c0, when +0x54 is 0). On 223 character clips, the `#root` and pose root channels are identical at their keys. So the runtime evaluates joint 0 from the pose layer and keeps `#root` for root-only uses. `apps/render_proof` skips `#root`. [EXE; research/2026-10-10/sp3/REPORT-chores.md §10]
- Triangle-set and texture flag bits.
- ~~Which objects each per-caster shadow map holds~~ Traced 2026-10-16: only the caster itself (Shadows, "each map holds only its own caster").
- ~~**Sigge too dark at TownFair**~~ Fixed 2026-10-16: the look's own composer copy overwrote the game's rig (Light composer, above). [LOCAL; footage]
- ~~No render test of a posed character yet.~~ Jesse renders posed in `apps/render_proof` (`docs/reports/2026-10-10-sp2f-render-proof.md`).

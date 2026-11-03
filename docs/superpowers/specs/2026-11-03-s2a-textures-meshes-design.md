# S2a (first half): S2 textures and meshes

Status: implemented on its branch (see docs/areas/s2.md).
Part of the approved [S2 roadmap](2026-11-02-s2-roadmap-proposal.md) row S2a; it raises no product question.
Format facts: [textures](../../formats/telltale/visual/textures.md) and [meshes](../../formats/telltale/visual/meshes.md), sections "S2".
Probes: [`research/2026-11-03/s2a1/`](../../../research/2026-11-03/s2a1/).

## What the formats hold

**T3Texture, mVersion 9 (6,284 winning files).**
- S1's header with depth, array size, multisample, a 4-byte channel swizzle and array frame names added, and a sixth region field, the slice pitch.
- Layouts: 2D, cube (6 faces), 3D volume and 2D array.
- A region is one (face or array slice, mip) plane; a volume's single region per mip holds all its depth slices, `slicePitch` apart.
- Surface formats: DXT1, DXT5, RGBA8, ARGB8, A8, L8, RG8, RGBA16F and one 4-byte format 11 the exe's enum doesn't name (a 4 × 4 placeholder).
- The 1,984 type-37 lightmap atlases are DXT5 2D arrays of three slices; they are most of S2's 14 GB of pixels.

**D3DMesh, mVersion 45 (one file mVersion 46), with T3MeshData.**
- Materials are embedded PropertySets (internal resources) that hold their texture handles and a compiled `T3MaterialData`.
- T3MeshData has one LOD with default and shadow batches, the skinning palette (bone symbols), material entries, UV transforms and one vertex state.
- The vertex state names its attributes by semantic, format, set, buffer and offset; the payloads (U16 index buffers, then vertex buffers) fill the async section.
- Texture coordinate sets 0–3 are material UVs (quantised ones carry a scale and offset); set 5 (SN16, 0 to 1) is the lightmap UV, which the scene's `MeshSceneLightmapData` places in an atlas page; set 4 (SN16, −1 to 1) is probably Enlighten's.
- Blend indices point straight into the LOD's bone list; UN16 weights sum to 1.

## What we produce

The same kinds of files S1 produces, so the slicer, the loader and the look keep one path per kind.

**Textures:** `<stem>.png` (face or slice 0, mip 0, as stored) and `<stem>.json`, the S1 sidecar keys plus the S2 ones:
- `layout` (`2d`, `cube`, `3d`, `2dArray`), `depth`, `arraySize`, `layers`;
- each further layer (cube face, array slice or volume depth slice) as `<stem>.layer<k>.png`, and with mips `<stem>[.layer<k>].mip<j>.png`;
- `swizzle`, `colorMode`, `samplerState` (raw), `arrayFrameNames`, `version` 9;
- for formats a PNG can't hold (RGBA16F, format 11), a preview PNG plus the exact texels in `<stem>.bin` (`rawFile`, `rawFormat`).
- Pixels are stored channels; the swizzle and colour mode are carried for the look (S2d), not applied.

**Meshes:** one GLB per mesh, as S1:
- POSITION, NORMAL, TANGENT, TEXCOORD_n (contiguous, with `extras.uvSets` naming each `uv<set>`), COLOR_0/COLOR_1, and JOINTS_0/WEIGHTS_0 against a skeleton when one is given (rigs), with zero normals repaired as in S1;
- one primitive per default batch with a glTF material per mesh material: base colour from `Material - Diffuse Texture`, and in its extras every material property (keys named where the symbol table knows them, `T3MaterialData` as typed JSON) and the texture slots by key;
- the shadow batches as index accessors listed in `extras.shadowBatches` (no primitives, so a viewer draws each triangle once);
- in the mesh extras: the lightmap members (`mLightmapTexelAreaPerSurfaceArea`, UV generation type, texture size), bounds, the bone entries and the raw T3MeshData flags.
- Rigs (character skeleton plus meshes) take S2 meshes through the same rig builder.

**For later sub-projects:** the slice assembler must mount the episode's own sets, since later episodes ship re-baked copies of scene meshes that don't fit the scene's lightmap atlas.
S2d gets the lightmap UV set, the atlases with every slice and mip, the cube probes, the volumes, the swizzle and the compiled material data; S2h gets the Enlighten UV set; the slice assembler gets `mcsm convert` and the reader classes `TextureInfo` (S1 and S2) and `MeshS2`.

## Code

- `packages/telltale`: version-aware post codecs (S1's paths unchanged), `MeshS2`, `TextureInfo` gains the S2 fields; a registry can hold a second version of a class (D3DMesh v46, its T3MeshLOD).
- A minimal `T3MaterialData` tail codec so material PropertySets read; S2a's other half owns material conversion.
- `packages/mcsm_convert`: the S2 texture formats and layers, `convertMeshS2`, the rig builder generalised.
- `tools/mcsm convert` dispatches on the mesh version.

## How it is checked

- Every T3Texture and D3DMesh copy in all S2 archives reads, decodes and converts in memory (sweep by reading, nothing written); the treasure room's files are written and looked at.
- Every pixel format's decode is compared with a known-good decoder (ffmpeg's DDS decoder; IEEE half and float for the float formats).
- GLBs pass our validator and Khronos' glTF validator; a software render of a skinned character (posed by rotating joints) and of a lightmapped prop (diffuse, lightmap from the atlas through `MeshSceneLightmapData`, both) goes into `data/evidence/s2a1/` as side-by-sides.
- S1 stays byte-identical: the tests, and a reslice of the treehouse and ep101 diffed against the live slices.

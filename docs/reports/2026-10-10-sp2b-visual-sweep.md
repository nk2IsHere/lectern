# SP2b: S1 visual conversion sweep (2026-10-10)

`mcsm convert s1 --glob '*.<ext>'` was run over every winning S1 texture, mesh and skeleton (AOT build, 12 isolates). The output went to `/Volumes/external/mcsm-data/converted/s1/` (off-repo; game-derived).

| Class | Files | Converted | Failed | Output | Time |
|---|---:|---:|---:|---|---:|
| `.d3dtx` → PNG + JSON sidecar | 6,185 | 6,185 | 0 | `textures/`, 1.9 GB | 21.2 s |
| `.d3dmesh` → `.glb` | 20,131 | 20,131 | 0 | `meshes/`, 3.0 GB | 34.2 s (each GLB validated before it's written) |
| `.skl` → JSON | 314 | 314 | 0 | `skeletons/`, 39 MB | 0.5 s |

**Texture formats:**

| Format | Files |
|---|---:|
| 0x40 BC1 | 3,381 |
| 0x00 ARGB8 | 2,346 |
| 0x42 BC3 | 452 |
| 0x10 A8 | 5 |
| 0x11 L8 | 1 |

S1 has no 0x0A RGBA8 textures.

**Mesh texture references:** every one resolves to a converted PNG. No material falls back to a raw CRC.

## Validation

- **Self-validation:** `mcsm convert` runs our structural validator (`validateGltf`) on every GLB before writing it. A GLB that fails is recorded as a failure and not written. All 20,131 pass. The validator checks:
  - buffer and accessor bounds; no zero-count accessors or zero-length views;
  - index range, and joint range over every JOINTS_0 component;
  - no empty arrays;
  - contiguous indexed semantics;
  - unit normals; unit tangent xyz with w = ±1.
- **Khronos glTF-Validator 2.0.0-dev.3.10**, run uncapped (`maxIssues: 0`) over **all 20,131 GLBs**: **0 errors, 0 warnings.** Command: `research/2026-10-10/gltfval/validate-all.sh <meshes dir>`, dev-time only. The infos are expected:
  - `URI_GLB`: textures are external PNGs by design (D1).
  - `UNUSED_OBJECT`: lightmap/detail UV sets and `_SLOT<n>` attributes, which no core glTF material reads.
  - `UNUSED_MESH_TANGENT`: tangents are kept as stored.
  - `ACCESSOR_INDEX_TRIANGLE_DEGENERATE` (119): the source's own degenerate triangles, kept as authored.
  - `NODE_EMPTY` (37): empty source meshes become node-only GLBs.
  - `IMAGE_NPOT_DIMENSIONS` (5): source texture sizes.
- **An earlier sample run understated problems.** It covered 320 files with issues capped at 50, and the cap let infos crowd out errors. The final review's uncapped full run found 13 files with zero tangents (fixed below), which is why the full corpus is now the standard.
- **Visual checks:**
  - the treehouse lightmap `adv_forestTreehouse_meshesA_000` shows coherent baked-light charts;
  - Jesse's skin `skM1_jesse` is a correct character atlas;
  - the block `obj_blockClayOrange` has the right orange-brown, so the channel order is correct.

## Fixed during the sweep

- **A8 and L8 textures (0x10, 0x11):**
  - Previously unsupported, affecting 6 files: UI masks, alpha tiles and `smaa_search_lookup`.
  - A8 → white + alpha; L8 → grey, opaque.
- **Padded row pitch:** `smaa_search_lookup` is 66 px wide but stored with 68-byte rows. Uncompressed mips now honour the region pitch and drop the padding.
- **Sparse UV sets:**
  - 108 meshes have a detail UV (slot 10) but no lightmap UV (slot 9). This made TEXCOORD_0 + TEXCOORD_2, which glTF forbids.
  - UV sets are now numbered contiguously in slot order, with the mapping in mesh `extras.uvSets`.
  - `baseColorTexture.texCoord` follows uv0.
- **Zero normals:**
  - 477 meshes (8,953 vertices) store a (0,0,0) normal, mostly on degenerate triangles.
  - They're replaced by the area-weighted face normal of the triangles using the vertex, or +Y if all of those triangles are degenerate.
  - The count is in `extras.repairedZeroNormals`.
- **Zero tangents:**
  - 13 meshes store (0,0,0) tangents on 48 vertices; they were invalid glTF in the first sweep.
  - They're replaced by a unit vector perpendicular to the normal, keeping handedness, with the count in `extras.repairedZeroTangents`.
  - All other tangents are normalised.
- **Unmapped vertex slots:** slots 6 and 12 (UI meshes), and blend data in unskinned output, were dropped. They now travel as `_SLOT<n>` float attributes.
- **Skinning by referencing set:** joints come from the palette of the set that indexes each vertex. A vertex bound differently by two sets is a `TelltaleFormatError`. S1 never triggers either case (the invariant is in visual.md), but the 2d slice driver relies on the rule.
- **Tolerance:**
  - malformed meshes (index ≥ vertex count, a set past the index buffer, a slot overrunning its vertex) raise `TelltaleFormatError` in `MeshS1.fromMeta`;
  - any other per-file error (e.g. I/O) is recorded, not fatal to the run.
- **Empty and degenerate glTF entities** (fixed in Task 5, confirmed here):
  - empty source meshes → node-only GLB;
  - no empty arrays or zero-length buffer;
  - zero-weight joint slots → joint 0.

## Not covered by this sweep

- **The bulk `convert` writes meshes unskinned.** A mesh doesn't name its skeleton; that comes from the prop (`module_skeleton`). Skinned conversion is proven on Jesse (`mesh_gamedata_test`). Binding each character mesh to its skeleton belongs to the 2d scene walk and slice driver.
- **Scope:** S2 visuals (D3DMesh v45, T3Texture v9) and animations (plan 2c) aren't covered.

## Executor rulings (plan 2b)

Each ruling was made under delegated authority, with its cost if wrong.

- **Empty source meshes** (0 sets or vertices) → node-only GLB, since glTF meshes need ≥ 1 primitive. Cost: none.
- **Empty glTF entities:** omitted (leaf `children`, empty arrays, a zero-length BIN chunk). Cost: none.
- **Zero-weight joint slots** → joint 0. Cost: none.
- **A8 → white + alpha, L8 → grey opaque.** D3D9 would sample A8 as (0,0,0,a); the sidecar's `sourceFormat` lets the engine sample alpha only. Cost: re-export 5 files.
- **Padded row pitch:** dropped per row. Cost: none.
- **UV sets numbered contiguously** (deviates from the spec's fixed TEXCOORD_1/2; spec amended). The mapping is in `extras.uvSets`. Cost: sub-project 3 reads the mapping instead of fixed indices.
- **Zero normals** → area-weighted face normal (+Y if degenerate). Cost: slight shading difference on a few visible vertices versus the original's undefined `normalize(0)`.
- **Zero tangents** → unit vector ⟂ normal, handedness kept. Cost: the same class as zero normals, 48 vertices.
- **COLOR_0 byte order** (RGBA vs D3DCOLOR BGRA) is unverified and stays an open item in visual.md. Cost: R/B-swapped vertex tint on 385 meshes until it's checked.
- **Joint nodes are named via the symbol dictionary,** falling back to hex. Cost: 2c clips must use the same naming, or retargeting by name fails.
- **`MetaRawString` casts** in the mesh and texture views: no S1 file triggers them, and the catch-all would record one as a failure. Cost: one file fails loudly.

**Deferred minors:**
- The texture sidecar omits `mColorMode` and `mNormalMapFormat`, which sub-project 3's materials will need.
- Test gaps: a missing mip-0 region, an ARGB8 B,G,R,A swizzle unit test, and BC3's 6-alpha mode.

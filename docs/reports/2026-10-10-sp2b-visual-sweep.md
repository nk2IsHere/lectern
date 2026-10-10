# SP2b: S1 visual conversion sweep (2026-10-10)

`mcsm convert s1 --glob '*.<ext>'` was run over every winning S1 texture, mesh and skeleton (AOT build, 12 isolates). The output went to `/Volumes/external/mcsm-data/converted/s1/` (off-repo; game-derived).

| Class | Files | Converted | Failed | Output | Time |
|---|---:|---:|---:|---|---:|
| `.d3dtx` → PNG + JSON sidecar | 6,185 | 6,185 | 0 | `textures/`, 1.9 GB | 21.2 s |
| `.d3dmesh` → `.glb` | 20,131 | 20,131 | 0 | `meshes/`, 3.0 GB | 10.3 s |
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

- **Our structural validator** (`validateGltf`) passes all 20,131 GLBs with 0 problems. It checks:
  - buffer and accessor bounds, index range and joint range;
  - no empty arrays;
  - contiguous indexed semantics;
  - unit normals.
- **Khronos glTF-Validator** (dev-time only, `scratchpad/gltfval`) was run on:
  - 320 random GLBs;
  - Jesse's five skinned parts;
  - the treehouse.

  Result: **0 errors, 0 warnings.** The remaining infos are expected:
  - `URI_GLB`: textures are external PNGs by design (D1).
  - `UNUSED_OBJECT`: lightmap and detail UV sets, which no core glTF material slot reads; sub-project 3's `.fmat` will use them.
  - `UNUSED_MESH_TANGENT`: tangents are kept as stored.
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
- **Empty and degenerate glTF entities** (fixed in Task 5, confirmed here):
  - empty source meshes → node-only GLB;
  - no empty arrays or zero-length buffer;
  - zero-weight joint slots → joint 0.

## Not covered by this sweep

- **The bulk `convert` writes meshes unskinned.** A mesh doesn't name its skeleton; that comes from the prop (`module_skeleton`). Skinned conversion is proven on Jesse (`mesh_gamedata_test`). Binding each character mesh to its skeleton belongs to the 2d scene walk and slice driver.
- **Scope:** S2 visuals (D3DMesh v45, T3Texture v9) and animations (plan 2c) aren't covered.

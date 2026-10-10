# Visual formats: research report (2026-10-10)

> **Provenance.** This is a research agent's report. The full field-by-field layouts were folded into `docs/formats/visual.md`, which is the authoritative copy. This file keeps the method, the evidence and the sources that the doc doesn't repeat.
>
> Scripts are in `research/2026-10-10/visual/`. Sweep outputs and disassembly excerpts derived from the game are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/visual/`.

## Method

Files were picked at random from the winning copies of both seasons and streamed through `mcsm cat`. Nothing was extracted to disk.

Throwaway Python readers parsed them with block-exact checks: every `u32` block size had to land exactly at the end of its block, and every section had to be consumed completely.

**S2 verification:** member lists from TelltaleToolKit `data/versiondb/global.vdb.json`, fed through the MSV6 version-CRC formula, reproduce our files' CRCs for every visual class (`visual/solve_s2.py`).

**S1 verification:** no variant of the formula reproduced S1's CRCs (it failed even on Vector2 `2a8cd6ac`). S1 layouts therefore rest on exact parsing alone.

**Executables:** `GameApp.exe` (PE32) and `Minecraft2.exe` (PE32+) were disassembled with Xcode `llvm-objdump`. The RTTI and vtable finder is `visual/pe.py`. Every conclusion drawn from machine code was cross-checked against data.

## Evidence

| Asset | What was checked | Result |
|---|---|---|
| S1 meshes | 400 + 500 random, plus 3 with local-transform palettes | All parse exactly; debug and async sections empty; mVersion 18; index format 101 |
| S1 bounding boxes | 500 meshes | Stored min = vertex min. Stored max = max(vertex max, 0): 318 exact, 182 clamped |
| S1 vertex slot 7 (tangent) | | Present in 12 of 12 meshes that use a normal map (slot 2) |
| S1 vertex slot 8 (toon smooth normal) | | Present in 4 of 4 meshes whose triangle-set flags have 0x300000 |
| S1 vertex slot 5 (colour) | | Present in 17 of 17 meshes whose flags have 0x20000 or 0x400 |
| S1 normals | | Length 1 ± 6e-6 |
| S1 blend indices | `skM1_jesse_dirt`, `skM1_jesse_legs` | Value is 3 × palette index (values 0..45 in steps of 3) |
| S1 bind pose | Jesse | Head vertices span y 1.506–2.008; head joint at y ≈ 1.54 |
| UV orientation | `skM1_jesse_legs` | Vertex height vs v: r = −0.97. Lowest vertices sample grey (shoes), highest blue (overalls), so no V flip |
| S2 meshes | 401 (400 random + the one v46 file) | Default section and async section consumed exactly |
| S2 bounding boxes | 401 meshes | Equal to the vertex bounds |
| S2 indices | 401 meshes | All below the vertex count; default batches sum to index buffer 0 |
| S2 materials | 964 embedded PropertySets | 950 parse; 14 use a light-model enum value the reader doesn't handle |
| S2 UV dequantisation | | /65535 error 0.0002 vs /65536 error 0.0005 |
| Textures | 250 per season | All 617 S1 regions and 846 S2 regions match the size computed from format, dimensions and mip; mips smallest first in 250/250 per season |
| Texture example | `adv_forestTreehouse_meshesA_000.d3dtx` | 684×1084, DXT1, 1 mip, type 17, HDR scale 1.6. Region 370,728 B = 171·271·8, pitch 1368. Decodes to a coherent lightmap atlas |
| Skeletons | all 314 S1 and 268 S2 | Parent index < own index; parent name matches mParentName. Jesse: 53 bones, 49 resolved via TTK `hashdb/BoneNames.txt` |
| Animations | 600 per season | All parse (S1 after fixing a parser bug on empty animations) |
| S1 compressed keys | 132 values | Layout ends exactly on the buffer size; with Q = Q_prev ⊗ ΔQ, \|q\| stays within 4.8e-7 of 1 |
| S2 compressed keys | 271 values in 300 files | Value stream consumed exactly; \|q\| − 1 ≤ 5e-15; bones resolve 42/42 (Jesse/Enderman vs `skM1_jesse201.skl`) and 18/18 (creeper vs `skM0_creeper201.skl`); decoded leg motion is smooth |
| Normalised translations | uncompressed and both compressed formats | Hold in all three. Example: leg_L stored (0.998, 0.02, 0.059) vs rest (0.132, 0.003, 0.008) |

## Code locations in the executables

**S1 `CompressedSkeletonPoseKeys`** (`GameApp.exe`):

| Item | Address |
|---|---|
| vtable | 0xc436cc |
| Deserialiser | 0x843510 |
| Pose evaluation | 0x843910 |

Applying the disassembly's w term literally does not keep quaternions at unit length. Combining as previous ⊗ delta does.

**S2 `CompressedSkeletonPoseKeys2`** (`Minecraft2.exe`):

| Item | Address |
|---|---|
| vtable | 0x140c83dc0 |
| Evaluation | 0x14068acc0 |

TTL's header struct for this type is wrong: the time field is an f32 scale and the bone count is a u16. TTK only has a header struct, marked "TODO: Test this type".

A web search found no public decoder for either format.

## Sources (pinned)

**TTL**, base `https://github.com/LucasSaragosa/TelltaleToolLib/blob/ecf45ba32f272161af24d6098c6260f309210cc7/ToolLibrary/`:

| File | Lines |
|---|---|
| Meta.cpp | L550-627, L1551-1640, L1673-1710 |
| Types/DCArray.h | L51-101 |
| LegacyTypes/D3DMeshLegacy.h | L13-325 |
| Types/D3DMesh.h | L156-250, L340-470, L576-700 |
| T3/T3EffectCache.h | L202-250, L1658-1727, L2111-2350 |
| Types/T3Texture.h | L120-160, L495-590 |
| Types/PropertySet.h | L242-440 |
| Types/Animation.h | L59-235 |
| Types/AnimatedValueInterface.h | L34-170, L346-490 |
| Types/KeyframedValue.h | L286-292 |

**TTK**, base `https://github.com/iMrShadow/TelltaleToolKit/blob/07447b60c7ce473210b44350bb1d6031ebc14d8d/`:
- `data/versiondb/global.vdb.json` and the Minecraft version lists
- `data/hashdb/BoneNames.txt`, `data/hashdb/PropertySet-Keys.txt`
- `src/TelltaleToolKit/T3Types/Textures/T3Types/T3SurfaceFormat.cs`, `TextureType.cs`

**Telltale-Editor:** `Dev/Scripts/Game/Common/Animation.lua` covers only older Telltale compressed key formats.

## Open

See the "Open" section of `docs/formats/visual.md`.

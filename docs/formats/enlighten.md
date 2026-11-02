# Enlighten data (`.enl`, S2)

Season 2 ships Geomerics Enlighten real-time GI precompute output for 30 scenes as `.enl` files (244,052,196 bytes in total) [LOCAL]. The Enlighten SDK compiled into Minecraft2.exe is version **3.05.r** (path `f:\buildserver\releases\3.05.r\distribution\enlighten\…` in the exe's strings) [EXE]. Tags: [LOCAL] = seen in all 30 files; [EXE 0x…] = from Minecraft2.exe disassembly (run-time VAs, base 0x140000000; docs/formats/engine-api.md "S2 exe"); [EMU] = Minecraft2.exe's own code run on the shipped data in a CPU emulator (`research/2026-11-02/s2h2/enl_emu.py`); [ORACLE] = the S2 Wine oracle; [SRC] = public Enlighten material used only as a naming hint.

Reader: `research/2026-11-02/s2h1/enl_reader.py` (stdlib Python, `python3 -I enl_reader.py <dir>`) checks every fact below on every file and prints a structure summary. On the 30 files: 0 failures; 91 systems, 20 probe sets, 2,744,196 input points, 157,376 clusters, 1,891,184 output texels (1,502,200 of them valid), 812,292 probes [LOCAL, `data/evidence/s2h1/enl_summary.txt`].

## Layers

1. **MSV6 meta stream** (metastream-and-files.md) with root class `EnlightenData`. Class table of every file: `EnlightenData` 0x74608a93, `EnlightenSignature` 0xd18e0754, `EnlightenSystemData` 0xaeab153c, `Symbol` 0xb539b0ff, and `EnlightenProbeData` 0xc2d2f80f in the 20 files that have probe sets. No debug or async section [LOCAL].
2. **Telltale wrapper classes**, serialised as normal meta members (below).
3. **Enlighten objects**, each stored as one length-prefixed blob: the object's C++ struct image followed by its data blocks.

## Telltale classes

Members as registered by the exe (name, in-memory offset, type) [EXE 0x1403dac40, 0x1403dae20, 0x1401f19c0, 0x1401f1900]; file encoding [LOCAL].

| Class | Member | Offset | On disk |
|---|---|---|---|
| EnlightenData | mSignature | +0x00 | EnlightenSignature, blocked (u32 block size 20) |
| | mName | +0x10 | String, blocked (u32 size, u32 length, bytes): the file name, e.g. `adv_beaconTownOutskirts.enl` |
| | mSystemData | +0x38 | DCArray<EnlightenSystemData>, blocked (u32 size, u32 count, elements) |
| | mProbeData | +0x60 | DCArray<EnlightenProbeData>, blocked |
| EnlightenSignature | mSignature | +0x00 | u64 (a per-file value, e.g. 0xfffffff651757d60) |
| | mMagicNumber | +0x08 | u32, always 0x29384756 (the loader 0x1403d3dc0 rejects other values at 0x1403d3ec7) |
| | mVersion | +0x0c | u32, always 2 |
| EnlightenSystemData (0x70 bytes in memory) | mName | +0x00 | Symbol (u64), not blocked |
| | mEnvTileName | +0x08 | Symbol, always 0 |
| | mRadSystemCore | +0x30 | blob |
| | mInputWorkspace | +0x40 | blob |
| | mClusterAlbedoWorkspaceMaterial | +0x50 | blob |
| | mPrecomputedVisibility | +0x60 | blob |
| EnlightenProbeData | mEnvTileName | +0x00 | Symbol, always 0 |
| | mRadProbeSetCore | +0x10 | blob |

A **blob** on disk is a u32 block size (= length + 8), a u32 length and the bytes; in memory it is {pointer, int length} [LOCAL; EXE 0x1401e4b80 reads `[blob]`, `[blob+8]`].

**Load fix-up** [EXE]: the post-serialise operation (meta op 0x4a: 0x1401e4c80 for systems, 0x1401e4d00 for probe sets) points the struct image's data-block pointers at the bytes after the header and stores the object pointers in the wrapper: system +0x10 RadSystemCore (0x1401f9740), +0x18 InputWorkspace (0x1401f9590), +0x20 ClusterAlbedoWorkspaceMaterialData (inline in 0x1401e4b80), +0x28 PrecomputedVisibilityData (no pointers; kept only if `GetPrecomputedVisibilityDataSize` equals the blob length); probe data +0x08 RadProbeSetCore (0x1401f9640). Each fix-up walks the block records in order: a block whose length is > 0 starts at the next **16-byte boundary** after the previous end (the first after the header), an empty block gets a null pointer; the blob must end exactly there or at the next 16-byte boundary, otherwise the object pointer is null. The stale pointers in the files are 64-bit addresses from the precompute machine (0x1fd…, 0x21c…).

**Data block record** (16 bytes; Enlighten's `RadDataBlock` [SRC: name from the exe's messages]): u64 pointer, u32 length, u16 type, u16 flag. The flag is 1 in every RadSystemCore, InputWorkspace and probe-set record and 0 in ClusterAlbedo's [LOCAL]; SolveIrradianceTask picks one of two solver paths on RadiosityPrecomp's flag (`cmp word [core+0x3e], 0` at 0x140b17309) [EXE].

**System names.** The 91 systems use only four name Symbols, each always paired with the same GUID: 0x0681a5938583b4eb ↔ GUID (0, 0xa5d6e6bd), 0x483037649ccc8dc1 ↔ (1, 0x5dc808aa), 0x18ed7c11783b4e46 ↔ (2, 0x03525615), 0x829e1c11cda8da5d ↔ (3, 0xa7a7c2f5) [LOCAL]. The same Symbols appear in the scenes' agent data (e.g. after `adv_beaconTownOutskirts201_meshesAFoliageTrees` and `obj_waterfallSingleBeaconTownOutskirtsA` in adv_beaconTownOutskirts.scene), so meshes name the system they belong to [LOCAL]. The strings are not resolved: no string in the S2 scenes, props or exe, nor ~100k guessed names, hashes to them.

## Enlighten objects

A system's four blobs all carry the system GUID (two u64s); the reader checks they agree [LOCAL]. Offsets are within the blob.

### RadSystemCore (blob 1)

Header 0x70 bytes, block records at +0x30, +0x40, +0x50, +0x60 [EXE 0x1401f9740].

| Offset | Field | Notes |
|---|---|---|
| +0x00 | GUID | 16 bytes |
| +0x10 | output width | = RadiosityPrecomp u16 +0x10 [EXE 0x140b0c7b0] |
| +0x14 | output height | = RadiosityPrecomp u16 +0x12 [EXE 0x140b0c7b0] |
| +0x18 | ? | 80–256 seen |
| +0x1c | solve workspace bytes | the solve job allocates this much for SolveIrradianceTask [EXE 0x1401f9156] |
| +0x20 | valid output pixels | = RadiosityPrecomp +0x18 [EXE 0x140b0c7b0]; ≤ width × height [LOCAL] |
| +0x24 | ? | always 16 |
| +0x28 | has directional data (byte) | SolveIrradianceTask errors "Directional Irradiance output was requested, but system has no precomputed directional data" when 0 [EXE 0x140b17318]; 1 in all 91 systems |
| +0x2c | ? | always 0 |
| +0x30 | block type 1, **RadiosityPrecomp** | magic `GESG` (0x47534547), version 0x25 at +4 [EXE 0x140b0c7b0]; +8 = segment count N (CalcRequiredPersistentDataSize = N·4 + 8, 0x140b14250); +0xc = M, the input workspaces the solve reads (GetInputWorkspaceListLength 0x140b18460; 5 or 6); u16 +0x10/+0x12 = output size; u16 +0x14/+0x16 ?; +0x18 = valid pixels; +0x1c = valid pixels / 4. Layout below, "The irradiance solve" |
| +0x40 | (empty) | |
| +0x50 | block type 27, **ResamplingData** | magic `GERD`, version 2 (validator 0x140b0c8a0); +8 = the input workspace's cluster count C, +0xc = RadiosityPrecomp's N + 1 [LOCAL]; the bounce update reads it ("The bounce" below) [EXE 0x140b0f920] |
| +0x60 | (empty) | |

### InputWorkspace (blob 2)

Header 0x50 bytes, block records at +0x10, +0x20, +0x30, +0x40 [EXE 0x1401f9590].

| Record | Type | Contents |
|---|---|---|
| +0x10 | 4, **InputWorkspacePrecomp** | below [EXE 0x140b0c530] |
| +0x20 | 15, **ProjectedPointData** | always empty (type set, length 0); when present it would start with 0x83642912, version 1 [EXE 0x140b0c530] |
| +0x30 | 22 | u32 cluster count, 12 bytes, then 16 bytes per cluster (float4; probably the cluster normal) [LOCAL] |
| +0x40 | 23 | u32 cluster count, 12 bytes, then 32 bytes per cluster (two float4, the first with w = 1.0: probably position and extent) [LOCAL] |

InputWorkspacePrecomp, offsets from the block start:

| Offset | Field | Source |
|---|---|---|
| +0x00 | bounding box: min float3 + pad, max float3 + pad | [LOCAL] |
| +0x20 | magic `GEIW` (0x57494547) | [EXE 0x140b0c530] |
| +0x24 | input point ("duster") count | GetNumberOfPointsInInputWorkspace [EXE 0x140b15740]; light visibility for most light types is 1 bit per point, rounded to 4 bytes [EXE 0x140b14160] |
| +0x28 | cluster count | bounce / incident-lighting buffers are 16 (fp32) or 8 (fp16) bytes per cluster + 0x20 [EXE 0x140b13fb0, 0x140b14030]; albedo buffer 4 bytes per cluster + 0x20 [EXE 0x140b0a710] |
| +0x2c | clusters + GEDG's second count | [LOCAL] |
| +0x30 | offset of point positions | always 0x50: 4 bytes per point, u8 x, y, z, pad [EXE 0x140b155a0] |
| +0x34 | offset of per-cluster boxes | 32 bytes per cluster: min float4, max float4; a point is min + (max − min) · q / 255 (constant 1/255 at 0x140c5c568) [EXE 0x140b155a0] |
| +0x38 | offset of the 32-cluster group boxes | light culling only [EXE 0x1401e6b00] |
| +0x3c | offset of a table | not used by input lighting |
| +0x40 | offset of each cluster's first point group | C + 1 u32; point groups are 16 bytes from +0x30 ("Input lighting" below) [EXE 0x1401e7213] |
| +0x44 | offset of the `GEDG` sub-block | [EXE 0x140b140e4, 0x140b155a6] |

The `GEDG` sub-block: magic, u32 (12 in all files), u32 cluster count, u32 a second count K, then one u8 per cluster = the number of 4-point groups the cluster owns (positions are read four at a time; the counts sum to points / 4) [EXE 0x140b155a0; LOCAL]. The input lighting buffer holds clusters + 1 + K entries of 16 or 8 bytes, + 0x20 [EXE 0x140b140b0].

### ClusterAlbedoWorkspaceMaterialData (blob 3)

Header 0x30 bytes: GUID, then block records at +0x10 and +0x20 [EXE 0x1401e4b80, 0x140b0a780, 0x140b0a860]. A system GUID equal to the global "invalid" GUID is rejected.

| Record | Type | Contents |
|---|---|---|
| +0x10 | 6, **ClusterMaterials** | u32 own length; +4 = entry count E (CalcDynamicMaterialWorkspaceSize = E · 0x70 + 0x20, 0x140b0a780); +8 = cluster count (= the input workspace's) [LOCAL]; +0xc ?; then offsets 0x30… of its tables [LOCAL] |
| +0x20 | 8, **MaterialGuids** | u32 own length; +0x24 = GUID count (CalcMaterialGuidsLookupWorkspaceSize = count · 8, 0x140b0a860) |

### PrecomputedVisibilityData (blob 4)

Flat, no data blocks [EXE 0x140b0c6b0, 0x140b24e20; LOCAL]:

| Offset | Field |
|---|---|
| +0x00 | magic `GEVS` (0x53564547) |
| +0x04 | version 4 |
| +0x08 | system GUID |
| +0x18 | 27 in all files |
| +0x1c | kind: 4 in all files; 8 = data usable for cube maps (the validator's cube-map check) |
| +0x20, +0x24 | 876, 320 in all files |
| +0x28 + +0x2c | total size (GetPrecomputedVisibilityDataSize); +0x2c is 1196 in all files |
| +0x30… | 219, 4, 27, 875, then a u16 table (0, 1, 8, 21, 40, 65, …) identical in all files |

### RadProbeSetCore (probe sets)

Header 0xd0 bytes, block records at +0x80, +0x90, +0xa0, +0xb0, +0xc0 [EXE 0x1401f9640].

| Offset | Field |
|---|---|
| +0x00 | GUID (a random 128-bit value, unlike the systems') |
| +0x10 | probe count |
| +0x14 | `RadProbeSetMetaData::m_NumProbesOutput` (equal to +0x10 in all files): the solve output must be m_NumProbesOutput × (4 for L1 or 9 for L2 SH coefficients) × 3 channels × 4 bytes (fp32) or × 1 byte (u8, L1 only) [EXE 0x140b16ee0] |
| +0x18 … +0x30 | 4, 0, 64, 544, 4164, ?, 2 [LOCAL] |
| +0x40 | four float4 rows: an origin (w = 1) and three axis extents (w = 1) — the probe volume's box [LOCAL] |
| +0x80 | (empty) |
| +0x90 | type 24, **EntireProbeSetPrecomp**: magic `GESH`, version 0x27 [EXE 0x140b174f0, 0x140b16f4c]; +8 count, +0xc = 5 |
| +0xa0 | (empty) — type 17 would be octree data (IsOctreeProbeSet 0x140b15840); no shipped probe set is an octree [LOCAL] |
| +0xb0, +0xc0 | (empty) |

The SH order is not stored: the caller of SolveEntireProbeSetTask chooses L1 (4) or L2 (9) [EXE 0x140b16fd9].

## Per-scene notes [LOCAL]

- 30 files, 1–4 systems each; 20 have one probe set, 10 none (adv_beaconTownOutskirts, adv_caveWondersMined, adv_caveWondersTunnels, adv_mushroomIsland, adv_rivalTown, adv_rivalTownTreasureRoom, both seaTempleInterior and both previouslyOnSeaTempleInterior copies).
- The four previouslyOn files are copies of their scene's file, mName included (adv_previouslyOnCaveWonders201.enl still says `adv_caveWonders.enl`); only 116–129 bytes of stale pointers differ.
- Output sizes range from 8×12 (adv_underneathRomeoChallenge) to 408×368 (adv_underneathXaraTown).

## The runtime in Minecraft2.exe

How the exe uses the data each frame (agent s2h1, 2026-11-02). [EXE] = disassembly; [ORACLE] = the S2 Wine oracle (harness + gdb through 64-bit winedbg, `research/2026-11-02/s2h1/oracle/`). Evidence: `data/evidence/s2h1/oracle/`.

### Objects

The SDK calls are standard Enlighten 3 ones; names come from the exe's own error strings and allocation tags [EXE].

- **RenderEnlightenSystem** (0x88 bytes, refcounted at +0), built per system by 0x1401e24e0 (RenderEnlighten.cpp):
  - +0x10: the loaded system (its RadSystemCore, InputWorkspace, ClusterAlbedo and visibility pointers at +0x10..+0x28, above).
  - Buffers, each tagged with its size expression:
    - +0x18: incident lighting buffer, "ilbSize" (0x140b14030 / 0x140b14ca0).
    - +0x20: input lighting buffer, "lightingBufferSize" (0x140b140b0 / 0x140b14d30). It starts with a 0x20-byte header: system index, GUID, cluster count at +0x10, total size at +0x14, precision at +0x1c (0 = fp32 rgba). Then clusters + 1 + K float4 entries [ORACLE].
    - +0x28: dynamic material workspace (0x140b0ad90).
    - +0x30: precomputed-visibility workspace, "visWorkspaceSize" (0x140b141f0 / 0x140b14db0).
    - +0x38, +0x40, +0x48: albedo, emissive and transparency buffers (0x140b0ac90, 0x140b0ae00, 0x140b0af00).
    - +0x50: bounce buffer, "bbSize" (0x140b13fb0 / 0x140b14c10).
    - +0x68: persistent solver data (0x140b14250: RadiosityPrecomp count × 4 + 8, 128-byte aligned).
  - +0x58: the **EnlightenTexture**, a T3Texture.
  - +0x60: a GPU buffer of the input points: 32 bytes each, position float4 then normal float4, from GetInputWorkspacePositionArray / NormalArray. The count is GetNumberOfPointsInInputWorkspace, kept at +0x84 (0x1401e22e0).
  - +0x80: material GUID count.
  - At creation every material is set to a default albedo, emissive 0 and transparency 1, and the three material buffers are initialised (0x140b0c140…0x140b0c440).
- **Telltale meta members of the settings** [EXE]:
  - `EnlightenModule::EnlightenSystemSettings` (0x1402efdc0): mSystemId, mEnlightenLightingMode +0x28, mEnlightenUpdateMethod +0x2c, mEnlightenQuality +0x3c.
  - `MeshSceneEnlightenData` (0x1402f98f0), one per mesh in the scene agents' `Render Scene Enlighten Data`: mSystemName (Symbol) +0, mUVTransform +8, mFlags +0x18 (`eMeshSceneEnlightenFlag_ProbeLit` = 1). So a mesh names its system by the Symbols above, and its UV transform places it in that system's output.

### Per frame

1. **Where:** the main thread's frame (0x1401271f0) → 0x140127710 → 0x1401278a0 → 0x140130ea0 → the scene's render build 0x1403d4800, which calls the **Enlighten update 0x1401e3280** near its end (call at 0x1403d65d5) [EXE]. Breakpoints there hit only on the main thread [ORACLE].
2. **Light gather** (0x1401e3280):
   - It loops over the scene's render lights: records of 0x270 bytes at scene+0x1748, count at +0x1860.
   - It keeps a light only when all of these hold: its Enlighten flags (`[light+0xf8] & 7 == 7`), the group mask, a colour-times-intensity luminance above 0, and an intensity threshold. Each kept light becomes a 0x150-byte record [EXE].
   - Observed rule [ORACLE, adv_beaconTownOutskirts and adv_rivalTown]: **only lights with `EnvLight - Mobility` 2 (Moveable) and `EnvLight - Enlighten Intensity` above 0 are gathered.**
     - Static (0) and Stationary (1) torch fills with Enlighten Intensity 1 are left out.
     - The Moveable sun with Enlighten Intensity 0 is left out.
     - Mobility values: Static 0, Stationary 1, Moveable 2 [EXE 0x1402f45f0]. Defaults from module_env_light.prop: Mobility 1, Enlighten Intensity 1.0, Type 0 [LOCAL].
3. **Enlighten light structs** (0x1401eeff0) [ORACLE, gdb]:
   - The Telltale light becomes an SDK light struct: u32 type, u32 0x7f00, 8 bytes, then data.
   - **Point (type 1, Telltale Type 0):**
     - +0x10 position float4;
     - +0x20 colour float4;
     - +0x34 radius;
     - +0x38 a pointer to a 16-float falloff table. Its values are 0, 0, 0.287, 0.510, 0.646, 0.735 … 1.0 for `EnvLight - Distance Falloff` default.
   - **Directional (type 2, Telltale Type 2):**
     - +0x10 direction;
     - +0x20 colour;
     - +0x30 −1, 0x10, 1;
     - +0x40… one pointer per system to that system's input lighting buffer.
   - **Colour** = `EnvLight - Intensity` × `EnvLight - Enlighten Intensity` × colour^2.2, so it is linear. Seen: the sun (1, 0.8196, 0.0824) at intensity 1 → (1, 0.6455, 0.0041); the Rival Town sun (1, 0.9098, 0.7765) × 1.2 → (1.2, 0.9747, 0.6878).
   - Workspace sizes per SDK light type, from the input job: 0 → 0x400, 1 → 0x1a0, 2 → 0x50, 3 → 0x80, 4 → 0x200, 5 → 0x460 [EXE 0x1401f8e43].
4. **Visibility:**
   - For a light that casts shadows (record +0x10/+0x18), the GPU pass "Enlighten Dusters \"<light>\"" (0x1401e53a0, called at 0x1401e40ea) runs `ComputeEnlightenMakeDusters.fx`: `CS_EnlightenMakeDusters_Directional` / `_Point` / `_Spot`. Its buffers are `sBufferDusterData` (the input-point buffer) and `sBufferDusterVisibility`, and it registers completion callbacks (0x1401e4fc0, 0x1401e4fe0) [EXE]. That it shadow-tests the input points against the light's shadow map and reads the result back is INFERRED from the names and buffers.
   - 0x140b160b0 uses the InputWorkspace and the PrecomputedVisibility (`GEVS`) for directional visibility [EXE].
5. **Jobs** on the engine's job threads [EXE vtables 0x140c5c508 / 0x140c5c528 / 0x140c5c548; ORACLE: their breakpoints hit on threads other than the main one]. Per frame there is one input job and one solve job per system, and one job per probe set:
   - **EnlightenInputLightingJob** (run 0x1401f8ba0):
     - Queued dynamic-material changes (0x30-byte entries; kind 0 albedo 0x140b0ca30, 1 emissive 0x140b0cb50, 2 transparency 0x140b0cc70).
     - Then the material buffer updates (0x140b0cd90 / 0x140b0d680 / 0x140b0d750).
     - Then **DoDirectInputLighting** (0x1401e5d20; error string "DoDirectInputLighting - invalid DirectInputLightingParameters"), timed with QueryPerformanceCounter.
     - Then 0x1401ef900, which adds the bounce (constant 0.9 × 4 at 0x140c5c5b0 in its parameters).
   - **EnlightenSolveIrradianceJob** (run 0x1401f9040):
     - Gets the input lighting buffers of the systems this one depends on (GetInputWorkspaceListLength 0x140b18460, filled by 0x140b18560).
     - Calls **SolveIrradianceTask** 0x140b17230 with output format 6, RGBM scale 0.125 (0x3e000000) and the output and directional pointers.
     - Then 0x140b15970 (the bounce update) with the bounce buffer +0x50.
     - SolveIrradianceTask runs with denormals flushed (`_controlfp(0x01000000, 0x03000000)` at 0x140b17299, restored at 0x140b173de) and picks one of four kernels: 0x140b25540/0x140b25560 with directional output, 0x140b267a0/0x140b267b0 without, by the RadiosityPrecomp flag.
   - **EnlightenSolveProbeSetJob** (run 0x1401f9290): **SolveEntireProbeSetTask** 0x140b16ee0, output into the RenderEnlightenProbeSet (+0x28, count +0x30). The SH-order argument is set at 0x1401f9353.
6. **Output:**
   - In the update, the solve job gets a write pointer straight into the EnlightenTexture's upload memory: 0x14018cf60(…, texture +0x58, width, height, 2, surface format 0xa = RGBA8, 1, 1) at 0x1401e47f2, which fills job +0x88 (data), +0xa8 (row pitch) and +0xac (slice size).
   - The texture has **two slices**: slice 0 is irradiance, slice 1 directional irradiance.
   - Both are **RGBM** with a range of 8: value = rgb/255 · a/255 · 8. Black is (0, 0, 0, 1); the neutral direction is 0x7f7f7f7f.
   - The job clears both slices first [EXE 0x1401f914d; ORACLE byte dumps].
7. **Shader side** (names in the parameter table 0x14045c440): `Sampler_sEnlightenMap`, `sEnlightenUVTransform`, `sLightEnvEnlightenIntensity`, `sLightCinEnlightenIntensity`, `sLightCinEnlightenSaturation`. The last two come from the light rigs' `CinRig - Enlighten Intensity` / `Saturation`, 1 and 1 on every Outskirts rig. How the material shaders use them belongs to the S2 look trace.
8. **Lua:**
   - `RenderEnlighten(b)` (0x1404e0f50) sets render feature 11's disabled bit (0x140174290). In Rival Town, Enlighten off takes the bounce off the buildings in the next frames [ORACLE].
   - `RenderEnlightenTexture(b)` / `RenderLightmaps(b)` write flags 0x14110fe41 / 0x14110fe40, which no code reads by a RIP-relative address [EXE].
   - Light properties changed from Lua (AgentSetProperty `EnvLight - Enlighten Intensity`) reach the next frame's gather [ORACLE].

### What changes in play [ORACLE, 2026-11-02, S2 Wine oracle at a fixed 1/30 s]

| Scene (Ep201 debug start) | Systems solved per frame | Lights gathered | Output |
|---|---|---|---|
| adv_beaconTownOutskirts, cs_Enter_11 5–9 s | 4 (24×24, 80×88, 92×90, 220×206), every frame | 1: `light_fxheckmouthFlash` (point, intensity 15, radius 3, at y −51.9, toggled by `fx_heckmouthSwirlFlasher`) | **all zero**: input lighting buffers and both slices are black in every frame dumped, with the flash on or off. `RenderEnlighten(false)` leaves the frames unchanged (only shadow noise, 0.02–0.3 % of pixels > 8 levels) at cutscene times 10–32.5 s |
| same, after `AgentSetProperty("light_ENV_D_Key", "EnvLight - Enlighten Intensity", 1)` | 4 | 2 (+ the sun, directional) | the next frame's input lighting is non-zero; the outputs fill in over about 5 frames as the bounce feeds back (lit texels 0.41 → 0.82 → 0.88 in the 24×24 system, 0.02 → 0.45 → 0.69 → 0.71 in the 220×206 one) and are unchanged from frame 7 on (`data/evidence/s2h1/oracle/gdb6`) |
| adv_caveWondersTunnels, 3 s in | 2 (64×64, 228×200) | 0 | all zero |
| adv_rivalTown, 5 s in | 3 (68×74, 84×68, 392×374) | 1: `light_ENV_D_Key` (Moveable directional, intensity 1.2, Enlighten 1) | **lit**: mean irradiance (0.07, 0.06, 0.04), max 4.96, 86 % of the big system's texels; identical in consecutive frames (the sun doesn't move); Enlighten off darkens the buildings' bounce-lit faces (7.3 % of pixels > 8 levels, mean +3.5/+2.9/+1.6), characters unchanged (`s2/frames/s6/sbs_rivaltown_on_off_diff.png`) |

**Moveable lights with Enlighten Intensity above 0 across the 30 Enlighten scenes** (`research/2026-11-02/s2h1/scene_lights.py`, an approximate name match, `data/evidence/s2h1/scene_lights.txt`):
- Most of the 30 scenes have none or one or two.
- Typical kinds: carried torches (`obj_torch_Jesse` and the like), lightning flashes (adv_underneathTower, 8 spot lights at Enlighten 0.25), the Rival Town sun, golem/pressure-plate lights (adv_underneathRomeoChallenge: 14), glove glows and action spots.
- So the GI is dynamic where it matters: moving and flashing lights re-light the bounce from frame to frame.

## The per-frame maths (agent s2h2, 2026-11-02)

How the jobs compute, traced from the code the shipped data runs (coverage of every system of the 30 files in the emulator) and checked against the oracle's whole-state dumps of adv_rivalTown (`research/2026-11-02/s2h2/oracle/state.gdb`, evidence `data/evidence/s2h2/oracle/{A,B,C,D,P0,P1}`). The port, `packages/mcsm_enlighten` (Rust crate `native/`), reproduces it in plain IEEE single precision (docs/memory/feedback-middleware-math.md): the exe's few `rcpps`/`rsqrtps` estimates (RGBM encode, the bounce weight sum, the incident average, the light falloff) are exact divisions and square roots there, which is why port and exe differ by an RGBM step in a handful of bytes.

### Buffers [EXE 0x140b13c20, 0x140b13e80, 0x1401e8050; ORACLE]

- Incident lighting and bounce buffers: 0x20-byte header (the input workspace GUID, cluster count at +0x10, a light hash at +0x14/+0x18 that DoDirectInputLighting compares to skip unchanged frames, precision at +0x1c), then one float4 per cluster.
- Input lighting buffer: same header (size at +0x14), then clusters + 1 + K float4. Lane 3 of a cluster entry is not light but the mean absolute RGB change since the last frame; the solve drops it.
- Material buffers, built per cluster from the dynamic material workspace: albedo RGBA8 (RGB squared on use, alpha linear), emissive 4 × IEEE half, transparency u8. Rival Town's: albedo 0xba,0xba,0xba,0xff for the default material (0.75^2.2 as RenderEnlightenSystem sets it) and 29 distinct values in the big system (the game sets per-material albedo at load), emissive mostly 0 with alpha 1.0, transparency 0 [ORACLE].

### Lights as the input job takes them [EXE 0x1401e3280, 0x1401eeff0, 0x140b15270, 0x1401ebef0, 0x1401ecdd0]

| SDK type | Telltale `EnvLight - Type` | struct |
|---|---|---|
| 0 spot | 1 | +0x10 position, +0x20 direction (normalised), +0x30 colour, +0x40 inner radius (0), +0x44 radius, +0x48 outer and +0x4c inner cone angle (full, radians), +0x50 falloff table pointer; 0x60 bytes |
| 1 point | 0 | +0x10 position, +0x20 colour, +0x30 inner radius (0), +0x34 radius, +0x38 falloff table pointer |
| 2 directional | 2 | +0x10 direction pointing away from the light (−light direction), +0x20 colour, +0x30 all ones (the visibility is one byte per cluster) |

- Colour (w = 1) = `EnvLight - Intensity` × `EnvLight - Enlighten Intensity` × colour^2.2 (0x1401f0370 with powf 0x140b50f90).
- Falloff table, GenerateUnrealCompatibleLightFalloffTable (0x140b15270): entry i = (1 − min(x_i², 1))^e for e = `EnvLight - Distance Falloff`; the exe stores x_i (0x140da2210) and they are x_i² = (15 − i)/(14 i), x_0 = x_1 = 1. e = 2 squares, e = 1 keeps, else powf.
- The job's internal records (0x1a0 bytes point, 0x400 spot, 0x50 directional) expand the table to 17 pairs (t_i, t_i+1) and add k = 1/(radius − inner radius).

### Input lighting: DoDirectInputLighting [EXE 0x1401e5d20; ORACLE A/B/C]

- Each cluster owns a run of point groups (InputWorkspacePrecomp +0x40). A group is 16 bytes: dword k holds point k's x, y, z as bytes in the cluster's box (min + (max − min)/255 · b, box at +0x34) and in byte 3 component k of the group's normal, n = 1 − b/127.
- Per group and light, four points: directional = max(0, n·L) × (visibility byte/255) (all four lanes equal); point = max(0, n·(P − pos)/d) × falloff, falloff = table at f = (15/14)/(u² + 1/14) clamped to [0, 16] and interpolated, u = max(0, d − inner)·k; spot = the point's terms × the cone table at index trunc(clamp((dir·(P − pos)/d)/step + 1 − outer_cos/step, 0, 32)) (33 entries: 0, then ((x − outer)/(inner − outer))² for x = outer + (i − 1)·step < inner_cos, else 1; step = max((1 − outer_cos)/31, 0.001), cosines of half angles). Per-point visibility bits mask the lanes. The four lanes × 0.25 are summed and × the colour.
- The groups' sums are averaged over the cluster's group count. Clusters whose box w words match (one normal for all groups) evaluate directional lights once; only-directional scenes skip the per-group loop. Lights are culled per 32-cluster group and per cluster box (sphere/box, normal cone), which only skips zero terms.

### The bounce add and the tree entries [EXE 0x1401ef900 → 0x1401e8050, 0x140b14e50; ORACLE]

- Cluster entry = ((bounce × 0.9) + incident) × albedo + emissive, lane 3 = mean |old − new| over RGB.
- `GEDG` (+8 C, +0xc K, +0x10 C bytes of group counts, then K child counts, then one weight byte per child): K extra entries, each (1/255) Σ child × weight over consecutive earlier entries (children are read in order from entry 0, so later entries aggregate earlier ones); the last entry is zero.

### The irradiance solve [EXE 0x140b17230 → 0x140b25540 → 0x140b18600, 0x140b18400 → 0x140b17710; ORACLE A/B/C; EMU]

The shipped data takes one kernel: directional output requested, RadiosityPrecomp flag 1, and the plain SSE path (an FMA4 path exists for CPUs that report FMA4; the oracle's Zen 3 doesn't). FTZ/DAZ is set around it.

`GESG` after the header: N 32-byte segment descriptors (u16 A pixels, u16 B pixels with directional output = the first B, u16 C, u16 D — both 0 in all 91 systems, u16 E inputs, u8 nibble shift, u16 F, i32 data offset from the descriptor), then M input workspace GUIDs, M u32 entry counts (ILB entries − 1; a buffer whose count differs is ignored) padded to 4, then one neighbour-mask byte per 2×2 output block. A segment's data: E u16 gather weights, E u32 ILB entry indices (4-aligned), M u16 per-workspace counts, B rows × E direction bytes (16-aligned after the index area), A rows × ⌈E/2⌉ bytes of 4-bit weights, then (4-aligned) u16 x, u16 y per pixel and 4 bytes of normal per directional pixel.

- Gather: input k = ILB entry × (w16 × 6.7817872e-08) from the workspaces in GUID order, padded to 16 with zeros, regrouped into 4-lane R, G, B and luminance (0.2126 R + 0.7152 G + 0.0722 B) of entries (0,2,4,6), (1,3,5,7), …
- Each pixel: Σ input × (nibble)² per channel (entry e weight = nibble e % 2 of byte e / 2); directional pixels also Σ luminance × nibble² × basis[direction byte] (256 float4 at 0x140daae00, entry 0 = (0, 0, 0, 1)).
- Output RGB = max(0, sum) × 0.125, encoded RGBM: m = ceil(255 · max(r, g, b, 1e-6))/255, texel = (round(255·r/m), …, round(255·m)), saturated. Black is (0, 0, 0, 1); texels no segment writes stay as the job cleared them (0).
- Directional pixels: D = sum / max(D.w, 0.001); block value (D.xyz × 0.5 + 0.5, max(0.5, (n·D.xyz + 1)/2)) for the pixel's 2×2 block (last write wins). The writer upsamples each written block to its four texels with 9/16, 3/16, 3/16, 1/16 from the neighbours the mask byte names (bits 1 left, 2 right, 4 up, 8 down, 0x10 up-left, 0x20 down-left, 0x40 up-right, 0x80 down-right; a missing one is extrapolated, e.g. up-left = up + left − centre), clamps to [0, 1] and truncates ×255.
- The persistent data (N floats + a hash of the input list's pointers + the scale) only feeds a convergence early-out that the job disables (threshold −1); every segment is solved every frame and its float set to −1.

### The bounce [EXE 0x140b15970 → 0x140b0f920; ORACLE]

ResamplingData: after the header, C u16 sample counts, then (from +0x20 + 2·align8(C)) 8-byte samples u16 x, u16 y, f32 weight. A cluster's bounce = Σ w × (RGBM-decoded irradiance texel, 1) / Σ w, the sum stopping once Σ w passes 1.0. It reads the bytes just written, so the bounce carries the encoding's rounding.

### The probe solve [EXE 0x140b16ee0 → 0x140b11f00; EMU]

The probe set job asks for L1 (4 coefficients) in fp32. `GESH`: +8 N segments, +0xc M; 16-byte descriptors from +0x10 (u16 P probes, u16 E inputs, u16 F, i32 offset); M GUIDs and M counts after them as in `GESG`. A segment's data: E u16 weights, E u32 indices (4-aligned), M u16 counts, at 4·(E + F) + 14 bytes after the indices P rows of ⌈E/2⌉ nibble bytes, then P rows of E direction bytes, then (4-aligned) the probes' output indices. Probe SH per channel = Σ input channel × nibble² × SH basis[direction byte] (256 float4 at 0x140da3280), written as R, G, B × 4 floats.

### Directional visibility [EXE 0x140b160b0 → 0x140b252a0; EMU]

For a shadowed directional light the update computes one byte per cluster from `GEVS` and the light's +0x10 vector (negated, normalised):
- Grid: `GEVS` +0x38 = rows (27); +0x40 u16 first direction of each row, +0xc0 u16 directions per row (1, 7, 13, … 53 … 1; 875 in all). Row t = acos(y)·(rows − 1)/π, ring position u = atan2(z, −x)/(2π) + 0.5 × the row's count; the two rows around t and the two ring neighbours in each (wrapping) give four directions with bilinear weights, truncated ×255 into bytes, the first set to 255 minus the other three.
- Tiles: directions come in tiles of +0x34 (4); tile t's data runs from `GEVS` + +0x2c + offset[t] (u32 offsets at +0x24; the last ends at +0x28), run-length coded (a byte c ≤ 0x7f copies c bytes, c > 0x7f repeats the next byte c − 0x80 times). Per direction ⌈clusters/4⌉ bytes of 2-bit levels (+0x1c kind 4).
- Cluster byte = Σ level × weight / 3.
The port (`src/vis.rs`) gives the oracle's bytes exactly for every Rival Town cluster at the frames dumped; spot and point shadows come from the GPU duster pass and are not modelled.

### Acceptance (port vs oracle) [ORACLE]

| Stage | Rival Town result |
|---|---|
| loader | all 30 files field for field with `enl_reader.py` (`examples/enl_dump.rs`) |
| input lighting (lights, visibility, materials, bounce of frame N−1 → incident, ILB) | within 4e-4 relative (the exe's 12-bit reciprocal for the group average) for the sun, the sun at 0.5 and a point light added |
| solve (ILB → RGBM) | systems 0 and 1 byte-equal; the 392×374 system ±1 in 1–4 bytes |
| bounce (RGBM → bounce buffer) | within 2.2e-7 relative |
| directional visibility (GEVS → bytes) | byte-equal, all three systems, four frames |
| chain over the 8 frames after the sun's Enlighten Intensity 1 → 0.5 (our own bounce, and our own visibility) | every frame within 1 RGBM step, mean irradiance converging 0.0602 → 0.0478 with the exe's |
| spot light (rivalTown D) | input lighting within 3e-4 relative; the exe's falloff tables equal ours |
| probes (adv_caveWonders) | bit-equal to the exe's code run in the emulator on random input lighting; against the oracle (run P0, as loaded) bit-equal, but the scene's only gathered light reaches no probe, so those outputs are zero |

The dumps of the biggest system's output are sometimes taken while its job still runs (directional slice still zero, the bounce not yet updated); the tests skip those frames.

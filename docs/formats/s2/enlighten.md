# Enlighten (`.enl` and the exe's per-frame GI, S2)

Season 2 ships Geomerics Enlighten real-time GI precompute output for 30 scenes as `.enl` files, 244,052,196 bytes in total. [LOCAL]
The Enlighten SDK compiled into Minecraft2.exe is version 3.05.r: the exe's strings hold the path `f:\buildserver\releases\3.05.r\distribution\enlighten\…`. [EXE2]
Addresses are Minecraft2.exe run-time addresses (base 0x140000000, see the [legend](../README.md)).
SDK names come from the exe's own error strings and allocation tags; public Enlighten material was used only as a naming hint. [EXE2] [SRC Enlighten SDK names]
`[LOCAL enl_reader]` facts are checked on all 30 files by the research reader; `[LOCAL enl_emu]` facts come from running Minecraft2.exe's own Enlighten code on the shipped data in a CPU emulator, which covers every system of the 30 files.

The 30 files hold 91 systems, 20 probe sets, 2,744,196 input points, 157,376 clusters, 1,891,184 output texels (1,502,200 of them valid) and 812,292 probes. [LOCAL enl_reader]

## Layers

1. An MSV6 meta stream ([archives](../telltale/archives.md)) with root class `EnlightenData`. [LOCAL enl_reader]
2. Telltale wrapper classes, serialised as normal meta members (below). [LOCAL enl_reader]
3. Enlighten objects, each stored as one length-prefixed blob: the object's C++ struct image followed by its data blocks. [LOCAL enl_reader]

Every file's class table is `EnlightenData` 0x74608a93, `EnlightenSignature` 0xd18e0754, `EnlightenSystemData` 0xaeab153c, `Symbol` 0xb539b0ff, and `EnlightenProbeData` 0xc2d2f80f in the 20 files that have probe sets. [LOCAL enl_reader]
No file has a debug or async section. [LOCAL enl_reader]

## Telltale classes

Members as the exe registers them (name, in-memory offset, type). [EXE2 0x1403dac40, 0x1403dae20, 0x1401f19c0, 0x1401f1900]
The file encoding is from the files. [LOCAL enl_reader]

| Class | Member | Offset | On disk |
|---|---|---|---|
| EnlightenData | mSignature | +0x00 | EnlightenSignature, blocked (u32 block size 20) |
| | mName | +0x10 | String, blocked (u32 size, u32 length, bytes): the file name, e.g. `adv_beaconTownOutskirts.enl` |
| | mSystemData | +0x38 | DCArray<EnlightenSystemData>, blocked (u32 size, u32 count, elements) |
| | mProbeData | +0x60 | DCArray<EnlightenProbeData>, blocked |
| EnlightenSignature | mSignature | +0x00 | u64, a per-file value such as 0xfffffff651757d60 |
| | mMagicNumber | +0x08 | u32, always 0x29384756 |
| | mVersion | +0x0c | u32, always 2 |
| EnlightenSystemData (0x70 bytes in memory) | mName | +0x00 | Symbol (u64), not blocked |
| | mEnvTileName | +0x08 | Symbol, always 0 |
| | mRadSystemCore | +0x30 | blob |
| | mInputWorkspace | +0x40 | blob |
| | mClusterAlbedoWorkspaceMaterial | +0x50 | blob |
| | mPrecomputedVisibility | +0x60 | blob |
| EnlightenProbeData | mEnvTileName | +0x00 | Symbol, always 0 |
| | mRadProbeSetCore | +0x10 | blob |

- The loader rejects a magic number other than 0x29384756. [EXE2 0x1403d3dc0, 0x1403d3ec7]
- A blob on disk is a u32 block size (length + 8), a u32 length and the bytes. [LOCAL enl_reader]
- In memory a blob is {pointer, int length}: the cluster albedo fix-up reads `[blob]` and `[blob+8]`. [EXE2 0x1401e4b80]

### Pointer fixing at load [EXE2 0x1401e4c80, 0x1401e4d00]

- The post-serialise operation (meta op 0x4a: 0x1401e4c80 for systems, 0x1401e4d00 for probe sets) points each struct image's data-block pointers at the bytes after its header and stores the object pointers in the wrapper.
- System +0x10 holds the RadSystemCore. [EXE2 0x1401f9740]
- System +0x18 holds the InputWorkspace. [EXE2 0x1401f9590]
- System +0x20 holds the ClusterAlbedoWorkspaceMaterialData, fixed up inline. [EXE2 0x1401e4b80]
- System +0x28 holds the PrecomputedVisibilityData, which has no pointers and is kept only if `GetPrecomputedVisibilityDataSize` equals the blob length.
- Probe data +0x08 holds the RadProbeSetCore. [EXE2 0x1401f9640]
- Each fix-up walks the block records in order: a block whose length is above 0 starts at the next 16-byte boundary after the previous end (the first one after the header), and an empty block gets a null pointer.
- The blob must end exactly there or at the next 16-byte boundary; otherwise the object pointer is null.
- The stale pointers in the files are 64-bit addresses from the precompute machine (0x1fd…, 0x21c…). [LOCAL enl_reader]

### Data block record

- A record is 16 bytes: u64 pointer, u32 length, u16 type, u16 flag; the SDK calls it `RadDataBlock`. [SRC Enlighten SDK names]
- The flag is 1 in every RadSystemCore, InputWorkspace and probe-set record and 0 in ClusterAlbedo's. [LOCAL enl_reader]
- SolveIrradianceTask picks one of two solver paths on RadiosityPrecomp's flag (`cmp word [core+0x3e], 0`). [EXE2 0x140b17309]

### System names [LOCAL]

- The 91 systems use only four name Symbols, each always paired with the same GUID: 0x0681a5938583b4eb ↔ GUID (0, 0xa5d6e6bd), 0x483037649ccc8dc1 ↔ (1, 0x5dc808aa), 0x18ed7c11783b4e46 ↔ (2, 0x03525615), 0x829e1c11cda8da5d ↔ (3, 0xa7a7c2f5).
- The same Symbols appear in the scenes' agent data (after `adv_beaconTownOutskirts201_meshesAFoliageTrees` and `obj_waterfallSingleBeaconTownOutskirtsA` in adv_beaconTownOutskirts.scene), so meshes name the system they belong to.
- The strings are not resolved: no string in the S2 scenes, props or exe, nor about 100k guessed names, hashes to them.

## Enlighten objects

A system's four blobs all carry the system GUID (two u64s) at their start, and they agree. [LOCAL enl_reader]
Offsets below are within the blob.

### RadSystemCore (blob 1)

The header is 0x70 bytes, with block records at +0x30, +0x40, +0x50 and +0x60. [EXE2 0x1401f9740]

| Offset | Field | Notes |
|---|---|---|
| +0x00 | GUID | 16 bytes |
| +0x10 | output width | = RadiosityPrecomp u16 +0x10 [EXE2 0x140b0c7b0] |
| +0x14 | output height | = RadiosityPrecomp u16 +0x12 [EXE2 0x140b0c7b0] |
| +0x18 | ? | 80–256 seen [LOCAL enl_reader] |
| +0x1c | solve workspace bytes | the solve job allocates this much for SolveIrradianceTask [EXE2 0x1401f9156] |
| +0x20 | valid output pixels | = RadiosityPrecomp +0x18 [EXE2 0x140b0c7b0]; at most width × height [LOCAL enl_reader] |
| +0x24 | ? | always 16 [LOCAL enl_reader] |
| +0x28 | has directional data (byte) | 1 in all 91 systems [LOCAL enl_reader]; when 0 SolveIrradianceTask fails with "Directional Irradiance output was requested, but system has no precomputed directional data" [EXE2 0x140b17318] |
| +0x2c | ? | always 0 [LOCAL enl_reader] |
| +0x30 | block type 1, RadiosityPrecomp | magic `GESG` (0x47534547), version 0x25 at +4 [EXE2 0x140b0c7b0]; layout in "The irradiance solve" |
| +0x40 | (empty) | |
| +0x50 | block type 27, ResamplingData | magic `GERD` (0x44524547), version 2 [EXE2 0x140b0c8a0]; layout in "The bounce" |
| +0x60 | (empty) | |

- RadiosityPrecomp +8 is the segment count N; CalcRequiredPersistentDataSize is N·4 + 8. [EXE2 0x140b14250]
- RadiosityPrecomp +0xc is M, the number of input workspaces the solve reads (GetInputWorkspaceListLength), 5 or 6 in the shipped data. [EXE2 0x140b18460] [LOCAL enl_reader]
- SolveIrradianceTask places its next workspace area at align16(M · 8). [EXE2 0x140b172f6]
- RadiosityPrecomp u16 +0x10/+0x12 is the output size, u16 +0x14/+0x16 unknown, +0x18 the valid pixels and +0x1c the valid pixels / 4. [LOCAL enl_reader]
- The exe's only `GERD` check is the ResamplingData validator (signature 0x44524547, version 2). [EXE2 0x140b0c8a0]
- ResamplingData +8 is the input workspace's cluster count C and +0xc is RadiosityPrecomp's N + 1. [LOCAL enl_reader]

### InputWorkspace (blob 2)

The header is 0x50 bytes, with block records at +0x10, +0x20, +0x30 and +0x40. [EXE2 0x1401f9590]

| Record | Type | Contents |
|---|---|---|
| +0x10 | 4, InputWorkspacePrecomp | below [EXE2 0x140b0c530] |
| +0x20 | 15, ProjectedPointData | always empty (type set, length 0) [LOCAL enl_reader]; when present it would start with 0x83642912, version 1 [EXE2 0x140b0c530] |
| +0x30 | 22 | u32 cluster count, 12 bytes, then 16 bytes per cluster (float4, probably the cluster normal) [LOCAL enl_reader] |
| +0x40 | 23 | u32 cluster count, 12 bytes, then 32 bytes per cluster (two float4, the first with w = 1.0, probably position and extent) [LOCAL enl_reader] |

InputWorkspacePrecomp, offsets from the block start:

| Offset | Field | Source |
|---|---|---|
| +0x00 | bounding box: min float3 + pad, max float3 + pad | [LOCAL enl_reader] |
| +0x20 | magic `GEIW` (0x57494547) | [EXE2 0x140b0c530] |
| +0x24 | input point ("duster") count (GetNumberOfPointsInInputWorkspace) | [EXE2 0x140b15740] |
| +0x28 | cluster count | [EXE2 0x140b13fb0, 0x140b14030] |
| +0x2c | clusters + GEDG's second count | [LOCAL enl_reader] |
| +0x30 | offset of the point groups, always 0x50 | [EXE2 0x140b155a0] |
| +0x34 | offset of the per-cluster boxes: 32 bytes per cluster, min float4, max float4 | [EXE2 0x140b155a0] |
| +0x38 | offset of the 32-cluster group boxes, used only for light culling | [EXE2 0x1401e6b00] |
| +0x3c | offset of a table that input lighting doesn't use | [EXE2 0x1401e5d20] |
| +0x40 | offset of each cluster's first point group: C + 1 u32 | [EXE2 0x1401e7213] |
| +0x44 | offset of the `GEDG` sub-block | [EXE2 0x140b140e4, 0x140b155a6] |

- Light visibility for most light types is 1 bit per point, rounded up to 4 bytes. [EXE2 0x140b14160]
- The bounce and incident-lighting buffers are 16 (fp32) or 8 (fp16) bytes per cluster, + 0x20. [EXE2 0x140b13fb0, 0x140b14030]
- The albedo buffer is 4 bytes per cluster, + 0x20. [EXE2 0x140b0a710]
- A point is min + (max − min) · q / 255 within its cluster's box, with the constant 1/255 at 0x140c5c568. [EXE2 0x140b155a0]
- The `GEDG` sub-block holds its magic, a u32 (12 in all files), the cluster count, a second count K, then one u8 per cluster: the number of 4-point groups the cluster owns, which sum to points / 4. [EXE2 0x140b155a0] [LOCAL enl_reader]
- The input lighting buffer holds clusters + 1 + K entries of 16 or 8 bytes, + 0x20 (CalcInputLightingBufferSize). [EXE2 0x140b140b0]
- The cluster boxes' w words hold the packed normal bytes; they are equal when every group of the cluster has the same normal. [EXE2 0x1401e5d20]

### ClusterAlbedoWorkspaceMaterialData (blob 3)

The header is 0x30 bytes: the GUID, then block records at +0x10 and +0x20. [EXE2 0x1401e4b80, 0x140b0a780, 0x140b0a860]
A system GUID equal to the global "invalid" GUID is rejected. [EXE2 0x1401e4b80]

| Record | Type | Contents |
|---|---|---|
| +0x10 | 6, ClusterMaterials | u32 own length; +4 the entry count E; +8 the cluster count (the input workspace's) [LOCAL enl_reader]; +0xc ?; then the offsets 0x30… of its tables [LOCAL enl_reader] |
| +0x20 | 8, MaterialGuids | u32 own length; +0x24 the GUID count |

- CalcDynamicMaterialWorkspaceSize is E · 0x70 + 0x20. [EXE2 0x140b0a780]
- CalcMaterialGuidsLookupWorkspaceSize is the GUID count · 8. [EXE2 0x140b0a860]

### PrecomputedVisibilityData (blob 4)

The blob is flat, with no data blocks. [EXE2 0x140b0c6b0, 0x140b24e20] [LOCAL enl_reader]

| Offset | Field |
|---|---|
| +0x00 | magic `GEVS` (0x53564547) |
| +0x04 | version 4 |
| +0x08 | system GUID |
| +0x18 | 27 in all files |
| +0x1c | kind: 4 in all files (2 bits per cluster); 8 = data usable for cube maps (the validator's cube-map check) |
| +0x20, +0x24 | 876, 320 in all files; +0x24 is the offset of the tiles' u32 data offsets |
| +0x28 + +0x2c | the total size (GetPrecomputedVisibilityDataSize); +0x28 is the tile data's length, +0x2c (1196 in all files) its offset |
| +0x30… | 219 (the tile count), 4 (directions per tile), 27 (grid rows), 875, then a u16 table (0, 1, 8, 21, 40, 65, …) identical in all files |

How the update reads it is in "Directional visibility".

### RadProbeSetCore (probe sets)

The header is 0xd0 bytes, with block records at +0x80, +0x90, +0xa0, +0xb0 and +0xc0. [EXE2 0x1401f9640]

| Offset | Field |
|---|---|
| +0x00 | GUID (a random 128-bit value, unlike the systems') |
| +0x10 | probe count |
| +0x14 | `RadProbeSetMetaData::m_NumProbesOutput`, equal to +0x10 in all files [LOCAL enl_reader] |
| +0x18 … +0x30 | 4, 0, 64, 544, 4164, ?, 2 [LOCAL enl_reader] |
| +0x40 | four float4 rows: an origin (w = 1) and three axis extents (w = 1), the probe volume's box [LOCAL enl_reader] |
| +0x80 | (empty) |
| +0x90 | type 24, EntireProbeSetPrecomp: magic `GESH`, version 0x27 [EXE2 0x140b174f0, 0x140b16f4c]; +8 count, +0xc = 5 |
| +0xa0 | (empty); type 17 would be octree data (IsOctreeProbeSet) [EXE2 0x140b15840] |
| +0xb0, +0xc0 | (empty) |

- The solve output must be m_NumProbesOutput × (4 for L1 or 9 for L2 SH coefficients) × 3 channels × 4 bytes (fp32), or × 1 byte (u8, L1 only). [EXE2 0x140b16ee0]
- No shipped probe set is an octree. [LOCAL enl_reader]
- The SH order is not stored: the caller of SolveEntireProbeSetTask chooses L1 (4) or L2 (9). [EXE2 0x140b16fd9]

## Per-scene notes [LOCAL enl_reader]

- The 30 files hold 1–4 systems each; 20 have one probe set and 10 none (adv_beaconTownOutskirts, adv_caveWondersMined, adv_caveWondersTunnels, adv_mushroomIsland, adv_rivalTown, adv_rivalTownTreasureRoom, both seaTempleInterior and both previouslyOnSeaTempleInterior copies).
- The four previouslyOn files are copies of their scene's file, mName included (adv_previouslyOnCaveWonders201.enl still says `adv_caveWonders.enl`); only 116–129 bytes of stale pointers differ.
- Output sizes range from 8×12 (adv_underneathRomeoChallenge) to 408×368 (adv_underneathXaraTown).

## The runtime

### Where the data comes from [EXE2 0x1403d3dc0, 0x140101b30]

- When a scene loads, the exe takes the scene handle's name, replaces its extension with `enl` (the string at 0x140c9e2ec) and loads that `EnlightenData`: `adv_rivalTown.scene` → `adv_rivalTown.enl`.
- No scene file names its `.enl`; a scene whose `.enl` is missing, or whose signature magic or version is wrong, has no Enlighten (scene +0xd0 stays null).
- Each system then becomes a RenderEnlightenSystem (0x1401e2bd0 → 0x1401e2f30 → 0x1401e24e0), and each probe set a RenderEnlightenProbeSet with an output of m_NumProbesOutput × 48 bytes (L1, fp32). [EXE2 0x1401e2bd0, 0x1401e2f30]
- The slicer follows the same rule ([slice](../port/slice.md) "Enlighten").

### RenderEnlightenSystem [EXE2 0x1401e24e0]

- RenderEnlighten.cpp builds one RenderEnlightenSystem per system: 0x88 bytes, refcounted at +0.
- +0x10 is the loaded system, with its RadSystemCore, InputWorkspace, ClusterAlbedo and visibility pointers at +0x10..+0x28.
- +0x18 is the incident lighting buffer, "ilbSize". [EXE2 0x140b14030, 0x140b14ca0]
- +0x20 is the input lighting buffer, "lightingBufferSize". [EXE2 0x140b140b0, 0x140b14d30]
- +0x28 is the dynamic material workspace. [EXE2 0x140b0ad90]
- +0x30 is the precomputed-visibility workspace, "visWorkspaceSize". [EXE2 0x140b141f0, 0x140b14db0]
- +0x38, +0x40 and +0x48 are the albedo, emissive and transparency buffers. [EXE2 0x140b0ac90, 0x140b0ae00, 0x140b0af00]
- +0x50 is the bounce buffer, "bbSize". [EXE2 0x140b13fb0, 0x140b14c10]
- +0x68 is the persistent solver data: RadiosityPrecomp's count × 4 + 8, 128-byte aligned. [EXE2 0x140b14250]
- +0x58 is the EnlightenTexture, a T3Texture.
- +0x60 is a GPU buffer of the input points, 32 bytes each (position float4, then normal float4), from GetInputWorkspacePositionArray and NormalArray; its count, GetNumberOfPointsInInputWorkspace, is kept at +0x84. [EXE2 0x1401e22e0]
- +0x80 is the material GUID count.
- At creation every material is set to a default albedo, emissive 0 and transparency 1, and the three material buffers are initialised. [EXE2 0x140b0c140, 0x140b0c440]

### Settings and mesh data [EXE2]

- `EnlightenModule::EnlightenSystemSettings` registers mSystemId, mEnlightenLightingMode +0x28, mEnlightenUpdateMethod +0x2c and mEnlightenQuality +0x3c. [EXE2 0x1402efdc0]
- `MeshSceneEnlightenData`, one per mesh in the scene agents' `Render Scene Enlighten Data`, registers mSystemName (Symbol) +0, mUVTransform +8 and mFlags +0x18 (`eMeshSceneEnlightenFlag_ProbeLit` = 1). [EXE2 0x1402f98f0]
- The property holds one `MeshSceneEnlightenData` per mesh agent, not an array, in all 68 S2 scenes that have one; probe-lit meshes have flag 1 and some of them system Symbol 0. [LOCAL every S2 scene]
- So a mesh names its system by the Symbols above, and its UV transform places it in that system's output.
- The UV set is texture coordinate set 4: the Mesh vertex shaders with ENL_TEXTURE read TEXCOORD4 and write `uv4 · sEnlightenUVTransform.xy + sEnlightenUVTransform.zw` (BufferObject float offset 40), which the program without the feature lacks. [LOCAL dxbc_disasm.py, Shaders_mem vs 9 against vs 0]
- In the data, set 4 through mUVTransform lands on texels the solve writes for 97 % of the vertices of Rival Town's and Cave Wonders' Enlighten meshes, and its vertices' normals agree with the precompute's pixel normals for 42 % and 74 % of them, against 18–19 % for the lightmap set 5 and 20–26 % for set 0 (chance for blocky geometry). [LOCAL packages/mcsm_enlighten/tool/uv_check.dart]

### Where it runs

- The main thread's frame (0x1401271f0) → 0x140127710 → 0x1401278a0 → 0x140130ea0 → the scene's render build 0x1403d4800 calls the Enlighten update 0x1401e3280 near its end, at 0x1403d65d5. [EXE2 0x1401271f0, 0x1403d65d5]
- The build calls the update only for a scene with Enlighten data (scene +0xd0) and only while render feature 11 is both supported by the quality level's feature mask and not disabled (`[features + 0x10] & 0x800`, the bit `RenderEnlighten(false)` sets); otherwise no lights are gathered and no jobs run, so the solve's state stays as it was. [EXE2 0x1403d6597, 0x140173930]
- A frame RenderDelay holds runs no render step, so no update and no draws ([frame](frame.md) "Held frames").
- Breakpoints in the update hit only on the main thread. [ORACLE2 adv_beaconTownOutskirts]
- The input lighting, solve and probe jobs run on the engine's job threads, with vtables 0x140c5c508, 0x140c5c528 and 0x140c5c548. [EXE2 0x140c5c508, 0x140c5c528, 0x140c5c548]
- Their breakpoints hit on threads other than the main one. [ORACLE2 adv_beaconTownOutskirts]
- Per frame there is one input job and one solve job per system, and one job per probe set; every system's input job runs before the solve jobs, which read the input lighting of the systems they depend on. [EXE2 0x1401e3280]

### Light gather [EXE2 0x1401e3280]

- The update loops over the scene's render light list: point and spot records of 0x270 bytes at +0x1748 of the scene's render data (count +0x1860); each holds the light at +0 and a copy of its block (light +0x50) from +0x50, so record and light offsets agree.
- The list holds the scene's point and spot EnvLights that are not Static, are shown and are active at the light quality level (+4 of the render data, 0 in the oracle's runs); disabled ones stay in it. [ORACLE2 adv_caveWonders gather]
- Directional lights are in a second list (0x100-byte records at +0x1740, count +0x185c), built in the same pass, whose records also keep the quality level's internal flags at +0xd0. [EXE2 0x1403d5663, 0x1403d569e]
- Mobility values are Static 0, Stationary 1, Moveable 2 (light +0x54); Cave Wonders' 30 Stationary and Moveable point and spot lights were in the list and its nine Static ones not. [EXE2 0x1402f45f0] [ORACLE2 adv_caveWonders gather]
- The point and spot list is built by 0x1403db010 through the light-active check 0x140466a20 ([lighting](lighting.md) "The light block"), with Static lights counted only when the frame's byte (sixth argument +0x62) is clear; with it set, as in play, a light whose LOD Active bit for the level is set is left out unless its `EnvLight - LOD Behavior` is 2 or more (Behavior 0 always, Behavior 1 with the Static ones). [EXE2 0x1403db04a, 0x140466a20]
- `EnvLight - LOD Active` (T3LightEnvLOD) bit 16 + q turns a light off at quality level q: `light_ENV_P_JesseTorch_lqmq` (bit 16) and `light_ENV_S_lightBeam_LQ` (bits 16, 17) are absent at level 0, `light_ENV_P_JesseTorch` (bits 17, 18) present; the bits reach light +0xf8 as 0x70000. [ORACLE2 adv_caveWonders gather]
- A record is kept only when: its Enlighten intensity (+0x104) is at least 1e-8; its groups (+0xf4) share a bit with the scene's group mask (+0x1764); |intensity| (+0xa8) and the dimmer (+0xac) are above 0 and the colour's luminance 0.3 R + 0.59 G + 0.11 B (+0x98, +0x9c, +0xa0, the constants at 0x140c5c574, 0x140c5c578, 0x140c5c56c) above 0; a point or spot light's radius (+0xcc) is above 1e-6; flags +0xf8 & 7 is 7 (bit 0 Enabled, bit 1 the agent's Runtime: Visible, bit 2 Enabled Group). [EXE2 0x1401e33c2, 0x140c4a59c, 0x140c3ac60]
- And, when the frame's byte (sixth argument +0x62, 1 in the oracle) is set, bit 0 of the quality level's entry of the light's `__T3LightEnvInternalData__` (mEntryForQuality[q].mFlags, light +0x134 + 8q) must be clear: it marks a light baked into that level's lightmaps. [EXE2 0x1401e345c]
- So Cave Wonders' Stationary `light_ENV_P_lightSpill01`, which ships with Enlighten Intensity 1 and that bit set, is never gathered, nor is `light_DYN_S_mapLight01`; the same rule leaves out Outskirts' Stationary torch fills. [ORACLE2 adv_caveWonders gather] [ORACLE2 adv_beaconTownOutskirts]
- The scene's group mask has bit i set when the highest-priority enabled EnvLightGroup covering group i has an `EnvLightGroup - Enlighten Intensity` above 1e-6 (group fields +0x28 priority, +0x2c Enlighten Intensity, +0x30 groups, +0x34 enabled); a group no EnvLightGroup covers counts as set. [EXE2 0x1401e3280]
- Point and spot records then take the position from the record, the radius from +0xcc and the Distance Falloff from +0xd4; a spot's direction is the record's rotation applied to a constant axis (0x14038ca50 with 0x14101f570), normalised, and its cone angles are the record's +0xd8 (inner) and +0xdc (outer). [EXE2 0x1401e35f5]
- The spot angles are stored by the light's property setters: degrees clamped to [0.1, 179] (the constants at 0x140c40390 and 0x140cd1918), times the float 0.017453292 (0x140c51d38). [EXE2 0x140539940, 0x1405399b0]
- A directional light's +0x10 vector is its agent's world rotation applied to +Z (the direction the light travels): the session's Rival Town sun gives the oracle's vector to the last bit or two. [ORACLE2 adv_rivalTown]
- The second list's records are kept on the Enlighten intensity threshold and the group mask; their colour is the converted colour × +0x68 × +0x6c × +0xc4, the block copy at +0x10's intensity, dimmer and Enlighten intensity. [EXE2 0x1401e3780]
- Colour = ((intensity × colour^2.2) × dimmer) × Enlighten intensity, each product in float32, the power through the exe's powf with the float exponent 2.2; the port's gather with Minecraft2.exe's UCRT powf gives the oracle's colours bit for bit. [ORACLE2 adv_rivalTown]
- The gathered lights keep the list's order, which is the scene's light order. [INF]
- Each kept light becomes a 0x150-byte record.
- Other light fields: +0xe8 `EnvLight - Shadow Near Clip`, +0xec `EnvLight - Shadow Depth Bias` (set from Lua and read back). [ORACLE2 adv_caveWonders gather]
- module_env_light.prop defaults are Mobility 1, Enlighten Intensity 1.0, Type 0. [LOCAL]
- Light properties changed from Lua (AgentSetProperty `EnvLight - Enlighten Intensity`) reach the next frame's gather. [ORACLE2 adv_beaconTownOutskirts]

### Lights as the input job takes them [EXE2 0x1401eeff0, 0x140b15270, 0x1401ebef0, 0x1401ecdd0]

The Telltale light becomes an SDK light struct: u32 type, u32 0x7f00, 8 bytes, then data. [ORACLE2 adv_rivalTown]

| SDK type | Telltale `EnvLight - Type` | struct |
|---|---|---|
| 0 spot | 1 | +0x10 position, +0x20 direction (normalised), +0x30 colour, +0x40 inner radius (0), +0x44 radius, +0x48 outer and +0x4c inner cone angle (full, radians), +0x50 falloff table pointer; 0x60 bytes |
| 1 point | 0 | +0x10 position, +0x20 colour, +0x30 inner radius (0), +0x34 radius, +0x38 falloff table pointer |
| 2 directional | 2 | +0x10 direction pointing away from the light (−light direction), +0x20 colour, +0x30 −1, 0x10, 1 (all ones: the visibility is one byte per cluster), +0x40… one pointer per system to its input lighting buffer |

- Colour (w = 1) = `EnvLight - Intensity` × `EnvLight - Enlighten Intensity` × colour^2.2, so it is linear; the conversion uses powf 0x140b50f90. [EXE2 0x1401f0370, 0x140b50f90]
- The sun colour (1, 0.8196, 0.0824) at intensity 1 becomes (1, 0.6455, 0.0041); the Rival Town sun (1, 0.9098, 0.7765) × 1.2 becomes (1.2, 0.9747, 0.6878). [ORACLE2 adv_beaconTownOutskirts] [ORACLE2 adv_rivalTown]
- GenerateUnrealCompatibleLightFalloffTable fills the 16-entry table: entry i = (1 − min(x_i², 1))^e for e = `EnvLight - Distance Falloff`. [EXE2 0x140b15270]
- The exe stores the x_i as a constant table at 0x140da2210, with x_i² = (15 − i)/(14 i) and x_0 = x_1 = 1; e = 2 squares, e = 1 keeps, any other e goes through powf. [EXE2 0x140da2210]
- For the default Distance Falloff the table reads 0, 0, 0.287, 0.510, 0.646, 0.735 … 1.0, and the exe's tables equal ours for every light dumped. [ORACLE2 adv_rivalTown spot on]
- The input job's workspace per SDK light type is 0 → 0x400, 1 → 0x1a0, 2 → 0x50, 3 → 0x80, 4 → 0x200, 5 → 0x460 bytes. [EXE2 0x1401f8e43]
- Its internal records (0x1a0 bytes point, 0x400 spot, 0x50 directional) expand the falloff table to 17 pairs (t_i, t_i+1), the last two (t_15, t_15), and add k = 1/(radius − inner radius). [EXE2 0x1401ebef0, 0x1401ecdd0]
- The input job processes the point lights (0x1401f3d90) before the spot lights (0x1401f7380). [EXE2 0x1401f3d90, 0x1401f7380]

### Visibility

- The update copies each light's visibility for the input job: one byte per cluster (0–255) for a directional light, one bit per point for the others. [EXE2 0x1401e4181]
- For a shadowed directional light the update computes the per-cluster bytes from the InputWorkspace and the PrecomputedVisibility (`GEVS`); see "Directional visibility". [EXE2 0x140b160b0]
- A point or spot light gets visibility only when its light-list entry's shadow object (+0x10) has bit 0 of its +0x92 set and a shadow-map layer in its byte +0x7a (0xff = none); the gather then copies that object into the record's +0x10. [EXE2 0x1401e355a]
- The light's internal data also names a shadow layer per quality level (mEntryForQuality[q].mShadowLayer, 0xffffffff for none), but that is not the frame's: TunnelPoint03's entry holds layer 0 while its shadow object held 0xff, so which lights get a layer in a frame is the shadow phase's choice. [LOCAL adv_caveWonders.scene] [ORACLE2 adv_caveWonders shadow]
- Such a light goes to the GPU duster pass when the frame has a GPU context and the byte at 0x141023890 is set (1 in the shipped exe). [EXE2 0x1401e3fb1, 0x141023890]
- In Cave Wonders, of 17 enabled point and spot lights with Shadow Type 2 fed to Enlighten, only `light_ENV_P_TunnelPoint05` had a shadow layer (layer 0); the others' shadow objects held 0xff. [ORACLE2 adv_caveWonders shadow]

#### The duster pass [EXE2 0x1401e53a0]

- Per light and system the exe keeps a 0x50-byte object in the light's map at +0x150 (0x140539d80), made with its dispatch flag (+0x48) set and made again only when the SDK's visibility size for the light's type changes. [EXE2 0x140539d80, 0x14053c420, 0x1401e2490]
- The gather calls the pass at 0x1401e40ea; it runs `ComputeEnlightenMakeDusters.fx` over the buffers `sBufferDusterData` (the input points) and `sBufferDusterVisibility` and registers completion callbacks. [EXE2 0x1401e40ea, 0x1401e4fc0, 0x1401e4fe0]
- With the flag set, the update records the pass "Enlighten Dusters \"<light>\"" (effect 174 for a point light, 175 spot, 176 directional) into the next of a three-slot ring of visibility buffers (+0x10 + 8·slot), clears the flag and advances the ring (+0x44). [EXE2 0x1401e5594, 0x1401e5aab]
- A light's setters set the flag again in every system: radius (+0xcc), the outer spot angle (+0xdc; the inner one's setter doesn't), Shadow Near Clip (+0xe8), Shadow Depth Bias (+0xec), the flag bits Enabled, Runtime: Visible and Enabled Group (+0xf8 bits 0–2), LOD Active (0x70000) and Mobility (+0x54). [EXE2 0x14053a8c0, 0x140539820, 0x1405399b0, 0x140539b10, 0x140539b50, 0x140539be0, 0x140539c40, 0x140539107, 0x140539ca0, 0x140539500]
- 0x140538ea0, a callback through the table at 0x140cd0490, rewrites the light's cached frame from its node (+0x70 the rotation, +0x80 the position) and sets it too, unconditionally. [EXE2 0x140538ea0]
- Jesse's torch in Fred Town's basement (`light_ENV_P_torchLight01`, Moveable, attached to the torch he carries) had its pass run at every update with its radius untouched while he walked. [ORACLE2 ep204 Fred Town basement torch] [LOCAL research/2026-11-21/e6 torch_gdb.sh TORCH_NUDGE=0]
- `AgentSetWorldPos` on the light's agent neither moved the light the pass saw nor re-armed it; a radius change from Lua re-arms it every frame. [ORACLE2 adv_caveWonders]
- So the pass runs when a shadowed light is first gathered, after such a change, and at every update while its frame moves; the port takes the frame update as re-arming Moveable lights only, the one moving light seen, since TunnelPoint05, moved by `AgentSetWorldPos` and not re-armed, is Stationary (no Mobility key over module_env_light.prop's default, and a stationary light index). [LOCAL adv_caveWonders.scene] [INF]
- The result is read back asynchronously: the object's +0x28 holds the latest read-back copy, which the update hands to the input job; while it is null the light is fully visible. [EXE2 0x1401e40fa]
- In the oracle, stepped at 1/30 s, the read-back appeared at the update three frames after the dispatch (dispatch at update k; frames k to k + 2 unshadowed, k + 3 on shadowed). [ORACLE2 adv_caveWonders dustcall]
- One thread per input point, 32 to a group, ⌈points/32⌉ groups; each visible point (visibility above 0.01) sets bit (point mod 32) of word (point / 32) through a group-shared atomic add, and thread 0 stores the word. [LOCAL dxbc_disasm.py CS_EnlightenMakeDusters_Point]
- Inputs: t1 the system's input-point buffer (RenderEnlightenSystem +0x60, 32 bytes per point, read as float4 at index 2·point, only x, y, z used), t0 the moment shadow-map array sampled with s0 at an explicit mip 3.0, and four constant buffers. [LOCAL dxbc_disasm.py]
- The point buffer holds point 4·group + lane of the workspace's groups: the position decoded as the input job decodes it, bit for bit, and the normal as b · 2/255 − 1 from the same bytes (GetInputWorkspaceNormalArray); the position's w holds leftover bytes. [ORACLE2 adv_caveWonders duster]

| Buffer | Rows read |
|---|---|
| cb0 | row 41 x: the point count |
| cb1 | rows 0–2: the system's points-to-world rows (identity in Cave Wonders) |
| cb2 | row 0 xyz the spot axis; row 1 xyz the light's position; rows 4–19 the shadow projections (point: four faces of four rows; spot: rows 4–7); row 24 the light's region of its layer (scale xy, offset zw); row 33 w 1/radius; row 36 w the spot's cosine cut-off; row 37 x the layer |
| cb3 | row 3 z the light-bleeding reduction; row 4 x the moment bias, y the depth bias |

- The point program: d = light − world point; a point at d·d·(1/radius)² ≥ 1 is not visible; else the face is the largest of four dot products of −d/|d| (yzxy) with the tetrahedral axes (±0.57735, ±0.81650), which picks four projection rows and a half of the region (top, bottom, left or right). [LOCAL dxbc_disasm.py]
- The spot program: not visible outside the cone (d/|d| · axis − cut-off ≤ 0); else the projection rows 4–7 and the whole region.
- Both: p = rows · (−d) + row 3, w clamped to ≥ 1e-4, xy saturated, uv = xy · region scale + offset; the four moments at (uv, layer) less (0.035956, 0, 0, 0) go through the 4 × 4 Hamburger matrix the frame's lights use ([lighting](lighting.md)), are biased toward 0.5 by the moment bias and solved for the point's depth (z − depth bias); the visibility is clamped, reduced by the light-bleeding term ((v − b)/(1 − b)) and zero when the first moment is below 1e-6.
- The Cave Wonders capture's array is R16G16B16A16_UNORM, 1024 × 1024, 16 layers, 5 mips (mip 3 is 128 × 128); TunnelPoint05 used the whole of layer 0 (region (1, 1, 0, 0)); bias row 3 (0, 1e6, 0.2, 0.2), row 4 (3e-5, 4e-4, 0.005, 0.001). [ORACLE2 adv_caveWonders duster]
- The sampler filters bilinearly: a CPU model of the program with bilinear filtering differs from the exe's bits in 51 of 12,316 points, with nearest filtering in 246. [ORACLE2 adv_caveWonders duster]
- The port's translation of the program (`packages/mcsm_enlighten/shaders/`) run on Metal on those inputs differs from the RTX 4060 Ti's bits in 33 of 12,316, 0 of 1,012 and 8 of 27,592 points, all where the moment problem is ill-conditioned near the light's far depth; the three systems lit with our bits are within one RGBM step of the exe's bits in 99.4 % or more of their texels (worst 12 steps, directional within 1), where leaving the light unshadowed puts 4,058 texels off by up to 175 steps. [ORACLE2 adv_caveWonders duster]

### Materials

- The scene's Enlighten object (scene +0xd0) holds its systems at +0x8, its probe sets as a DCArray at +0x30 (count +0x48, data +0x50) and the queued material changes as a DCArray at +0x58 (count +0x70, data +0x78). [EXE2 0x1401e3a54]
- A queued change is 0x30 bytes: {0, the mesh agent's name Symbol} (the instance GUID), {3, the material's resource Symbol} (the material GUID), the value float3 at +0x20 and the kind at +0x2c (0 albedo, 1 emissive, 2 transparency). [EXE2 0x1401e30c0, 0x1401e3160, 0x1401e3200]
- The SDK's setters take the instance, mesh (all) and material GUIDs; the MaterialGuids tables are sorted and searched by lower bound, and an entry's id is instance << 48 | mesh << 32 | material. [EXE2 0x140b0ca30] [LOCAL enl_emu]
- A mesh's material instances (0x420 bytes each, from RenderObject_Mesh +0xf8) keep the emissive colour at +0xb0 and intensity at +0xbc, the albedo colour at +0xc0 and intensity at +0xcc, the transparency at +0xd0, and dirty bits at +0x41c (0x200000 albedo, 0x400000 emissive, 0x800000 transparency). [EXE2 0x14035ea10]
- Each of the five `Material - Enlighten …` keys (albedo colour and intensity, emissive colour and intensity, transparency) is read from the agent's own property under the key's runtime name, when the material's T3MaterialData (its own, else its parents' depth first in parent order) maps the key to one, and otherwise from the material's own property chain. [ORACLE2 adv_rivalTown mat]
- Rival Town's grass sets its albedo colour (0.63, 1, 0.29) at intensity 0.5 through a runtime name. [ORACLE2 adv_rivalTown mat]
- When a mesh is drawn (RenderObject_Mesh's draw, vtable entry 8, 0x14035ea10), its instances queue their changes: all three kinds at the first draw, then each whose dirty bit is set; a colour is queued as colour^2.2 (powf, 0x140325a00) × intensity, the transparency as is. [EXE2 0x14035ea10, 0x140325a00] [ORACLE2 adv_rivalTown order]
- The draws come after the frame's Enlighten update (107 draws per frame in Rival Town, all after it), so a change queued in frame k is applied by frame k + 1's input jobs. [ORACLE2 adv_rivalTown order]
- RenderEnlightenSystem marks every material dynamic with the default albedo 0x3f07f2d7 (0.75^2.2) and w = 0, emissive 0 and transparency 1, and builds the buffers in full. [EXE2 0x140b0c140, 0x140b0c440]
- The dynamic-material workspace holds, after a 0x20-byte header with flags, per entry 48 bytes of albedo, 48 of emissive and 16 of transparency (E · 0x70 + 0x20). [EXE2 0x140b0a780]
- A change updates each affected cluster's sums incrementally, base − old/W + new/W in the SDK's order; the buffers then hold albedo RGBA8 with RGB as the square root, emissive as four IEEE halves (round half up) and transparency as a u8. [EXE2 0x140b0cd90, 0x140b0d680, 0x140b0d750]
- The port's workspace and buffers are byte-equal to the exe's code over 555 rounds of random changes on all 91 systems. [LOCAL enl_emu]
- Transparency doesn't enter the bounce add. [EXE2 0x1401ef900]

### Jobs

- The update hands each input job the material changes queued on the scene's Enlighten object ("Materials"). [EXE2 0x1401e3a54]
- EnlightenInputLightingJob (run 0x1401f8ba0) first applies queued dynamic-material changes: 0x30-byte entries, kind 0 albedo 0x140b0ca30, 1 emissive 0x140b0cb50, 2 transparency 0x140b0cc70. [EXE2 0x1401f8ba0, 0x140b0ca30, 0x140b0cb50, 0x140b0cc70]
- Then it updates the material buffers (0x140b0cd90, 0x140b0d680, 0x140b0d750), whose output buffers 0x140b0bfe0, 0x140b0c090 and 0x140b0c440 build. [EXE2 0x140b0cd90, 0x140b0d680, 0x140b0d750, 0x140b0bfe0, 0x140b0c090, 0x140b0c440]
- Then it runs DoDirectInputLighting, timed with QueryPerformanceCounter; its error string is "DoDirectInputLighting - invalid DirectInputLightingParameters". [EXE2 0x1401e5d20]
- Then 0x1401ef900 adds the bounce, with the constant 0.9 × 4 at 0x140c5c5b0 in its parameters. [EXE2 0x1401ef900, 0x140c5c5b0]
- EnlightenSolveIrradianceJob (run 0x1401f9040) gets the input lighting buffers of the systems this one depends on (GetInputWorkspaceListLength 0x140b18460, filled by 0x140b18560). [EXE2 0x1401f9040, 0x140b18460, 0x140b18560]
- PrepareInputLightingList picks per input workspace the buffer whose GUID matches; a buffer whose entry count is not the precompute's count + 1 counts as none. [EXE2 0x140b182d0, 0x140b13a50, 0x140b17410]
- It calls SolveIrradianceTask 0x140b17230 with output format 6, RGBM scale 0.125 (0x3e000000) at +0x2c, the lowest directional weight 0.5 (+0x68 set) and the output and directional pointers. [EXE2 0x140b17230, 0x140b13f00]
- Then it runs the bounce update 0x140b15970 with the bounce buffer +0x50. [EXE2 0x140b15970]
- SolveIrradianceTask runs with denormals flushed (`_controlfp(0x01000000, 0x03000000)` at 0x140b17299, restored at 0x140b173de). [EXE2 0x140b17299, 0x140b173de]
- It picks one of four kernels: 0x140b25540 or 0x140b25560 with directional output, 0x140b267a0 or 0x140b267b0 without, by the RadiosityPrecomp flag. [EXE2 0x140b25540, 0x140b25560, 0x140b267a0, 0x140b267b0]
- EnlightenSolveProbeSetJob (run 0x1401f9290) calls SolveEntireProbeSetTask 0x140b16ee0 into the RenderEnlightenProbeSet (+0x28, count +0x30); the SH-order argument is set at 0x1401f9353. [EXE2 0x1401f9290, 0x140b16ee0, 0x1401f9353]
- The probe set's input list matches its workspaces' GUIDs the same way. [EXE2 0x140b18150]

### Output

- The update gets the solve job a write pointer straight into the EnlightenTexture's upload memory: 0x14018cf60(…, texture +0x58, width, height, 2, surface format 0xa = RGBA8, 1, 1), called at 0x1401e47f2, fills job +0x88 (data), +0xa8 (row pitch) and +0xac (slice size). [EXE2 0x14018cf60, 0x1401e47f2]
- The texture has two slices: slice 0 is irradiance, slice 1 directional irradiance. [EXE2 0x1401e47f2]
- Both are RGBM with a range of 8: value = rgb/255 · a/255 · 8; black is (0, 0, 0, 1) and the neutral direction 0x7f7f7f7f. [ORACLE2 adv_rivalTown]
- The job clears both slices first. [EXE2 0x1401f914d] [ORACLE2 adv_rivalTown]

### Mesh draws [EXE2 0x14035ea10]

- RenderObject_Mesh's draw keeps the mesh's `MeshSceneEnlightenData` at its object +0x568 (+0x548 of the draw's base): mSystemName, mUVTransform (copied into BufferObject's sEnlightenUVTransform whether or not a map is bound) and mFlags. [EXE2 0x14035ef71, 0x14035ef8f]
- It binds a system's texture as Sampler_sEnlightenMap only when the scene has Enlighten data (scene +0xd0), render feature 11 is on (0x140173930: supported and not disabled by `RenderEnlighten(false)`), the mesh is not probe-lit (mFlags bit 0 clear), the scene's systems have one named mSystemName (0x1401e2ef0) and that system has its texture (+0x58). [EXE2 0x14035f014, 0x14035f046, 0x14035f057]
- The draw's program then has ENL_TEXTURE: in the Fred Town basement capture every draw that binds one of the four system textures (8927–8930, two-slice RGBA8 arrays) runs a Mesh program of the feature. [ORACLE2 ep204 Fred Town basement: `data/evidence/s2r/oracle/ep204_torch.zip`] [INF the program follows the binding]
- The map's sampler is linear in all three filters, wrapping u and v and clamping w, LOD 0–15.996, no anisotropy: the one sampler all those draws bind and no other draw does. [ORACLE2 ep204 Fred Town basement]
- With `RenderEnlighten(false)` no draw binds a map, so the bounce goes from every surface at once, and probe-lit meshes get no Enlighten probe light (the probe file's still). [EXE2 0x14035f014]

### Probe consumers [EXE2 0x14036c530]

- Access watchpoints on a probe set's output (RenderEnlightenProbeSet +0x28, count +0x30) hit only in the solve job that writes it and in the probe-lit meshes' interpolation job. [ORACLE2 adv_caveWonders probe]
- A mesh whose draw is probe-lit (mFlags bit 0 at object +0x560, or, at the render-feature level 1 the PC's settings give (0x140173830), two bytes both set: byte +0x5b6 of the object's scene, which the scene key `LightEnv Enabled` sets (module_scene_lightenv.prop, default false; its callback 0x1400cbb10, registered among the scene's LightEnv keys at 0x1400d4ab0), and the RenderObject_Mesh's byte +0x350, which only its constructor writes, to 0, so the second condition never holds; at level 0 the test is inverted, probe-lit unless both are set) takes a BufferLightAmbient of its own for each light group of its group mask (object +0x1d8), filled as the group's (0x1407bde20 from the light environment's group block), then calls 0x14036c530 with those blocks' twenty slots. [EXE2 0x14035ec90–0x14035ecad, 0x14035ef8f–0x14035efad, 0x14035f3d8, 0x14035f4d8, 0x1400cbb10, 0x1400d4ab0]
- The byte +0x350 has no other writer: the .text holds no store of a byte, word or wider value that covers +0x350 on a RenderObject_Mesh but the constructor's (0x140359a30 zeroes +0x348–+0x36f), and no `lea` of +0x350 hands it to one. [EXE2 0x140359de3]
  In the caves' tunnels (`LightEnv Enabled` true) every one of the 79 meshes drawn in a frame holds 0 there (and 1 at +0x351). [ORACLE2 ep201 Cave Wonders Tunnels debug start, frame 240: the draw 0x14035ea10 probed for its objects, each read with `mem.read`; `$MCSM_DATA/evidence/s2old/enl`]
- 0x14036c530 runs in the draw, after the frame's Enlighten update, so it reads that frame's probe solve. [EXE2 0x14036c530, 0x14035ea10]
- Its sample point is the origin of the node the object's symbol at +0x340 names in its agent's node tree when there is one (0x140382e60), else its render object's box centre with y at min + 0.8 × height on the agent's root node, in either case rotated and moved by that node's world transform (0x14038ca50: no scale), then into the probe mesh's frame (0x1401edd20, an inverse transform). [EXE2 0x14036c5c7, 0x14036c6bc, 0x14036c8e2, 0x1401edd20]
- The port takes +0x340 for `Render LightEnv Node` (module_renderable.prop's default `Head`, the joint S1's LightEnv samples at too), so characters sample at their head; Admin Cabin's Jesse comes out as the exe's to a tenth of a level in the mean. [INF] [ORACLE2 ep204 Admin Cabin 145 s]
- It looks up again only when that point moved by more than 0.001 (squared distance) since the last lookup or a flag asks for it. [EXE2 0x14036c930]
- The lookup walks the scene's LightProbeData tetrahedra ([lighting](lighting.md) "Light probes") from the last tetrahedron found, 0 the first time (0x1403e05b0): barycentric coordinates are b = M · (p − corner 3) and 1 − Σb; while one is negative it steps across the face opposite the most negative, for at most T − 1 steps. [EXE2 0x1403e05b0]
- A walk that leaves the mesh, steps back to the tetrahedron it came from or runs out of steps finds nothing when it had a previous tetrahedron; the first walk instead keeps the last tetrahedron with its coordinates clamped to ≥ 0 and divided by their length. [EXE2 0x1403e05b0]
- An outer cell's corner 3 (0xffff, 0xfffe) is read past the positions; the port treats it as the origin. [EXE2 0x1403e05b0]
- With the draw context's byte +0x44 set, it then takes the probe file's own SH set of the light quality level at the lookup (0x1403ef4b0, [lighting](lighting.md) "Light probes") and adds its twelve floats to each slot in float32. [EXE2 0x14036c9ca, 0x14036c9da, 0x14036ca62] [INF the byte is set in play: Admin Cabin's characters are lit by it]
- With Enlighten on, it takes the set its envTileName names, the first set for 0 (every shipped set's is 0), and queues the interpolation job (0x14036d790), which sums max(weight, 0) × the corner probe's 12 floats (R, G, B × 4 L1 coefficients) from zero in corner order, skipping indices past the set's probes, and adds the sums to each slot in float32. [EXE2 0x14036cb36, 0x14036d790] [LOCAL enl_reader]
- So a probe-lit draw's ambient is ((group ambient + file SH) + Enlighten SH), float by float.
- The port's lookups equal 40 of the oracle's draw lookups in Cave Wonders bit for bit, the first one outside the hull included. [ORACLE2 adv_caveWonders lookup]
- How the shaders apply the SH (and the rigs' `CinRig - Enlighten Intensity` and `Saturation`) is in [lighting](lighting.md) and `mesh.glsl`'s `ambient`.

### Shader and Lua side

- The shader parameter table (0x14045c440) names `Sampler_sEnlightenMap`, `sEnlightenUVTransform`, `sLightEnvEnlightenIntensity`, `sLightCinEnlightenIntensity` and `sLightCinEnlightenSaturation`. [EXE2 0x14045c440]
- The last two come from the light rigs' `CinRig - Enlighten Intensity` and `Saturation`, 1 and 1 on every Outskirts rig. [LOCAL]
- `RenderEnlighten(b)` sets render feature 11's disabled bit. [EXE2 0x1404e0f50, 0x140174290]
- In Rival Town, Enlighten off takes the bounce off the buildings in the next frames. [ORACLE2 adv_rivalTown]
- `RenderEnlightenTexture(b)` and `RenderLightmaps(b)` write the flags 0x14110fe41 and 0x14110fe40, which no code reads by a RIP-relative address. [EXE2 0x14110fe41, 0x14110fe40]

### Frame alignment [ORACLE2 adv_rivalTown align]

- A light property set from Lua between frames k and k + 1 is gathered by frame k + 1's update, and the texture frame k + 1 draws is that frame's own solve: with each frame's own render captured, the sun's Enlighten Intensity set to 0 darkens frame k + 1 (mean colour −2.6 levels, 75 % of pixels changed, against 26 % between ordinary frames), exactly as hiding the trees changes frame k + 1 in a second run; frames k + 2 … only add the bounce's decay (−0.6, −0.15, −0.02 levels). [LOCAL research/2026-11-03/s2h3/align.py]
- The dumps agree: frame 1 of a dump run, the first after its Lua call, already holds the new light struct and its output. [ORACLE2 adv_rivalTown sun 0.5]
- So the port draws frame n with frame n's solve: its session gathers at the render step and the look uploads that frame's output.

### What changes in play

Scenes are Ep201 debug starts stepped at a fixed 1/30 s.

| Scene | Systems solved per frame | Lights gathered | Output |
|---|---|---|---|
| adv_beaconTownOutskirts, cs_Enter_11 5–9 s | 4 (24×24, 80×88, 92×90, 220×206), every frame | 1: `light_fxheckmouthFlash` (point, intensity 15, radius 3, at y −51.9, toggled by `fx_heckmouthSwirlFlasher`) | all zero: input lighting buffers and both slices are black in every frame dumped, with the flash on or off; `RenderEnlighten(false)` leaves the frames unchanged at cutscene times 10–32.5 s (only shadow noise, 0.02–0.3 % of pixels over 8 levels) [ORACLE2 adv_beaconTownOutskirts] |
| the same, after `AgentSetProperty("light_ENV_D_Key", "EnvLight - Enlighten Intensity", 1)` | 4 | 2 (+ the sun, directional) | the next frame's input lighting is non-zero; the outputs fill in over about 5 frames as the bounce feeds back (lit texels 0.41 → 0.82 → 0.88 in the 24×24 system, 0.02 → 0.45 → 0.69 → 0.71 in the 220×206 one) and are unchanged from frame 7 on [ORACLE2 adv_beaconTownOutskirts sun on] |
| adv_caveWondersTunnels, 3 s in | 2 (64×64, 228×200) | 0 | all zero [ORACLE2 adv_caveWondersTunnels] |
| adv_rivalTown, 5 s in | 3 (68×74, 84×68, 392×374) | 1: `light_ENV_D_Key` (Moveable directional, intensity 1.2, Enlighten 1) | lit: mean irradiance (0.07, 0.06, 0.04), max 4.96, 86 % of the big system's texels; identical in consecutive frames (the sun doesn't move); Enlighten off darkens the buildings' bounce-lit faces (7.3 % of pixels over 8 levels, mean +3.5/+2.9/+1.6), characters unchanged [ORACLE2 adv_rivalTown] |

- Most of the 30 Enlighten scenes have no, one or two Moveable lights with Enlighten Intensity above 0, by an approximate name match over the scenes. [LOCAL scene_lights]
- The typical kinds are carried torches (`obj_torch_Jesse` and the like), lightning flashes (adv_underneathTower, 8 spot lights at Enlighten 0.25), the Rival Town sun, golem and pressure-plate lights (adv_underneathRomeoChallenge: 14), glove glows and action spots. [LOCAL scene_lights]
- So the GI is dynamic where it matters: moving and flashing lights re-light the bounce from frame to frame. [INF]

## The renderer's contract

What the S2 renderer (S2d) takes from the port's Enlighten and hands back; the facts behind each item are in the sections named.
The session's update (`mcsm_game/lib/src/enlighten/`, `EnlightenUpdate.update`) runs at the end of each frame's render step, as the exe's render build does ("Where it runs").

- **Order in frame k:** the update waits for frame k − 1's jobs, hands over the material changes frame k − 1's draws queued, gathers and commits the lights, hands over the duster visibility due, and starts frame k's jobs; the renderer then draws frame k with frame k's solve, after `wait()` ("Frame alignment").
- **Output textures:** per system i one RGBA8 2D array of `systems[i].width` × `height` and two layers, uploaded each frame from `EnlightenUpdate.maps(scene)` (texels from `output(i)`): the first width × height × 4 bytes (rows top first, no padding) are layer 0, irradiance RGBM × 8; the rest layer 1, the directional slice ("Output", "RGBM output", "Directional output"). The frame builder declares each as a target `enlightenMap<i>` whose texels the runner uploads at the frame's start (`TargetSpec.initial`); in the player the sim hands each map's texels over in a PoseStore block named by the draw answers (`DrawFrame.enlighten`), read in place on the build isolate. Empty while Enlighten is off ("Mesh draws").
- **Meshes:** a mesh agent's `Render Scene Enlighten Data` (`MeshSceneEnlightenData`) names its system by `mSystemName`, which equals `systems[i].name`; its `mUVTransform` is `sEnlightenUVTransform` (BufferObject float offset 40); a draw of a mesh that is not probe-lit, whose system the frame has and whose mesh has texture coordinate set 4, asks for ENL_TEXTURE and binds the system's map as `Sampler_sEnlightenMap` (`mesh_draw_enlighten.dart`; "Mesh draws", "Shader and Lua side").
- **Material draws:** a mesh queues its materials when drawn ("Materials"); `EnlightenUpdate.drawn` is the render step's view test (`DrawnAgents`), which is the frame builder's own camera test (`meshDrawInCameraView`) run on the sim's state, so the sim needs no word back from the renderer's isolate; a slice without mesh bounds counts every shown agent.
- **Probe-lit meshes** (flag 1): the sim samples each drawn one (`EnlightenUpdate.probeSH`, `enlighten_probes.dart`): the sample point (`DrawnAgents.probePoint`), `probeLocate` when it moved by more than 0.001 (squared) or the mesh is new, then the probe file's SH set of the light quality level at the lookup and `probeSH(0, lookup)` of frame k's solve (zeros while Enlighten is off); 24 floats reach the renderer (`EnlightenSource.probeSH`, `DrawFrame.probeSH` in the player), which gives the draw its own BufferLightAmbient, ((group ambient + file SH) + Enlighten SH) float by float ("Probe consumers").
- **Shadowed point and spot lights:** `EnlightenLive.dusters.requests` lists, with their light index, the committed lights whose duster pass is due (first gathered, or re-armed by a change of radius, outer angle, shadow near clip or depth bias, enable, visibility, LOD or mobility, or of a Moveable light's world frame); each stays due until dispatched ("The duster pass").
- For each due light that frame k's shadow phase gave a moment shadow-map layer, after the moment maps and their mips are done, the renderer runs `packages/mcsm_enlighten/shaders/enlighten_dusters_point.comp` (or `_spot.comp`) once per system: ⌈points/32⌉ groups of 32; `Points` = `dusterPoints(i)` (uploaded once per scene); `Visibility` = ⌈points/32⌉ u32 words; `moment_map` = the frame's moment array (R16G16B16A16 UNorm 2D array with its mips), sampled bilinearly with edge clamping at mip 3.
- Its `DusterParams` rows: `world` the system's points-to-world rows (identity in the shipped scenes seen); `face` the light's shadow projection rows (point: four tetrahedral faces × four rows; spot: four rows), as frame k's shadow phase computes them for that light; `spot_dir` the spot's axis; `light_pos`; `atlas` the light's region of its layer (scale xy, offset zw); `range.w` 1/radius; `cone.w` the spot's cosine cut-off; `moments` x light-bleeding reduction, y moment bias, z depth bias (BufferScene's); `counts` x the layer, y the point count.
- Then it calls `dusters.dispatched(light)` and, when the command buffer completes, `dusters.deliver(light, i, words, at: k)`; the words light the solve from update k + 3 on, the latency the oracle showed, and stay until replaced; until the first result arrives the light is unshadowed.
- The port: the session lists the due lights with per-light shadows (Shadow Type 2) and each system's points (`EnlightenUpdate.dusterRequests`; in the player through the draw answers, the points once per scene); the frame builder dispatches the slice's `CS_EnlightenMakeDusters_Point`/`_Spot` after the local shadows' atlas mips for each that this frame's shadows gave a layer (`builder/enlighten_dusters.dart`: BufferShadow as the exe fills it, its rows the light's projection over the light-relative point, the shadow atlas sampled bilinearly with clamped edges) into a buffer the runner reads back once the frame is done (`BufferSpec.readBack`; one name per system, scene and light, so the runner keeps one set of buffers per pass, the buffer's last two words carrying the words' byte count and the update the pass was due at); the player posts the words to the sim (`DusterOp`), which hands them over as above. A light stays due until its words come back, so a headless session (no GPU) keeps it unshadowed.
- Against the exe's own dispatches in Cave Wonders (the duster capture's state: every shadowed point and spot light fed to Enlighten), the port's frame gives `light_ENV_P_TunnelPoint05` the only layer, as the exe's does, and its words differ from the exe's in 134 of 12,316, 0 of 1,012 and 28 of 27,592 bits (5,100 against 5,148 and 245 against 251 visible points): the port's own moment map, not the exe's. [ORACLE2 adv_caveWonders duster] [LOCAL research/2026-11-21/e6]
- In Ep204's Fred Town basement under Jesse's torch (`light_ENV_P_torchLight01`, the only light gathered, shadow layer 0) the read-back copies the exe's update hands the input job hold 0, 390, 0 and 16 visible points in the four systems, the port's pass 0, 390, 0 and 17; the exe's frame dump's own dispatches wrote 0, 494, 0 and 17. [ORACLE2 ep204 Fred Town basement torch] [LOCAL research/2026-11-21/e6]
- The port's solve of that light with the exe's words gives the exe's four maps of the frame (irradiance sums within 1 %, least-squares scale 1.00–1.02); unshadowed it is 2.4 times the exe's in system 1 and 3 times in system 3. The port's frame with the exe's maps puts the shelves within a sixth of the exe's (16.4/10.1/10.2 against 19.5/11.7/10.4), so most of the basement's warmth is Enlighten's. [ORACLE2 ep204 Fred Town basement torch] [LOCAL research/2026-11-21/e6 torch_solve.dart]
- The exe's input job reads a point light's visibility as the port does: byte (group index ÷ 2, masked by the record's +0x198, all ones unless the pointer is the static fully-visible buffer, then 0), nibble by the group index's low bit, lane k bit k; the group index is the workspace's (the cluster's first group from the precomputed table's +0x40 on). [EXE2 0x1401f3d90, 0x1401ecdd0, 0x1401ebb69, 0x1401e721b]
- **Snapshots** carry the solver state, the material queue, the duster requests and visibility and the probe-lit agents' lookups (the point last located, the tetrahedron the next walk starts from, the weights and the SH kept) (`EnlightenUpdate.snapWrite`), so a restored session draws the same outputs; GPU objects (textures, point buffers) are the renderer's to rebuild.

## The per-frame maths

The facts below are traced from the code the shipped data runs and checked against whole-state dumps of adv_rivalTown: as loaded (the sun only), the 8 frames after the sun's Enlighten Intensity 1 → 0.5, with the Moveable point light `light_CLD_Soluna` switched on, and with the Moveable spot `light_SKY_horizonSpot` switched on.
The exe uses `rcpps`/`rsqrtps` estimates in a few places: the RGBM encode, the bounce weight sum, the incident average (a 12-bit reciprocal) and the light falloff. [EXE2 0x140b1b9cc, 0x140b0f920, 0x1401e5d20]

### Buffers [EXE2 0x140b13c20, 0x140b13e80, 0x1401e8050] [ORACLE2 adv_rivalTown]

- The incident lighting and bounce buffers have a 0x20-byte header: the input workspace GUID, the cluster count at +0x10, a light hash at +0x14/+0x18 that DoDirectInputLighting compares to skip unchanged frames, and the precision at +0x1c (0 = fp32 rgba); then one float4 per cluster.
- The input lighting buffer has the same header with its total size at +0x14, then clusters + 1 + K float4 entries.
- Lane 3 of an input lighting cluster entry is not light but the mean absolute RGB change since the last frame; the solve drops it.
- The material buffers are built per cluster from the dynamic material workspace: albedo RGBA8 (RGB squared on use, alpha linear), emissive 4 × IEEE half, transparency u8.
- Rival Town's albedo is 0xba, 0xba, 0xba, 0xff for the default material (0.75^2.2, as RenderEnlightenSystem sets it) with 29 distinct values in the big system, from the meshes' first draws ("Materials"). [ORACLE2 adv_rivalTown]
- Its emissive is mostly 0 with alpha 1.0, and its transparency 0. [ORACLE2 adv_rivalTown]

### Input lighting [EXE2 0x1401e5d20] [ORACLE2 adv_rivalTown]

- Each cluster owns a run of point groups (InputWorkspacePrecomp +0x40).
- A group is 16 bytes: dword k holds point k's x, y, z as bytes in the cluster's box (min + (max − min)/255 · b, boxes at +0x34), and its byte 3 is component k of the group's normal, n = 1 − b/127.
- Per group and light the job evaluates four points, then sums the four lanes × 0.25 and multiplies by the light's colour.
- Directional: max(0, n·L) × (visibility byte/255), all four lanes equal.
- Point: max(0, n·(P − pos)/d) × falloff, where the falloff is the table at f = (15/14)/(u² + 1/14) clamped to [0, 16] and interpolated, with u = max(0, d − inner) · k.
- Spot: the point terms × the cone table at index trunc(clamp((dir·(P − pos)/d)/step + 1 − outer_cos/step, 0, 32)). [EXE2 0x1401ebef0] [ORACLE2 adv_rivalTown spot on]
- The cone table has 33 entries: 0, then ((x − outer)/(inner − outer))² for x = outer + (i − 1)·step below inner_cos, else 1; step = max((1 − outer_cos)/31, 0.001), from the cosines of the half angles. [EXE2 0x1401ebef0]
- Per-point visibility bits mask the lanes.
- The groups' sums are averaged over the cluster's group count into the incident lighting buffer.
- Clusters whose box w words match (one normal for all groups) evaluate directional lights once; scenes with only directional lights skip the per-group loop.
- Lights are culled per 32-cluster group and per cluster box (sphere against box, normal cone), which only skips zero terms.

### The bounce add and the tree entries [EXE2 0x1401ef900, 0x1401e8050, 0x140b14e50] [ORACLE2 adv_rivalTown]

- A cluster entry = ((bounce × 0.9) + incident) × albedo + emissive, with lane 3 the mean |old − new| over RGB.
- `GEDG` has +8 C, +0xc K, +0x10 C bytes of group counts, then K child counts, then one weight byte per child.
- Its K extra entries are each (1/255) Σ child × weight over consecutive earlier entries; children are read in order from entry 0, so later entries aggregate earlier ones.
- The last entry is zero.

### The irradiance solve [EXE2 0x140b17230, 0x140b25540, 0x140b18600] [ORACLE2 adv_rivalTown] [LOCAL enl_emu]

- The exe's constant data holds four identical copies of the 256-entry direction basis (0x140daae00 is one) and four of the probe basis (0x140da3280 is one): the same 255 unit directions d after entry 0, as (d, 1) for the solve and (1, d) for the probes, so the slicer finds them by that shape. [LOCAL findEnlightenBasis]

- The shipped data takes one kernel: directional output requested, RadiosityPrecomp flag 1, and the plain SSE path. [LOCAL enl_emu]
- An FMA4 path exists for CPUs that report FMA4; the oracle's Zen 3 doesn't. [EXE2 0x140b25560]
- `GESG` holds, after its header, N 32-byte segment descriptors from +0x20: u16 A pixels, u16 B pixels with directional output (the first B), u16 C and u16 D (both 0 in all 91 systems), u16 E inputs, u8 nibble shift, u16 F, and an i32 data offset from the descriptor. [LOCAL enl_emu]
- Then come M input workspace GUIDs, M u32 entry counts (the input lighting buffer's entries − 1) padded to 4, then one neighbour-mask byte per 2×2 output block.
- A segment's data holds E u16 gather weights, E u32 input lighting entry indices (4-aligned), M u16 per-workspace counts, B rows × E direction bytes (16-aligned after the index area, which is 4·(E + F) bytes), A rows × ⌈E/2⌉ bytes of 4-bit weights, then (4-aligned) u16 x, u16 y per pixel and 4 bytes of normal per directional pixel.
- Gather: input k = input lighting entry × (w16 × 6.7817872e-08, the constant at 0x140da6be4), from the workspaces in GUID order, padded to 16 with zeros. [EXE2 0x140b189b4, 0x140da6be4]
- The gathered entries are regrouped into 4-lane R, G, B and luminance (0.2126 R + 0.7152 G + 0.0722 B) of entries (0, 2, 4, 6), (1, 3, 5, 7), … in groups of 8. [EXE2 0x140b18e60]
- Each pixel sums input × nibble² per channel, entry e's weight being nibble e % 2 of byte e / 2; each 4-lane accumulator adds a chunk's four products in order and the row ends with (x1 + x3) + (x0 + x2).
- Directional pixels also sum luminance × nibble² × basis[direction byte], from a 256-entry float4 basis at 0x140daae00 whose entry 0 is (0, 0, 0, 1). [EXE2 0x140daae00]
- The persistent data (N floats, a hash of the input list's pointers and the scale) only feeds a convergence early-out that the job disables (threshold −1): every segment is solved every frame and its float set to −1. [LOCAL enl_emu]

### RGBM output [EXE2 0x140b1b9cc]

- Output RGB = max(0, sum) × 0.125, encoded as format 6: m = ceil(255 · max(r, g, b, 1e-6))/255, texel = (round(255·r/m), …, round(255·m)), saturated.
- Black is (0, 0, 0, 1); texels no segment writes stay as the job cleared them (0).

### Directional output [EXE2 0x140b18400, 0x140b17710]

- A directional pixel's D = sum / max(D.w, 0.001); its 2×2 block's value is (D.xyz × 0.5 + 0.5, max(0.5, (n·D.xyz + 1)/2)), the last write winning.
- The writer upsamples each written block to its four texels with 9/16, 3/16, 3/16 and 1/16 from the neighbours its mask byte names: bits 1 left, 2 right, 4 up, 8 down, 0x10 up-left, 0x20 down-left, 0x40 up-right, 0x80 down-right.
- A missing neighbour is the centre, a missing corner is extrapolated (up-left = up + left − centre); the result is clamped to [0, 1] and truncated ×255.

### The bounce [EXE2 0x140b15970, 0x140b0f920] [ORACLE2 adv_rivalTown]

- DoResampleBounce's kernel for RGBM output reads ResamplingData: after the header, C u16 sample counts at +0x20, then from +0x20 + 2·align8(C) 8-byte samples of u16 x, u16 y, f32 weight.
- A cluster's bounce = Σ w × (RGBM-decoded irradiance texel, 1) / Σ w, the sum stopping once Σ w passes 1.0.
- It reads the bytes just written, so the bounce carries the encoding's rounding.

### The probe solve [EXE2 0x140b16ee0, 0x140b11f00] [LOCAL enl_emu]

- The probe set job asks for L1 (4 coefficients) in fp32.
- `GESH` has +8 N segments and +0xc M; 16-byte descriptors from +0x10 (u16 P probes, u16 E inputs, u16 F, i32 offset); M GUIDs and M counts follow them as in `GESG`.
- A segment's data holds E u16 weights, E u32 indices (4-aligned), M u16 counts; at 4·(E + F) + 14 bytes after the indices P rows of ⌈E/2⌉ nibble bytes, then P rows of E direction bytes, then (4-aligned) the probes' u32 output indices.
- Probe SH per channel = Σ input channel × nibble² × SH basis[direction byte], from a 256-entry float4 basis at 0x140da3280, written as R, G, B × 4 floats. [EXE2 0x140da3280]
- The kernel adds each chunk's entries in the order 0, 2, 4, 6, 1, 3, 5, 7, 8, 10, 12, 14, 9, 11, 13, 15.

### Directional visibility [EXE2 0x140b160b0, 0x140b252a0] [LOCAL enl_emu] [ORACLE2 adv_rivalTown]

- For a shadowed directional light the update computes one byte per cluster from `GEVS` and the light's +0x10 vector, negated and normalised first. [EXE2 0x140b24e30]
- The grid: `GEVS` +0x38 = rows (27); +0x40 u16 first direction of each row; +0xc0 u16 directions per row (1, 7, 13, … 53 … 1; 875 in all).
- Row t = acos(y)·(rows − 1)/π and ring position u = atan2(z, −x)/(2π) + 0.5 × the row's count; the two rows around t and the two ring neighbours in each (wrapping) give four directions with bilinear weights, truncated ×255 into bytes, the first set to 255 minus the other three. [EXE2 0x140b24f90]
- Directions come in tiles of +0x34 (4); tile t's data runs from `GEVS` + +0x2c + offset[t] (u32 offsets at +0x24; the last tile ends at +0x28). [EXE2 0x140b249a0]
- The tiles are run-length coded: a byte c ≤ 0x7f copies the next c bytes, c > 0x7f repeats the next byte c − 0x80 times. [EXE2 0x140b25200]
- Per direction a tile holds ⌈clusters/4⌉ bytes of 2-bit levels (+0x1c kind 4).
- The exe's visibility workspace caches four unpacked tiles.
- A cluster's byte = Σ level × weight / 3.
- Spot and point shadows come from the GPU duster pass. [EXE2 0x1401e53a0]

### Acceptance in plain float maths [ORACLE2 adv_rivalTown]

With exact divisions and square roots in place of the estimates, results match the oracle as follows; the probe row is adv_caveWonders.

| Stage | Result |
|---|---|
| loader | all 30 files field for field with the research reader [LOCAL enl_reader] |
| input lighting (lights, visibility, materials, last frame's bounce → incident, input lighting) | within 4e-4 relative for the sun, the sun at 0.5 and a point light added [ORACLE2 adv_rivalTown sun 0.5] [ORACLE2 adv_rivalTown point on] |
| spot light | input lighting within 3e-4 relative [ORACLE2 adv_rivalTown spot on] |
| solve (input lighting → RGBM) | systems 0 and 1 byte-equal; the 392×374 system ±1 in 1–4 bytes [ORACLE2 adv_rivalTown] |
| bounce (RGBM → bounce buffer) | within 2.2e-7 relative [ORACLE2 adv_rivalTown] |
| directional visibility (`GEVS` → bytes) | byte-equal, all three systems, four frames [ORACLE2 adv_rivalTown] |
| the chain over the 8 frames after the sun's Enlighten Intensity 1 → 0.5, with our own bounce and visibility | every frame within 1 RGBM step, mean irradiance converging 0.0602 → 0.0478 with the exe's [ORACLE2 adv_rivalTown sun 0.5] |
| probes | bit-equal to the exe's code on random input lighting [LOCAL enl_emu]; bit-equal to the oracle as loaded, where the scene's only gathered light reaches no probe, so those outputs are zero [ORACLE2 adv_caveWonders] |

- A dump of the biggest system is sometimes taken while its job still runs (directional slice still zero, bounce not yet updated); such frames are not comparable. [ORACLE2 adv_rivalTown]

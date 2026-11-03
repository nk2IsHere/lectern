# Archives, MetaStream and file types

This file covers the `.ttarch2` containers of both seasons, their TTA4 file table and Telltale's Blowfish, the MetaStream wrapper of every meta file, the rules all MetaStream classes share, which root class each extension holds, the event stores, the audio file types and where type names come from.

## Containers

On-disk magics are little-endian u32s, written reversed in community docs (`ECTT` reads "TTCE").

| Magic | Count S1 / S2 | Layout | Chunk transform |
|---|---|---|---|
| `NCTT` | 53 / 33 | `NCTT`, u64 streamLen, TTA4 stream from offset 12; always `12 + streamLen == fileSize` [LOCAL] | none |
| `ZCTT` | 1 / 5 | `ZCTT`, u32 chunkSize, u32 N, (N+1)×u64 absolute offsets | raw deflate (wbits −15) [LOCAL] |
| `ECTT` | 121 / 183 | same as ZCTT | Telltale Blowfish decrypt, then raw deflate [LOCAL] |

The following hold for all 396 archives. [LOCAL]
- chunkSize is 0x10000.
- off[0] = 12 + 8(N+1), and off[N] = fileSize.
- Offsets strictly increase.
- N = ceil(streamLen / 64 KiB).

The largest compressed chunk is 56,003 bytes in S1 and 62,838 bytes in S2. [LOCAL]
A stored chunk of exactly chunkSize bytes is treated as uncompressed. [SRC ttarchext]
No MCSM archive has such a chunk. [LOCAL]

Lowercase `eCTT`/`zCTT` carry an extra u32 compression type (0 zlib, 1 Oodle). [SRC ttarchext]
No MCSM archive uses them. [LOCAL]
`Minecraft2.exe` imports Oodle, but no shipped S2 archive uses it. [LOCAL]

`t3fxpack` files are ZCTT containers nested inside NCTT archives. [LOCAL]

## TTA4 table

The decoded stream starts with `'4ATT', u32 nameTableSize, u32 count`, then `count × {u64 crc, u64 offset, u32 size, u32 X, u16 namePage, u16 nameOffset}` (28 bytes each), then the name table. [LOCAL] [SRC ttarchext]

- Each name is NUL-terminated at `namePage*0x10000 + nameOffset`. [LOCAL]
  nameTableSize is a multiple of 0x10000, up to 0x90000 in the shipped data.
- `offset` is relative to `dataStart = 12 + 28*count + nameTableSize`. [LOCAL]
  `size` is the exact file size; there is no per-file compression.
- The table is sorted ascending by crc (unsigned). [LOCAL]
  Data order differs from table order.
- `crc` is CRC-64/ECMA-182 (poly 0x42F0E1EBA9EA3693, init 0, no reflection, xorout 0, check 0x6C40DF5F0B497347) over the ASCII-lowercased name. [LOCAL]
  It matches all 194,290 S1 and 112,350 S2 entries.
  It is not CRC-64/XZ.
- `X` is always 0 in S2. [LOCAL]
  In S1 it is either 0 (non-meta files, some archives) or the meta file's size without its async section, which looks like a preload size. [LOCAL] [INF]
- The exe computes Symbols with the same CRC-64 over the ASCII-lowercased bytes. [EXE 0x64a620]
- `Symbol::Concat` continues the CRC-64 from an existing Symbol's CRC over the appended lowercased bytes. [EXE 0x43a710]

## Telltale Blowfish

This is the variant ttarchext calls version 7, "modified". [SRC ttarchext] [SRC TelltaleToolLib Blowfish.cpp] [SRC Telltale Editor Blowfish.cpp] [SRC Telltale Tool – Debunked]

The keys are 55 bytes, used in full; each season's key decrypts only its own archives. [LOCAL] [SRC ttarchext]
- S1 `MCSM`: `8CD29B9987DE94A9E69DA5947FCEC1BCCC9C8EDDB1A6669FB28ADDBA9CDEC29AD376627FAECCA7D1D8E6D9D2AB63829F92CC9498D3E4A0`
- S2 `MC2`: `8CD29B9987DE94A9E69EA5947FCEC1BCCC9C8EDDB1A7669FB28ADDBA9CDEC29AD377627FAECCA7D1D8E6D9D2AB64829F92CC9498D3E4A0`

It differs from standard Blowfish as follows; only this variant with little-endian words decrypts the shipped archives. [SRC ttarchext] [LOCAL]
1. Before keying, the initial S0[118] is byte-swapped: 0x5E5C9EC2 becomes 0xC29E5C5E.
2. The key schedule is standard (key bytes cycled into P big-endian), and the P/S expansion uses the standard encrypt function.
3. Encrypt rounds i = 0..15 XOR with P[i], except that rounds 1, 2, 3, 4 use P[3], P[4], P[1], P[2]; the final step is R ^= P16, L ^= P17.
4. Decrypt mirrors it: i = 17..2 uses P[i], except i=4 uses P2, i=3 uses P1, i=2 uses P4; the final step is R ^= P[3] (standard uses P1), L ^= P0.
5. Each 8-byte block is two little-endian u32s (L = bytes 0–3, R = bytes 4–7).
6. It is ECB with no IV and no padding; the trailing `len % 8` bytes stay plaintext.

The F function is standard (high byte to S0); the Debunked paper's wording disagrees, and the tools' code is the one that decrypts. [SRC ttarchext] [LOCAL]

Named sources: ttarchext 0.3.2 (`ttarchext.c`, `blowfish_ttarch.c`), TelltaleToolLib (`Blowfish.h`, `Blowfish.cpp`), Telltale Editor (`Resource/Blowfish.cpp`), the "Telltale Tool – Debunked" paper, TelltaleToolKit (`TTArchive2.cs`, `ResourceEntry.cs`).

## MetaStream

Every S1 meta file is MSV5 (`5VSM` on disk). [LOCAL]
S2 meta files are MSV6 (`6VSM`), except 25 `.vers` files, which are `5VSM`. [LOCAL]
MBIN, MBES, MTRE and MCOM appear in neither season. [LOCAL]

MSV5 and MSV6 have the same layout. [SRC TelltaleToolLib Meta.cpp] [LOCAL]

```
u32 magic; u32 defaultSize; u32 debugSize; u32 asyncSize   // bit31 of a size = section compressed
u32 n; n × { u64 typeCrc; u32 versionCrc }
default section, debug section, async section
```

- The file size is exactly `20 + 12n + default + debug + async`. [LOCAL]
- Bit 31 (0x80000000) of a section size marks that section as a ZCTT container. [LOCAL]
  The event-store pages use it (see "Event stores").
- `typeCrc` is the CRC-64/ECMA-182 of the lowercased internal type name. [SRC TelltaleToolLib TelltaleToolLibrary.cpp]
  The internal name is the MSVC typeid name with `class `, `struct `, `enum ` and `std::` removed, spaces removed, and `basic_string<…>` turned into `String`, e.g. `Handle<D3DMesh>`, `ChoreAgent::Attachment`.
- `versionCrc` is a hash of the class's member layout (see "Version CRC"). [LOCAL]
  The same type has different version CRCs in S1 and S2 (Chore 0x90E0AB0F vs 0x6D15C088), so the layouts changed between seasons.
- The first class-table entry is the file's root class. [LOCAL]

### S1's unnamed class

One S1 class has no name in any source: typeCrc `691c7ae3b992f499`, versionCrc `69aba9f4`, only in Ep107's `env_labMesaUnderground_cs_portalNetwork_16.chore`. [LOCAL]
- No TelltaleToolKit version database lists it, and no string in GameApp.exe hashes to it (every RTTI name, demangled and wrapped in the KeyframedValue/CompressedKeys/SingleValue templates, and every other string). [LOCAL]
- It is one Animation value: the kind-7 targeted `absoluteNode` (flags 0x07090000) of resource 7's control animation. [LOCAL]
  It is laid out as a blocked `KeyframedValue<Transform>` base and two blocked `KeyframedValue<unsigned__int64>`, all three with no samples.
  The file's class table lists `KeyframedValue<unsigned__int64>` and its interface right after it.
  Read that way, the file round-trips byte for byte.
- A targeted `absoluteNode` with no keys doesn't apply (see [chore values](chore-values.md)), so the value would change nothing. [LOCAL]
- The exe can't load the file: in Ep107's Lab Underground, `ChoreGetLength` gives 0 for it, against 7 and 16.273 for its neighbours `_15` and `_17`.
  [ORACLE ep107 Lab Underground cs_portalNetwork_16]
- `ChoreGetAgents` gives nil for it, and its exchange plays as an exchange with no chore (see [dialog runtime](dialog-runtime.md)).
  [ORACLE ep107 Lab Underground cs_portalNetwork_16 exchange]

## Shared serialization rules

These rules hold for every MetaStream class in both seasons.

### Members [SRC TelltaleToolLib Meta.cpp] [LOCAL]

- Members are serialized in member-list order.
- Members flagged 0x1 (MetaSerializeDisable) are skipped, as are `Ptr<…>` members.

### Blocking [SRC TelltaleToolLib Meta.cpp] [LOCAL]

A member is blocked as `u32 size` (counting itself) followed by its payload, unless its type is blocking-disabled or the member has flag 0x2.
- Not blocked: intrinsics, `bool`, `Symbol`, `Flags`; `Vector2/3/4`, `Quaternion`, `Color`, `Rect`, `BoundingBox`, `TRect<float>`, `LightType`, `ToolProps`; `EnumBase` and `KeyframedValueInterface`, which are 0 bytes.
- Blocked: `String` (u32 length + bytes, no NUL); every container and `Handle`; every class, including enum wrappers; base-class members (flag 0x10).
- Container elements and PropertySet values are not blocked themselves, but their inner class members are. [LOCAL]

### Primitive encodings [SRC TelltaleToolLib Meta.cpp] [LOCAL]

| Type | Encoding |
|---|---|
| bool | ASCII `'0'`/`'1'` |
| Symbol | u64 CRC-64/ECMA-182 of the lowercased string |
| Flags | u32 |
| `DCArray` / `List` / `Set` | u32 count + elements |
| `Map` | u32 count + (key, value) pairs |
| `SArray<T,N>` | N elements |
| `Handle<T>` / `HandleLock<T>` | u64 symbol of the lowercased file name |

An untyped `HandleBase` (e.g. `ChoreResource.mhObject`) is a u64 name, followed only when the name is not 0 by the u64 crc64 of the type name (`Animation`, `Chore`, `LanguageRes`, `SoundEventData`). [LOCAL]
Its block size is 12 when null and 20 when set; TelltaleToolLib lacks this.

### Class table [LOCAL]

- The class table lists only non-intrinsic, non-container classes.
- Vectors, Quaternion, containers and intrinsics never appear; `Color` and `Transform` do.

### Version CRC [LOCAL]

- MSV6: crc32 over (i32 −1 if the class is blocked, else 0), then for each serialized member crc32(name), crc32(u64 crc64(typeName)), crc32(u8 blocked).
  This reproduces S2's `WalkBoxes::Edge` = 0x8091C03F.
- MSV5 uses a variant that is not reproduced; readers look the CRCs up.

### Round trip and quirks [LOCAL]

- Every winning S1 file of the scene, prop, chore, dlog, landb and wbox classes but one (25,424 of 25,425) re-serializes byte for byte under these rules.
- Uninitialised float fields can hold signaling NaNs, so float bits must be kept exactly, not converted through a double.
- PropertySet value types include spellings such as `Set<Color,less<Color>>` and `List<Handle<Animation>>`.

## Extension to root class

The rows come from TelltaleToolLib's `MetaInitialize.h`, and every row matches the shipped files. [SRC TelltaleToolLib MetaInitialize.h] [LOCAL]

| Extension | Root class |
|---|---|
| d3dmesh | D3DMesh |
| d3dtx | T3Texture |
| skl | Skeleton |
| anm | Animation |
| chore | Chore |
| dlog | Dlg |
| landb | LanguageDB |
| lanreg | LanguageRegister |
| llm | LanguageLookupMap |
| prop | PropertySet |
| scene | Scene |
| imap | InputMapper |
| wbox | WalkBoxes |
| font | Font |
| amap | AgentMap |
| ambience | SoundAmbience::AmbienceDefinition |
| bankwavemap | SoundBankWaveMap |
| soundeventbankmap | SoundEventBankMap |
| style | StyleGuide |
| sprite | ParticleSprite |
| particle | ParticleProperties |
| probe | LightProbeData |
| overlay | T3OverlayData |
| dss | DlgSystemSettings |
| epage | EventStoragePage |
| estore | EventStorage |
| preloadpackagerts / preloadpackagertd | PreloadPackage::RuntimeDataScene / …Dialog |
| enl (S2) | EnlightenData ([s2/enlighten.md](../s2/enlighten.md)) |
| bgh / bgm (S2) | BlendGraph / BlendGraphManager |
| tmap (S2) | TransitionMap |

### Other file types [LOCAL]

- `t3fxpack` is a nested ZCTT container.
  S2 ships 5 packs, `MC2_pc_Shaders{_mem,02..05}.t3fxpack`.
  The inflated stream starts with the u32s `0x844ff3c8`, 157, the program count (86,439 in `_mem`), the shader count (35,320) and the header size (7,691,280), after which the shaders follow.
  Every S2 shader is DXBC Shader Model 5.0 (SHEX vs_5_0/ps_5_0), with no D3D9 CTAB bytecode: S2's renderer is D3D11, and Minecraft2.exe imports d3d11.dll and no d3d9, d3dx or d3dcompiler.
- `t3fxpreloadpack` has the magic `D1 0A E1 87`.
- `sfk` has the magic `SFPK`.
- `vpj` is XML; `log` and `txt` are plain text; `lua` is LEn (see [lua](lua.md)).
- `lastused`: 14 empty files in S2.
- `.dlg`, `.langdb`, `.vox` and `.lenc` do not occur in MCSM.

The most common extensions: [LOCAL]
- S1: chore 54,586 · anm 41,938 · d3dmesh 33,159 · wav 25,975 · d3dtx 17,816.
- S2: anm 29,804 · d3dmesh 23,271 · chore 18,673 · wav 14,473 · d3dtx 12,228.

## Event stores (`.estore`, `.epage`) [LOCAL S1 generatedLog10xA/B, byte-exact round trip] [EXE 0x9322e0, 0x932310, 0x932340, 0x623100–0x624260]

An `EventStorage` (`.estore`) holds a named event log; old events are flushed to `EventStoragePage` files (`.epage`, named `<store stem>_Page<n>.epage`).
The engine side (event logging and its Lua calls) is in [saves](engine-api/saves.md) "Event logs".

- `.estore` holds `mVersion` (0), `mSessionID` (u64, a Unix time), `mPages` (DCArray of `{mhPage: Handle<EventStoragePage>, mMaxEventID}`), `mName`, `mLastEventID` (the last id the store gave) and `mEventStoragePageSize` (32768, from EventLog.lua's `EventLogCreate(…, 32768)`).
  Then comes a bool (`'1'`) and, when it is set, the open page as an inline `EventStoragePage`.
- `.epage` holds `mVersion`, `mSessionID` and `mFlushedNameOnDisk`, then a u32 count and the events.
  `mFlushedNameOnDisk` is empty or the name the page had when it was flushed; the shipped 102A pages were `_saveslot1_id_Page<n>.epage`, so the generated logs are copies of a save slot's log.
- An event is an `EventLoggerEvent` (`mEventID` u32, `mMaxSeverity` i32, 10 in every shipped event) followed by a block.
  The block is a u32 key count, then per key a u32 (0 in every shipped event), the key Symbol (u64), a u32 value count and the values.
  A value is a kind byte, 8 bytes and a level byte (0x0a): kind 0 a Symbol, 1 an int64, 2 a double.
  Lua strings are logged as the Symbol of their text (CRC-64 of the lowercased text), so a dialog node's event holds `Symbol("{GUID}")`, the node's id in the dlog.
- Ids rise through the store with gaps (the events the log didn't keep).
  generatedLog101A has 2,183 events (ids 2–3072, three pages plus the open page); 101B has 2,085 (ids 2–2907).
- One page, `generatedLog105A_Page1546.epage`, has its default section compressed (ZCTT, bit 0x80000000 of the default size).
  The inflated section is the page's value followed by the last chunk's zero padding.
  All 64 shipped pages round-trip byte for byte when the stored container is written back unchanged.
  Ep106 reads Ep105's choices from that page.
- Every page's debug section is compressed (bit 0x80000000 of the debug size; the section is a ZCTT container) and holds the Symbols' strings ("Executing Dialog Node", "{F4BCBB3A-…}").
- The shipped logs are in the `Menu` sets (winners in `PC_108_Menu`): `generatedLog101A/B` … `generatedLog107A/B`; S1's `generatedlog103A/B` are lowercase.

## Audio file types [LOCAL]

Layouts and the Telltale side are in [audio](audio.md) and [fmod-bank](fmod-bank.md).

- `.wav` files are not RIFF; each is a single-sample FSB5 container (version 1, one sample).
  Codec mode 11 (MPEG) in S1 and 15 (Vorbis) in S2, mostly 44.1 kHz mono; codec ids follow vgmstream. [SRC vgmstream fsb5.c]
  FSB5 Vorbis stores no setup header, only a CRC32 `setup_id`; all 16 setups in use are byte-identical to stock libvorbisenc 1.3.7 output.
  The exceptions are 383 S1 `*.wav.private.0` files, which are standard RIFF PCM16 at 44.1 kHz.
- `.bank` files are standard FMOD Studio banks: RIFF form `FEV `.
  The format version is 63/59 in S1 and 88/86 in S2.
  Banks with audio carry an unencrypted FSB5 (Vorbis) in an `SND ` chunk; `*.strings.bank` files have none.
  The runtime is FMOD Studio API 1.06.02 in S1 and 1.09.04 in S2, from the DLL version info.
  FMOD states that 2.x loads older banks, and FMOD 2.04 dropped decoding of old MPEG FSBs. [SRC FMOD release notes]

## Symbol sources

- Type names are recovered by normalising identifier-like strings from `GameApp.exe` / `Minecraft2.exe` as in "MetaStream" and hashing them. [LOCAL]
- TelltaleToolKit's `minecraft-story-mode-*.vdb.json` version databases resolve all 2,689 S1 class-table entries. [SRC TelltaleToolKit versiondb] [LOCAL]
- The class tables of all 61,326 winning S2 meta files list 370 classes, every one named. [LOCAL]
- TelltaleToolKit's `minecraft-story-mode-season-2-2017.vdb.json` has wrong version CRCs for DlgLineCollection, DlgLine, LogicGroup::LogicItem and the Enlighten classes; the class tables give the right ones. [LOCAL]
- With S2's class tables, these S2 classes round-trip byte for byte: every chore, dlog, landb, scene, prop, anm, wbox, imap, skl, sprite, overlay, tmap, bgm, amap, estore, epage, soundeventbankmap, dss, llm and preload package. [LOCAL]
  The fixes they needed (class versions, older layouts in `adv_prisonMaze.scene`, `.dss`, `.llm`, bit sets) are in [s2/data-files](../s2/data-files.md), `T3MaterialData` in [s2/materials](../s2/materials.md) and CSPK2 in [animation](visual/animation.md).
- S2 layouts not yet known: `.enl` (see [enlighten](../s2/enlighten.md)), `.probe` (`TetrahedralMeshData`) and `.bgh`, one codec each, besides T3Texture v9 and D3DMesh v45. [LOCAL]

Meshes, textures, skeletons and animations are in [meshes](visual/meshes.md), [textures](visual/textures.md) and [animation](visual/animation.md); scene, prop and wbox in [scene](scene.md); dlog and landb in [dlg](dlg.md); chores in [chore](chore.md); the script API in [lua-api](lua-api.md).

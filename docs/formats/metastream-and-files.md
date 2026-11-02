# MetaStream containers and file types

Tags as in [ttarch2.md](ttarch2.md).

## MetaStream

Which games use which version [LOCAL]:
- **S1:** every meta file is **MSV5** (`5VSM` on disk).
- **S2:** **MSV6** (`6VSM`), except 25 `.vers` files, which are `5VSM`.
- MBIN, MBES, MTRE and MCOM were not seen anywhere.

MSV5 and MSV6 have the same layout [SRC TTL `Meta.cpp` L356-414, L438-550; LOCAL]:

```
u32 magic; u32 defaultSize; u32 debugSize; u32 asyncSize   // bit31 of a size = section compressed (none seen)
u32 n; n × { u64 typeCrc; u32 versionCrc }
default section, debug section, async section
```

So the file size is `20 + 12n + default + debug + async` [LOCAL, exact].

- **typeCrc** is the CRC-64/ECMA-182 of the lowercased *internal* type name. That is the MSVC typeid name with `class `, `struct `, `enum ` and `std::` removed, spaces removed, and `basic_string<…>` turned into `String`. Examples: `Handle<D3DMesh>`, `ChoreAgent::Attachment`. [SRC TTL `TelltaleToolLibrary.cpp` L925-965]
- **versionCrc**: treat as opaque. The same type has different CRCs in S1 and S2 (e.g. Chore 0x90E0AB0F vs 0x6D15C088), so the layouts changed between seasons.
- The first class-table entry is the file's root class [LOCAL].
- **One S1 class has no name we can find:** typeCrc `691c7ae3b992f499`, versionCrc `69aba9f4`, in `env_labMesaUnderground_cs_portalNetwork_16.chore` (Ep107) only. No TTK version database lists it, and no type string in GameApp.exe (every RTTI name, demangled and wrapped in the KeyframedValue/CompressedKeys/SingleValue templates, and every other string) hashes to it. It is one Animation value: the kind-7 targeted `absoluteNode` (flags 0x07090000) of resource 7's control animation, laid out as a blocked `KeyframedValue<Transform>` base and two blocked `KeyframedValue<unsigned__int64>`, all three with no samples. The file's class table lists `KeyframedValue<unsigned__int64>` and its interface right after it. `telltale` reads it as `Unnamed_691c7ae3b992f499` (unnamed_types.dart) and the file round-trips byte for byte. With no keys, a targeted `absoluteNode` doesn't apply (narrative.md "Clip movers"), so the value would change nothing. [LOCAL] **The exe can't load the file:** in Ep107's Lab Underground, `ChoreGetLength` gives 0 for it (7 and 16.273 for its neighbours `_15` and `_17`) and `ChoreGetAgents` nil, and its exchange plays as one with no chore (dialog-runtime.md, Exchange) [ORACLE 2026-10-27, VM 1, `data/reference/oracle/ep107-bringup`]. So the slicer lists it as unresolved, "exe cannot load" (telltale `ExeCannotLoadError`, `UnnamedType.exeKnows`), and the runtime treats it as missing.

## Extension → root class

From TTL `MetaInitialize.h`; every row was checked against real files [LOCAL].

**Meta classes:**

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
| enl (S2) | EnlightenData ([enlighten.md](enlighten.md)) |
| bgh / bgm (S2) | BlendGraph / BlendGraphManager |
| tmap (S2) | TransitionMap |

**Other formats:**
- `t3fxpack`: a nested ZCTT container. **S2** (5 packs, `MC2_pc_Shaders{_mem,02..05}.t3fxpack`) [LOCAL, `_mem` and `02` inflated 2026-11-02]:
  - The inflated stream starts with u32s `0x844ff3c8`, 157, the program count (86,439 in `_mem`), the shader count (35,320) and the header size (7,691,280), after which the shaders follow.
  - Every shader is **DXBC Shader Model 5.0** (SHEX vs_5_0/ps_5_0). There is no D3D9 CTAB bytecode: S2's renderer is D3D11 (Minecraft2.exe imports d3d11.dll and no d3d9/d3dx/d3dcompiler).
- `t3fxpreloadpack`: magic `D1 0A E1 87`.
- `sfk`: magic `SFPK`.
- `vpj`: XML. `log` / `txt`: plain text. `lua`: LEn.
- `lastused`: 14 empty files in S2.

Not present in MCSM: `.dlg`, `.langdb`, `.vox`, `.lenc`.

Most common extensions:
- S1: chore 54,586 · anm 41,938 · d3dmesh 33,159 · wav 25,975 · d3dtx 17,816
- S2: anm 29,804 · d3dmesh 23,271 · chore 18,673 · wav 14,473 · d3dtx 12,228

## Event stores (`.estore`, `.epage`) [LOCAL: S1's generatedLog10xA/B, round-trip byte-exact; EXE 0x9322e0, 0x932310, 0x932340, 0x623100–0x624260]

An `EventStorage` (`.estore`) holds a named event log; old events are flushed to `EventStoragePage` files (`.epage`, named `<store stem>_Page<n>.epage`).
- **`.estore`**: the members `mVersion` (0), `mSessionID` (u64, a Unix time), `mPages` (DCArray of `{mhPage: Handle<EventStoragePage>, mMaxEventID}`), `mName`, `mLastEventID` (the last id the store gave), `mEventStoragePageSize` (32768: EventLog.lua's `EventLogCreate(…, 32768)`). Then a bool (`'1'`) and, when set, the open page: an `EventStoragePage` inline.
- **`.epage`**: `mVersion`, `mSessionID`, `mFlushedNameOnDisk` (empty, or the name the page had when it was flushed: the shipped 102A pages were `_saveslot1_id_Page<n>.epage`, so the generated logs are copies of a save slot's log). Then a u32 count and the events.
- **An event** is an `EventLoggerEvent` (`mEventID` u32, `mMaxSeverity` i32, 10 in every shipped event) followed by a block: u32 key count, then per key a u32 (0 in every shipped event), the key Symbol (u64), a u32 value count and the values. A value is a kind byte, 8 bytes and a level byte (0x0a): kind 0 a Symbol, 1 an int64, 2 a double. Lua strings are logged as the Symbol of their text (CRC-64 of the lower-cased text), so a dialog node's event holds `Symbol("{GUID}")`, which is the node's id in the dlog.
- Ids rise through the store with gaps (the events the log didn't keep, see engine-api.md "Event logs"). generatedLog101A: 2,183 events (ids 2–3072, three pages + the open page); 101B: 2,085 (2–2907).
- One page, `generatedLog105A_Page1546.epage`, has its *default* section compressed the same way (ZCTT, the default size's bit 0x80000000). The inflated section is the page's value followed by the last chunk's zero padding; `MetaFile` inflates it before reading and writes the stored container back on a round trip (all 64 shipped pages byte-exact) [LOCAL]. Ep106 reads Ep105's choices from it.
- The page files' debug section is compressed (the MSV5 header's debug size has bit 0x80000000; the section is a ZCTT container) and holds the Symbols' strings ("Executing Dialog Node", "{F4BCBB3A-…}"). `MetaFile.debugStrings` inflates it.
- The slicer writes each store's merged events to `estores/<name>.json` (`slice_choice_logs.dart`) and typed-JSON records under `json/estore`, `json/epage`.
- The shipped logs are in the `Menu` sets (winners in `PC_108_Menu`): `generatedLog101A/B` … `generatedLog107A/B` (S1's `generatedlog103A/B` are lower-case).

## Audio

- **`.wav` files are not RIFF** [LOCAL]. Each is a single-sample **FSB5** container (version 1, one sample).
  - Codec mode 11 = **MPEG** in S1, 15 = **Vorbis** in S2. Mostly 44.1 kHz mono.
  - Codec ids per vgmstream `fsb5.c` L172-270.
  - FSB5 Vorbis stores no setup header, only a CRC32 `setup_id`. **Resolved:** all 16 setups in use are byte-identical to stock libvorbisenc 1.3.7 output, so we can regenerate them (see [audio.md](audio.md)).
  - Exception: 383 S1 `*.wav.private.0` files are standard RIFF PCM16, 44.1 kHz.
- **`.bank` files are standard FMOD Studio banks** [LOCAL]: RIFF form `FEV `.
  - Format version 63/59 in S1 and 88/86 in S2.
  - Banks with audio carry an unencrypted FSB5 (Vorbis) in an `SND ` chunk; `*.strings.bank` files have none.
  - Engine runtime: FMOD Studio API **1.06.02** (S1) and **1.09.04** (S2), read from the DLL version info.
  - FMOD states that 2.x loads older banks; pin 2.03.03–2.03.x, because 2.04 dropped decoding of old MPEG FSBs. Not yet load-tested. Details are in [audio.md](audio.md).

## Symbol sources (type name ↔ CRC64)

- **Primary plan:** harvest identifier-like strings from `GameApp.exe` / `Minecraft2.exe`, normalise them as above, and hash them.
- **Reference:** TelltaleToolKit `data/versiondb/minecraft-story-mode-*.vdb.json` resolved 2,689/2,689 S1 class-table entries; S2 had 3 unknown types.
- **S2 registry** (2026-11-02, s2survey) [LOCAL]:
  - **What the files hold:** the class tables of all 61,326 winning S2 meta files list 370 classes, every one named. Per class and version: `data/evidence/s2survey/lua/s2_class_versions.json`.
  - **How it was built:** `packages/telltale/tool/gen_meta_types.dart` was run on TTK's `minecraft-story-mode-season-2-2017.vdb.json` (prefix s2), giving 648 types. The versions it gets wrong or lacks were then taken from those class tables (`s2_pick.txt`; the generator patch is in `research/2026-11-02/s2survey/make_s2_registry.sh`). TTK's S2 vdb has wrong version CRCs for DlgLineCollection, DlgLine, LogicGroup::LogicItem and the Enlighten classes.
  - **What then round-trips byte-exact:**
    - chore 9,886/9,889;
    - dlog 77/77, landb 770/770;
    - scene 153/154;
    - wbox, imap, skl, sprite, overlay, tmap, bgm, amap, estore, epage and soundeventbankmap, all files.
  - **Still failing:**
    - prop 4,444/4,734: the 290 failures carry `T3MaterialData`;
    - `.enl`, `.probe`, `.dss`, `.llm`, `.bgh` and the preload packages: one codec each;
    - three chores: `KeyframedValue<SoundEventName<2>>::Sample` and a `ParticleInverseKinematics`;
    - `adv_prisonMaze.scene`: a `T3LightSceneInternalData` version.
  - Run log: `data/evidence/s2survey/lua/s2_meta_check_full.txt`.

See also [visual.md](visual.md) for mesh, texture, skeleton and animation layouts (including both compressed animation codecs), [narrative.md](narrative.md) for the class layouts of scene, prop, chore, dlog, landb and wbox, [audio.md](audio.md), and [lua-api.md](lua-api.md).

# Narrative/logic formats and audio: research report (2026-10-10)

> **Provenance.** This is a research agent's full report, kept for the record. The curated, authoritative version is in `docs/formats/narrative.md`, `docs/formats/audio.md` and `docs/formats/lua-api.md`. Scripts: `research/2026-10-10/{narrative,lua,audio}/`. Derived dumps, which contain game-derived content and are kept off-repo: `/Volumes/external/mcsm-data/research/2026-10-10/narrative/`.

**Scope:** MCSM S1 (GOG PC, MSV5) first, with S2 (MSV6) differences noted. The vertical slice is S1 Ep101 *ForestTreehouse*.

**Tags:**
- **[LOCAL]**: verified on our files with a throwaway parser; each tag says how.
- **[SRC]**: community reference, used to learn facts only, no code copied.
- **[INF]**: inference.

**Pinned sources:**
- TTL = LucasSaragosa/TelltaleToolLib @ `ecf45ba32f272161af24d6098c6260f309210cc7`.
- TTK = iMrShadow/TelltaleToolKit @ `07447b60c7ce473210b44350bb1d6031ebc14d8d`.
- vgmstream @ `7dc938fa2f210943b37c7b6511852b516ef432ab`.
- Telltale-Editor @ `347e5e6b58c8bbea9643b2d633cceda119fc7b83`.
- frostbone25/TelltaleLuaScriptingDocumentation @ `38c3c571cd5793732264171dc943577a0ac10f7c`.

**How "[LOCAL] parse" was done.** `narrative/meta.py` is a Python MSV5/MSV6 reader of about 300 lines.
- It is driven by the member lists in TTK `data/versiondb/global.vdb.json`. That file is keyed by (type, versionCrc) and contains our exact S1 and S2 CRCs for every narrative type.
- Custom serializers were added after reading TTL.
- MSV5/6 wraps almost every non-intrinsic member in a `u32 blockSize`. The parser asserts that every block ends exactly where it says and that the default section is fully consumed.

Results, byte-exact:

| File type | S1 | S2 |
|---|---|---|
| .scene | 200/200 | 153/154 |
| .wbox | 84/84 | 49/49 |
| .prop | 6332/6334 | 1299/1299 (`a*.prop` subset) |
| .chore | 950/950 | 1094/1094 (`env_b*`) |
| .dlog | 121/121 | 77/77 |
| `*english.landb` | 121/121 | 77/77 |

- The S2 scene failure is in Enlighten/lightmap data (`T3LightSceneInternalData`, two vdb versions).
- The 2 S1 prop failures are dev-only chorecorder props that use an unknown value type.

## 0. MetaStream rules common to everything below

**Class table**
- The class table lists only non-intrinsic, non-container classes.
- `DCArray`/`Map`/…, int/float/bool/String/Symbol and Vector2/3/4/Quaternion never appear, even when used. `Color` and `Transform` do appear.

**Which members are serialized** [SRC TTL `Meta.cpp` L1551-1640; LOCAL]
- Members are serialized in member-list order.
- Members with member flag 0x1 (MetaSerializeDisable) are skipped.
- `Ptr<…>` members (`mpAgent`, `mpChore`) are skipped.

**Blocking** [SRC TTL `Meta.cpp` L550-630, L1673-1715]
- A member is blocked (`u32 size` including itself, then the payload) unless its type is blocking-disabled or the member has flag 0x2.
- **Not blocked:**
  - all intrinsics, `bool`, `Symbol`, `Flags`;
  - `Vector2/3/4`, `Quaternion`, `Color`, `Rect`, `BoundingBox`, `TRect<float>`, `LightType`, `ToolProps`;
  - `EnumBase` and `KeyframedValueInterface`, which are 0 bytes.
- **Blocked:**
  - `String` (payload is u32 len + bytes, no NUL);
  - every container and `Handle*`;
  - every class, including enum wrappers, e.g. `SoundFootsteps::EnumMaterial` = `[u32 8][i32]`;
  - base-class members (`Baseclass_X`, flag 0x10).
- Container elements and PropertySet values are not blocked themselves; only their inner class members are.

**Primitive encodings**

| Type | Encoding |
|---|---|
| bool | ASCII `'0'`/`'1'` |
| Symbol | u64 CRC-64/ECMA-182 of the lowercased string |
| Flags | u32 |
| DCArray / List / Set | u32 count + elements |
| Map | u32 count + (key, value) pairs |
| SArray<T,N> | N elements |
| Handle<T> / HandleLock<T> | u64 symbol of the lowercased file name |

- **New finding:** an untyped `HandleBase` (`ChoreResource.mhObject`) is a u64 name, followed (only when the name ≠ 0) by a u64 type CRC64 such as crc64("Animation"/"Chore"/"LanguageRes"/"SoundEventData"). Block size is 12 when null and 20 when set. TTL does not have this.

**Version CRC** [LOCAL]
- The MSV6 formula was reproduced on S2: `crc32(i32 -1 if class blocked else 0)`, then for each serialized member crc32(name) → crc32(u64 crc64(typeName)) → crc32(u8 blocked). `WalkBoxes::Edge` gives 0x8091C03F, matching the file. [SRC TTK `src/TelltaleToolKit/Meta/Reflection/MetaClass.cs` L41-104; TTL `Meta.cpp` L1673-1715]
- The MSV5 variant was not reproduced. Readers only need to look CRCs up.

**Symbol coverage**
- File symbols resolve 100% from the archive name tables.
- 77.5% of PropertySet key occurrences in S1 props and scenes resolve via strings in `GameApp.exe` plus TTK `data/hashdb/PropertySet-Keys.txt`.

## 1. Scene (`.scene`)

Layout: S1 `Scene` fc6959f2 / `Scene::AgentInfo` a1094dee; S2 64d0d306 / 98207049. The member lists are the same in both. [SRC TTK vdb L29281, L29405; TTL `Types/Scene.h` L315-343; LOCAL]

```
Scene: (mTimeScale, mbActive: 0x1 skipped) bool mbHidden; String mName [b]; (mAgentList 0x1 → custom tail);
       DCArray<HandleLock<Scene>> mReferencedScenes [b];
       tail: [block] u32 nAgents; nAgents × AgentInfo (AgentInfo itself not blocked)
AgentInfo: (mpAgent skipped) String mAgentName [b]; PropertySet mAgentSceneProps [b]
```

**adv_forestTreehouse.scene** [LOCAL: 80705/80705 bytes]

- 287 agents and no referenced scenes.
- **Every agent has three props:** `Scene: Start Visibility` (bool), `Scene: Transient` (bool) and `Scene: Location Info` (`LocationInfo{String mAttachmentAgent [b]; Symbol mAttachmentNode; Transform{Quaternion mRot; Vector3 mTrans}}`). Transform and parenting are therefore properties: agents attach to groups, to characters' bones (e.g. `wrist_R`), and cameras attach to characters.
- **Parent props:** each agent's PropertySet has parents, almost always `<agent>.prop`. Meshes live there, e.g. `adv_forestTreehouse_meshesA.prop`: `D3D Mesh: Handle<D3DMesh>`, parent `module_renderable.prop`. The scene only overrides changed keys.
- **Scene agent** (`adv_forestTreehouse.scene`, parent `adv_forestTreehouse.prop` → `scene.prop` → `module_scene.prop`):
  - fog and LightEnv settings;
  - `LightEnv Probe Data: Handle<LightProbeData>`;
  - `Scene Audio Event Banks: DCArray<FileName<SoundEventBankDummy>>` = 101 / 101 Streaming / 101 Music .bank;
  - via the prop: `Walk Boxes` = `adv_forestTreeHouse.wbox`, `Scene - Dialog` = `env_forestTreehouse.dlog`, `Scene - Dialog Node` = `cs_treeHouse`.
- **Agent kinds**, by parent prop:
  - meshes;
  - 40 lights (`light.prop` → `module_light.prop`; `Light Type: LightType{i32}` — 0 Directional, 1 Point, 2 Local Ambient, 3 Directional Shadows … 10 [SRC TTL `MetaInitialize.h` L3862-3876]; `Light Color`, `Light Intensity`, `Light Min/Max Distance`, `Light Groups`, `Render Lighting Groups: Map<Symbol,Symbol>`);
  - 25 cameras (`module_camera.prop`, `cam_lensKit.prop`: `Field of View`, `Clip Plane - Near/Far`, `Lens - *`);
  - characters (via `skM1_jesse.prop` etc.) and animals;
  - groups, triggers, struggle/QTE helpers;
  - audio interface/emitter agents.
- **Value types used:**

  | Type | Count |
  |---|---|
  | bool | 1263 |
  | LocationInfo | 287 |
  | Map<Symbol,Symbol> | 158 |
  | float | 131 |
  | Vector3 | 101 |
  | Color | 41 |
  | Set<Symbol> | 39 |
  | LightType | 31 |
  | Handle<T3Texture> | 14 |
  | SoundEventName<0/1/2> | 14 |
  | AnimOrChore | 12 |

  Also present: Footsteps2::FootstepBank, BlendMode, Handle<Chore/PropertySet/Dlg/LightProbeData>, DCArray<…>.

**S2:** same structure, plus Enlighten/lightmap value types.

## 2. PropertySet (`.prop` and embedded)

Layout: S1 6fb5e7ba, S2 21f2bcc9. [SRC TTL `Types/PropertySet.h` L242-448; TTK vdb L27394; LOCAL]

```
i32 mPropVersion (=2 in all 6332 S1 props); u32 mPropertyFlags (0x100 in 5925, 0 in 405 module_* props; 0x400 = embedded parent — never seen)
[block] u32 nParents; nParents × u64 Symbol(parent .prop file name)
        u32 nTypes; nTypes × { u64 crc64(typeName); u32 n; n × { u64 crc64(keyString); value (type rules, unblocked) } }
```

- 102 distinct value types appear across S1 props and scenes, and all resolve from TTK type names plus template spellings.
- **adv_forestTreehouse.prop** [LOCAL, 120/120 bytes]: v2, flags 0x100, parent `scene.prop`, keys `Scene - Dialog Node` (String), `Scene - Dialog` (Handle<Dlg>), `Walk Boxes` (Handle<WalkBoxes>).
- **Inheritance:** parents form a DAG. Example: `skM1_jesse.prop` (70 keys) → `player.prop` → `character.prop` → `module_renderable`, `module_footsteps2`, `module_lipsync`, `module_skeleton`, `module_style`, `module_walk_animator`, `speaker` (→ `module_voicespeaker`), …
  - Parent counts across S1 props: 0:179, 1:1733, 2:4041, 3:317, 4:52, 5:7, 7:2, 23:1.
  - Lookup order is local first, then parents in list order [SRC/INF]. Precedence was not engine-verified.

## 3. Chore (`.chore`)

Types: S1 Chore 90e0ab0f, ChoreResource 0e62c104, ChoreAgent e7b83a02, Block 869f4069. [SRC TTK vdb L7849/L8657/L8049; TTL `Types/Chore.h` L116-222, L601-650, `Types/EventStorage.cpp` L10-59, `Types/Animation.h` L59-275; LOCAL]

```
Chore: String mName[b]; Flags; f32 mLength; i32 mNumResources; i32 mNumAgents; PropertySet mEditorProps[b];
       String mChoreSceneFile[b]; i32 mRenderDelay; LocalizeInfo[b]{Flags};
       DependencyLoader<1>[b] = bool; if '1': u64 crc64("DCArray<String>") + DCArray<String>;
       ToolProps (unblocked) = bool '0'; Map<Symbol,WalkPath> mWalkPaths[b] (WalkPath tail: u32 n × {u64 segTypeCrc, seg});
       tail: mNumResources × ChoreResource; mNumAgents × ChoreAgent (no outer blocks)
ChoreResource: i32 mVersion(2); Symbol mResName; f32 mResLength; i32 mPriority; Flags; String mResourceGroup[b];
       HandleBase mhObject[b]; Animation mControlAnimation[b]; DCArray<Block{f32 start,f32 end,bool loop,f32 scale}> mBlocks[b];
       8 × bool (mbNoPose, mbEmbedded, mbEnabled, mbIsAgentResource, 4 view flags); PropertySet mResourceProperties[b];
       Map<String,float>[b]; i32 mAAStatus;  tail if mbEmbedded: u64 typeCrc ×2 + embedded object (e.g. a whole Chore)
ChoreAgent: String mAgentName[b]; Flags; DCArray<int> mResources[b] (indices); Attachment[b]{bool; String mAttachTo[b];
       String mAttachToNode[b]; Vector3; Quaternion; bool; bool}; ActorAgentBinding[b]{String}; Rule mAgentEnabledRule[b]
Animation (control): i32 mVersion(4); Flags; Symbol mName; f32 mLength; f32 mAdditiveMask; ToolProps bool;
       [block] u32 nValues; u32 dataBufSize; u32 nTypes; nTypes×{u64 typeCrc,u16 count,u16 ver};
       values = KeyframedValue<T>: [b]{[b]{Symbol mName; i32 mFlags}} ; T mMinVal; T mMaxVal; [b]DCArray<Sample{f32 time; bool interp; i32 tangent; T value}>;
       u32 flags×nValues; u16 marker (present even if nValues==0 — TTL misses this); if 0: u64 name×nValues
```

**Resource kinds** [LOCAL]
- **Animation** (.anm): body, face and additive layers. Curves: `time`, `contribution`, `additive`.
- **Chore:** nested chores such as blinks, `to<Mood>` and idles; they can be embedded.
- **LanguageRes:** a voice line. Name = crc64("<landbId>.lang"); the block gives the start time. Resource props: `Sound Data: Play in 3d On Chore Agent`, `Audio Agent Properties`. Curves: `LangRes Volume`, `pitch`, `Reverb Wet Level`, …
- **SoundEventData:** an FMOD one-shot. Name = crc64("{event-guid}"); blocks give the trigger times.
- **Agent property tracks** (`mbIsAgentResource`, no object, mResName = crc64(agentName)):
  - flags 0x8: keyframed property keys. Seen: `Runtime: Visible` (KV<bool>), `Active Camera` (KV<String>), `Lens - Current Lens` (KV<Handle<PropertySet>>), `Style Idle`/`Style Guide` (KV<String>), `Sound Event Emitter - Event Name/Play/Volume`, `Sound Ambience - Definition/Play`, `Sound Reverb - Snapshot` (KV<SoundEventName<1>>), `Scene: Location Info`.
  - flags 0x10: procedural transform tracks (`contribution`, `absoluteNode: KV<Transform>`).
- **Resource props seen:** `Chore- Agent Name Remap: Map<String,String>`, `Chore Resource- Targeted Blocking Agent Names: KeyframedValue<unsigned__int64>`.

**Verified examples**
- `adv_forestTreehouse_reubenInTreehouseIdle.chore` [LOCAL, 24562/24562 bytes]: 60 s, 37 resources, 1 agent. Resources: 32 .anm on timed blocks; 3 chores (a base idle looping 0–60 s, a blink, `toNormalA`); 2 agent tracks.
- `env_forestTreehouse_cs_treeHouse_1.chore` [LOCAL, 92563/92563 bytes]: 13.45 s, 139 resources (3 LanguageRes, 62 anm, 30 chores of which 1 embedded, 9 SoundEventData, 35 agent tracks), 25 agents. Scene file `logic.scene`; depends on `env_forestTreehouse.dlog`.

**S2:** `mAAStatus` becomes `AutoActStatus`; sample member flags change; adds KV<Quaternion/Vector2/ScriptEnum/Handle<SoundData>>. All 1094 sampled chores parse with the same code.

## 4. Dialog (`.dlog`, root `Dlg`)

Types: S1 Dlg a9817ccf, DlgNode 3342ae29. [SRC TTK vdb L15741-17100; TTL `Types/Dialog.h`; LOCAL]

```
Dlg: [b]DlgObjIDOwner{DlgObjID{Symbol}}; [b]TaskOwner{u32}; String mName; i32 mVersion; DlgObjID mDefFolderID;
     LanguageDB mLangDB (EMPTY in MCSM); u32 mProjectID; Symbol mResourceLocationID; i32 mChronology; Flags;
     DependencyLoader<1>; PropertySet mProdReportProps; JiraRecordManager [b, empty]; bool mbHasToolOnlyData
     tail: u32 nFolders × DlgFolder; u32 nNodes × {u64 crc64(nodeClass); node}; bool toolFlag
DlgChildSet / DlgConditionSet = u32 n × {u64 crc64(class); object}
DlgNode base: DlgObjIDOwner; DlgVisibilityConditionsOwner{bool mbDiesOff; Flags; DlgDownstreamVisibilityConditions{Flags;i32};
     String mScriptVisCond (Lua); if Flags&1: Rule}; DlgObjectPropsOwner{Flags; &1 user PS, &2 production PS, &4 tool PS};
     TaskOwner; DlgNodeLink mPrev; DlgNodeLink mNext; Symbol mName; Flags; i32 mChainContextTypeID
DlgNodeLink = {DlgObjIDOwner (target id); i32 mRequiredCCType}
DlgChild = {DlgChainHead{DlgObjIDOwner (own id); DlgNodeLink mLink (first node of chain)}; Symbol mName; vis; props; DlgNodeLink mParent}
```

**Node members (after the base)**
- **Start:** PropertySet.
- **Exchange:** f32 mPriority; Handle<Chore> mhChore; base; DCArray<Entry{i32 mID, i32 mType}>. Tail: if mFlags&1 a NoteCollection (never seen); if &2 a `DlgLineCollection{UID::Generator; Map<int, DlgLine{UID::Owner; DlgObjIDOwner; LanguageResProxy{u32 mID}}>}`.
- **Text:** LanguageResProxy.
- **Choices:** mChoices (DlgChoice = DlgChild + DlgConditionSet), mPreChoice, mPostChoice.
- **Conditional:** mCases (DlgConditionalCase).
- **Logic:** Rule.
- **Script:** String mScriptText (Lua), bool mbBlocking, bool mbExecuteOnInstanceRetire.
- **Jump:** mJumpToLink, Symbol mJumpToName, mJumpTargetClass (1 name / 2 parent / 3 after-parent-wait), mJumpBehavior (1 jump / 2 jump+return / 3 return), mChoiceTransparency, mVisibilityBehavior, Handle<Dlg>.
- **Idle:** Handle<Chore> mhIdle, ints, f32 transition time, mIdleSlot.
- **Wait:** DlgConditionSet.
- **Chore:** Handle<Chore>, i32, bool loop.
- **Sequence:** elements, playback mode, DlgNodeCriteria.
- **Parallel:** S1 only. **CancelChoices, StoryBoard:** S2 only.

**Conditions and rules**
- Conditions: `DlgConditionInput` (empty = the player's pick), `DlgConditionTime{i32, f32 seconds}`, `DlgConditionRule{Rule}`.
- `Rule{String mName; String mRuntimePropName; Flags; LogicGroup mConditions, mActions, mElse; String mAgentCategory}`.
- `LogicGroup{i32 op; Map<String agent, LogicItem>; DCArray<LogicGroup>; i32; i32; String}`.
- `LogicItem{PropertySet base (key → value); String; Map<Symbol,bool> negate; Map<Symbol,int> comparison; Map<Symbol,int> action}`.

**env_forestTreehouse.dlog** [LOCAL, 110003/110003 bytes]

- **289 nodes:**

  | Node type | Count |
  |---|---|
  | Exchange | 89 |
  | Start | 47 |
  | Script | 47 |
  | Logic | 38 |
  | Jump | 27 |
  | Idle | 13 |
  | Choices | 8 |
  | Wait | 8 |
  | Text | 5 |
  | Marker | 3 |
  | Notes | 2 |
  | Conditional | 2 |

- **Folders:** 6, holding 50 folder children.
- **Node-owned children:** 52 (32 DlgChoice, 8 pre, 8 post, 4 conditional cases).
- **Entry points:** folder child → `mLink` → a DlgNodeStart whose mName is the entry name (`cs_*`, `logic_*`, `use_*`, `choreScrubber_*`, `timer_*`, `action_*`). The scene's `Scene - Dialog Node` picks the entry. Chores are named `env_forestTreehouse_<start>_<n>.chore`.
- **Edges:**
  - `mNext`: 194 point to another node; 95 point to the end-of-chain sentinel `0x988d0903f713877b`, the same constant in every S1/S2 dlog checked.
  - `mPrev` of a chain head points to its owning child.
  - Child `mLink` points to the first node (95 of 102; 7 empty).
  - Every link carries `mRequiredCCType` 1/2/3.
- **Choices:** DlgConditionInput, plus user props `Choice Display Text: LanguageResProxy` (24, all present in the English landb) or `Choice - Default: bool`. 25 nodes carry `Dialog - Mode: ScriptEnum:DialogMode` (= `{String mCurValue}`).
- **Consequences ("remembers"):**
  - Logic-node actions set properties, e.g. `logic_game['1 - Build Choice']=1`, `logic_inventory['Inventory - Flint and Steel']=1`, `Reuben['Game Selectable']=true`.
  - Script nodes run Lua: Struggle_Enter/Exit, Notification_ShowChoice / ShowTutorial, CameraActivate, RenderDelay, Yield, Dialog_StopBackground, Navigate_Enable, Checkpoint, Wait, Game_PreloadScene, Game_EndScene (to `ForestStage`), PlayerChoice_SetSFXGender.
  - Conditions read the same properties back.
  - Across S1: 1454 conditional cases with a Rule; 227 objects with `mScriptVisCond` Lua (top calls Crafting_IsItemBuilt, AgentGetProperty, PlayerChoice_IsFemale, IsPlatform*).
- **Language references:** 222 exchange lines and 5 text nodes are u32 landb IDs, all present in the English landb. Each exchange's `mhChore` is its performance chore. 204/222 lines appear there as LanguageRes resources named crc64("<id>.lang"); the other 18 are in no ForestTreehouse chore (open).

**Census across all S1 dlogs (121)**

| Node type | Count |
|---|---|
| Exchange | 9545 |
| Start | 4650 |
| Logic | 3703 |
| Jump | 2698 |
| Script | 2568 |
| Idle | 1714 |
| Text | 1482 |
| Conditional | 1406 |
| Notes | 1140 |
| Wait | 1059 |
| Choices | 959 |
| Marker | 552 |
| Sequence | 181 |
| Exit | 66 |
| Chore | 27 |
| Parallel | 2 |

- Conditions: Input 3390, Time 973, Rule 85.
- S2 (77 dlogs) has the same shape, plus CancelChoices 4 and StoryBoard 1, and no Parallel.

## 5. LanguageDB (`.landb`) and voice mapping

Types: S1 LanguageDB 6f73c173, LanguageRes aaacec83. [SRC TTL `Types/LanguageDB.h`; LOCAL]

```
LanguageDB: [b]UID::Owner{i32}; [b]UID::Generator{i32}; [b]Map<u32,LanguageRes>; [b]LocalizationRegistry{Map<Symbol,int>, Map<int,Symbol>};
            Flags; u32 mProjectID; [b]DCArray<ProjectDatabaseIDPair>
LanguageRes: Symbol mResName (=crc64("<id>.lang")); u32 mID; u32 mIDAlias; Handle<Animation>; Handle<SoundData>;
             DCArray<LanguageResLocal>; f32 mLengthOverride; LanguageResLocal mResolvedLocalData; EnumRecordingStatus; Flags
LanguageResLocal: String mPrefix (speaker label); String mText; LocalizeInfo{Flags}
DEBUG section: per entry {"<id>.lang", "<anm or ''>", "<wav or ''>"} then registry symbol strings
```

**env_foresttreehouse_english.landb** [LOCAL: 43427/43427 default bytes + 7254/7254 debug bytes]
- 256 entries; key == mID; projectID 175.
- Registry `{JesseMale: 0}`; LocalizeInfo flags bit 0 marks the JesseMale variant.
- Speakers: JESSE 82, OLIVIA 80, AXEL 58, (none) 29, REUBEN 5, NARRATOR 2.
- Flags: 0x48 ×193, 0x4A ×33, 0x40 ×29 (not voiced: choice/UI text), 0x80000048 ×1. Bits per the TTL comment: 1 synthesized, 2 ignore text lipsync, 4 hide subtitles, 8 voiced, 16 silent, 32 no animation.

**Line → voice**
- Normally by convention: `<mID>.wav` (FSB5) + `<mID>.anm` (lipsync). 202/256 IDs have both.
- 22 entries carry explicit handles to another ID's files; in all 22, mhVoiceData == crc64(debug wav string) and mhAnimation == crc64(debug anm string).
- 3 voiced entries have neither (open).
- Files sit in the `Minecraft10x_voice` / JesseMale sets; the gender variant comes from the enabled set, under the same names.
- The landb has no chore reference: dlog Exchange → `mhChore` → chore LanguageRes resource (timing).
- **Playback** [LOCAL + INF]: the speaker agent's `Voice Speaker - Dialog Event: SoundEventName<2>` = `event:/Langs/Character 2D`, whose programmer instrument the engine probably feeds with `<id>.wav`.

## 6. WalkBoxes (`.wbox`)

Types: S1 7c4f3589, Tri 99b0f37b, Edge 4923a099, Vert 81f4e436. TTL's Edge has an `mFlags` that MCSM lacks.

```
String mName[b]; DCArray<Tri> mTris[b]; DCArray<Vert> mVerts[b]; DCArray<Vector3> mNormals[b]; DCArray<Quad> mQuads[b]
Tri = {[b]EnumMaterial{i32}; Flags; i32 mNormal; i32 mQuadBuddy; f32 mMaxRadius; [b]SArray<i32,3> mVerts; [b]SArray<Edge,3>;
       [b]SArray<i32,3> mVertOffsets; [b]SArray<f32,3> mVertScales}
Edge = {i32 mV1, mV2, mEdgeDest (neighbour tri, -1 border), mEdgeDestEdge, mEdgeDir; f32 mMaxRadius}  (24 B)
Vert = {Flags; Vector3 mPos}
```

**adv_forestTreeHouse.wbox** [LOCAL, 4708/4708 bytes]
- 19 triangles, 20 verts, 126 normals, 0 quads.
- Edge j = (v[j], v[j+1]) for 57/57 edges; adjacency is symmetric (38 interior / 19 border).
- The floor is flat at y = 16, bbox x [-2.91, 4.41], z [-2.91, 4.32].
- Border-edge `mEdgeDestEdge` and edge `mMaxRadius` hold uninitialised 0xFEEDFACE values.
- [INF] `mVertOffsets` index into `mNormals`, with `mVertScales` as insets; both are recomputable.

## 7. Lua scripts

Tools: `research/2026-10-10/lua/` (`luac52.py` = Lua 5.2 float-number bytecode parser). API tables: `research/2026-10-10/lua/data/`.

**Parsing** [LOCAL]
- Every in-archive script parses exactly to EOF: S1 313 winners / 1021 copies; S2 322 / 553.
- All carry debug info: source paths, lines and upvalue names.

**ForestTreehouse.lua**
- Source path `minecraft101/scripts/foresttreehouse.lua`.
- The main chunk calls `SceneOpen(kScene, kScript)`.
- The `ForestTreehouse` function always calls `Game_NewScene` and `Game_StartScene`. It has debug-only shortcuts to dialog nodes.
- It makes 1 direct engine call; the transitive static closure is 129 engine names (122 confirmed C, 5 wrapped, 2 unconfirmed), reached through 237 functions at depth ≤ 10.
- Scene switching: `Game_EndScene(next)` → `EndScene` + `LoadScript(FileSetExtension(next,"lua"))`. The treehouse dlog ends with `Game_EndScene("ForestStage")`.

**API surface** (globals read − script-defined − Lua 5.2 stdlib; confirmed = exact string in the exe):

| | S1 | S2 | Union |
|---|---|---|---|
| Confirmed C engine functions | 582 | 673 | 703 (552 shared) |
| Lua functions embedded in the exe | 10 | 10 | 10 |
| Not found in the exe (mostly editor-only) | 126 | 125 | 153 |
| All names | 718 | 808 | 866 |

- Script-defined globals: S1 1,931, S2 2,714.
- Engine → script hooks: `EngineOnSceneAddFinished`, `EnginePostUpdate`, `GenerateLookAtTargets`.
- Non-5.2 stdlib extensions used: `table.getn/find/contains`, `math.mod`.
- frostbone25 `LuaFunctions.txt` documents 701 of the 703.

## 8. Audio

Tools: `research/2026-10-10/audio/`.

**(a) FMOD 2.x vs 1.06/1.09 banks** [SRC]
- FMOD glossary: "a bank built by a given major version of FMOD Studio can be loaded by any later major version of the FMOD Engine".
- Revision history: 2.03.03 fixed loading of banks from 1.08 and older; 2.04.00 removed decoding of very old MPEG FSBs.
- Staff posts on qa.fmod.com: t/14365, t/14993, t/16889 ("runtime migration").
- Recommendation: pin FMOD 2.03.03–2.03.x; one Studio system per season.
- `flutter_scene_fmod` 0.1.3 (MIT): verified against FMOD Engine 2.03.14. It has no programmer-sound callbacks and no getEventByID.

**(b) Conversion** [LOCAL]
- FSB5 v1: 0x3C-byte header; u64 mode word per sample.
- S1 MPEG voice: MPEG-1 L3, 48 kbps mono; frames zero-padded to 4 bytes. Strip the padding to get a lossless `.mp3`.
- Vorbis: packets stored as `[u16 size][data]`; rebuild Ogg with identification, comment and setup headers. **All 16 setup packets in use are byte-identical to stock libvorbisenc 1.3.7 VBR output.**

**(c) Events ↔ chores/scripts** [LOCAL]
- A Telltale Symbol for an FMOD event = crc64(lowercase("{event-guid}")). 121/122 SoundEventData names and 37/37 SoundEventName values on the slice resolve via the strings bank.
- `Master Bank.strings.bank` `STDT` = radix tree + GUID array + label pool. S1 has 8,799 strings, S2 5,342.
- `.soundeventbankmap`, `.ambience` and `.bankwavemap` layouts are as summarised in `docs/formats/audio.md`.

## 9. Could not verify / open

1. The MSV5 version-CRC formula.
2. PropertySet parent precedence; the meaning of `mPropertyFlags`.
3. Dlg runtime semantics: `mRequiredCCType`, choice transparency, op codes 0–4, conditional ordering, `mbDiesOff`.
4. 18 of 222 exchange lines have no LanguageRes in any ForestTreehouse chore.
5. 3 voiced landb entries have neither a file nor a handle.
6. WalkBoxes `mVertOffsets` / `mVertScales` / `mEdgeDir` meanings.
7. About 22% of prop key occurrences are unresolved.
8. Remaining parse failures: 1 S2 scene and 2 S1 chorecorder props.
9. Audio: no real FMOD 2.x load test; the bank event → wave mapping; what `.bankwavemap` is for; FSB chunk types 5 and 14.
10. Lua: the entry into `ForestTreehouse.lua` was not found; dynamic dispatch is not counted.

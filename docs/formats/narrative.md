# Narrative and logic formats: scene, prop, chore, dlog, landb, wbox

**Tags:**
- **[LOCAL]**: confirmed against our files.
- **[SRC]**: reference only.
- **[INF]**: inference.

**Sources:** TelltaleToolLib (TTL) @ecf45ba, TelltaleToolKit (TTK) @07447b6, `data/versiondb/global.vdb.json` (member lists keyed by our exact version CRCs).

**How this was verified:** in research on 2026-10-10 a throwaway Python MSV5/MSV6 reader parsed these byte-exact, asserting every block size and full consumption of each section:

| Type | S1 | S2 |
|---|---|---|
| Scenes | 200/200 | 153/154 |
| WalkBoxes | 84/84 | 49/49 |
| Props | 6332/6334 | 1299/1299 sampled |
| Chores | 950 sampled | 1094 sampled |
| Dlogs | 121/121 | 77/77 |
| English landbs | 121/121 | 77/77 |

Remaining failures:
- S2 `adv_prisonMaze.scene`: Enlighten data.
- 2 S1 dev-only chorecorder props.

## Serialization rules shared by all MetaStream classes

**Members** [SRC TTL Meta.cpp L1551-1640; LOCAL]
- Members are serialized in member-list order.
- Members flagged 0x1 (MetaSerializeDisable) are skipped, as are `Ptr<…>` members.

**Blocking**
- A member is blocked as `u32 size` (counting itself) followed by its payload, unless its type is blocking-disabled or the member has flag 0x2.
- **Not blocked:**
  - intrinsics, `bool`, `Symbol`, `Flags`;
  - `Vector2/3/4`, `Quaternion`, `Color`, `Rect`, `BoundingBox`, `TRect<float>`, `LightType`, `ToolProps`;
  - `EnumBase` and `KeyframedValueInterface`, which are 0 bytes.
- **Blocked:**
  - `String` (u32 length + bytes, no NUL);
  - every container and `Handle`;
  - every class, including enum wrappers;
  - base-class members (flag 0x10).
- Container elements and PropertySet values are not blocked themselves, but their inner class members are. [LOCAL]

**Primitive encodings**

| Type | Encoding |
|---|---|
| bool | ASCII `'0'`/`'1'` |
| Symbol | u64 CRC-64/ECMA-182 of the lowercased string |
| Flags | u32 |
| `DCArray` / `List` / `Set` | u32 count + elements |
| `Map` | u32 count + (key, value) pairs |
| `SArray<T,N>` | N elements |
| `Handle<T>` / `HandleLock<T>` | u64 symbol of the lowercased file name |

**Untyped `HandleBase`** (e.g. `ChoreResource.mhObject`): u64 name, followed only when the name ≠ 0 by u64 crc64 of the type name (`Animation`, `Chore`, `LanguageRes`, `SoundEventData`). The block size is 12 when null and 20 when set. [LOCAL; TTL lacks this]

**Class table**
- The class table lists only non-intrinsic, non-container classes.
- Vectors, Quaternion, containers and intrinsics never appear; `Color` and `Transform` do. [LOCAL]

**Version CRC**
- MSV6: crc32 over (i32 −1 if the class is blocked, else 0), then for each serialized member crc32(name) → crc32(u64 crc64(typeName)) → crc32(u8 blocked). Reproduced on S2 `WalkBoxes::Edge` = 0x8091C03F. [LOCAL]
- MSV5: the variant is not reproduced. Readers only need to look CRCs up.

**Confirmed by our own reader (2026-10-10):** every winning S1 file of these six classes, 25,424 of 25,425, re-serializes byte-for-byte (`docs/reports/2026-10-10-sp2a-meta-sweep.md`). Two quirks:
- Uninitialised float fields can hold **signaling NaNs**, so float bits must be preserved exactly, not converted through a double.
- PropertySet value types include spellings such as `Set<Color,less<Color>>` and `List<Handle<Animation>>`.

## Scene (`.scene`)

S1 `Scene` fc6959f2 / `AgentInfo` a1094dee; S2 64d0d306 / 98207049. Same member lists.

```
Scene: bool mbHidden; String mName[b]; DCArray<HandleLock<Scene>> mReferencedScenes[b];
       tail: [block] u32 nAgents; nAgents × AgentInfo
AgentInfo: String mAgentName[b]; PropertySet mAgentSceneProps[b]
```

**Agents are a name plus a PropertySet.**
- Every scene agent has `Scene: Start Visibility` (bool), `Scene: Transient` (bool) and `Scene: Location Info`:
  - `LocationInfo{String mAttachmentAgent[b]; Symbol mAttachmentNode; Transform mInitialLocalTransform{Quaternion mRot (x,y,z,w); Vector3 mTrans}}`;
  - this property carries the transform and parenting. The transform is local to the attachment.
  - `mAttachmentNode == crc64(mAttachmentAgent)` means the target agent's root node: 102 of the treehouse's 103 attachments. Otherwise it is a bone of that agent, e.g. `obj_redstonePile` on Olivia's `wrist_R`. [LOCAL]
  - **Runtime:** `Scene: Location Info` is the single attach channel. Scene setup, chore `ChoreAgent::Attachment`, clip `KeyframedValue<LocationInfo>` keys and Lua `AgentAttach` (0x77d0f0 → 0x4ed470) all write it, and the agent's handler (0x4ebfa0) re-parents the node under the target agent's root or bone (0x6d8de0 → 0x68c380), then sets its local transform to `mInitialLocalTransform`. A node Symbol the target's skeleton has no bone of (the bone search 0x68d8d0 returns −1) keeps the target's root node: the mine-cart riders of adv_theNetherTrainTile name seat Symbols (Jesse → obj_mineCartJesse/643c441f77eb15ae) that obj_mineCart.skl lacks, and their chore resources' targeted-blocking names value is crc64(cart + cart) (d9409ffd3e483e57), the root's gate symbol. [EXE 0x6d8e95..0x6d8f4b; LOCAL] The Mover then writes that node's local transform. [EXE; research/2026-10-11/sp3f/REPORT-attachments.md §3] The callback runs once per change: a host that applied it (mcsm_game's Location Info callback, chore attachments) records it in the runtime world (`AgentWorld.noteLocation`) so a later Lua move (`AgentAttach` then `AgentSetPos`, ReticleSelection's dot) stands. In mcsm_game an agent under a bone follows the bone as currently posed (`AgentWorld.jointLocal`), e.g. `obj_logicalTentacle` on `obj_tentacleWitherstormSmall`'s tip (WildernessTile's agent-prompt QTE).
  - **Keyed Location Info interpolates.** Between two `KeyframedValue<LocationInfo>` keys on the same agent and node, the local transform (`mInitialLocalTransform`) follows the Transform rules (tangent modes, Catmull-Rom/slerp), so a prop eases into a new grip; across an attachment change, and outside the keys, the value steps [ORACLE 2026-10-24, harness, Ep102 ForestTile `env_forestTile_cs_Enter_60`: obj_bowA's local rotation eases 7.5, 7.3, 6.6, 5.3, 3.5, 1.2, 0° a frame at 1/60 s into the flat key at 5.096 on Jesse's wrist_R; the port, which stepped every non-float property, had held the 4.953 key and jumped 48° at 5.096 (run 20261022-111436 dump 3)]. The cross-attachment step is INFERRED (no exe sample yet).
  - **`ChoreAgent::Attachment`** (layout: `+0x50` mbDoAttach, `+0x54` mAttachTo, `+0x70` mAttachToNode, `+0x8c` mAttachPos, `+0x98` mAttachQuat, `+0xa8` mbAttachPreserveWorldPos, `+0xa9` mbLeaveAttachedWhenComplete) is applied by the controller callback 0x7deb10 when the controller becomes active: `"nothing"` detaches; otherwise `ChoreInst::Resolve(mAttachTo, recurse)` (0x7dce00) then a scene lookup, and **if no scene agent matches, the value is written back unchanged**; the transform is (mAttachQuat, mAttachPos) unless the world pose is preserved. On deactivation without mbLeaveAttachedWhenComplete it detaches, keeping the world pose. The callback sits on the controller's +0x94 list (ChoreAgentInst::SetController 0x7df430), which runs at every activation, so a `ControllerStop`'d chore played again writes its attachments anew [ORACLE 2026-10-30: engine-api.md "Chore-written values"]. Nested instances are controlled from the root's play, so their attachments apply then (INFERRED). [EXE]
  - **Clip LocationInfo values** flagged 0x400000 have each key's agent name resolved up the remap chain (0x569eec). They are dropped on a resource or chore agent with `mFlags & 1` (0x569bcd, 0x7df9b1; see the value kinds below), a nested chore's included when its chore resource has the flag (as its movers) [EXE; ORACLE 2026-10-23: Ep104 biome montage master 16.5 s, Reuben stays on Horse01 while the nested `skM5_action_reubenRidesOnHorseExcited` (its own resource mFlags 0, clip attach "Horse") plays under the master's mFlags-1 resource].
  - **Runtime-created agents:** `obj_lookAt<name>` / `obj_lookAt<name>Eyes` come from Lua `GenerateLookAtTargets` (ProceduralLookAt.lua), attached to each character with `Eye Look-At Properties` (callback 0x6df620); chores move them. The game session runs S1's own GenerateLookAtTargets from that callback (see Procedural_LookAt below). [EXE; LOCAL]
- The agent's PropertySet has parent `.prop`s (usually `<agent>.prop`) that supply the real content: mesh handles, light/camera parameters, character modules. The scene only overrides keys that changed. [LOCAL]

**The scene agent** (named after the scene file) links to:
- the walkboxes (`Walk Boxes`);
- the dialog (`Scene - Dialog`) and the entry dialog node (`Scene - Dialog Node`, e.g. `cs_treeHouse`);
- `LightEnv Probe Data`;
- fog/LightEnv settings;
- `Scene Audio Event Banks` (the FMOD bank list). [LOCAL]

**Agent kinds**, recognised by parent prop: meshes, lights (`module_light.prop`; `Light Type` 0 Directional, 1 Point, 2 Local Ambient, 3 Directional Shadows, …), cameras (`module_camera.prop`, `cam_lensKit.prop`), characters (`skM1_jesse.prop` → `player.prop` → `character.prop` → modules), groups, triggers, and audio interface/emitter agents.

**Renderable and character keys** [LOCAL]
- **Meshes:** `module_renderable.prop` declares `D3D Mesh` (`Handle<D3DMesh>`, rigid props) and `D3D Mesh List` (`DCArray<Handle<D3DMesh>>`, characters).
- **Per-mesh start visibility:** `Mesh <mesh stem> - Visible` (bool). It covers 557 of the 677 unnamed scene-level keys.
- **Skeleton:** `Skeleton File` (`Handle<Skeleton>`), declared in `module_skeleton.prop` and set by the character prop. Related: `Skeleton Body`, `Skeleton Face`, `Render Share Skeleton With Agent`.
- **`Render Share Skeleton With Agent`** (String, an agent name): the render object keeps the name (callback 0x69bce0 → render object +0x370) and its skeleton-instance getter 0x6a84a0 then finds that agent by name (0x4ec9d0) and uses its SkeletonInstance (the component of type 0x4e9860 on agent+0x50), falling back to its own agent's (+0x1ec) when the name is empty or the agent has none; the skinning (0x6a8910) reads it [EXE]. Crowds use it: the sharer shows the source's pose at its own placement. Ep101 66 agents (TownFair, TownFairHall fans), Ep102 48 (griefers), Ep103 193 (TheEndMansion and the lab's endermen, SorenValley's spider children `Spider_childNN` → `Spider_parentNN`, whose chores animate only the parents), Ep104 272 [LOCAL]. The skinning skins the sharer's meshes with the source skeleton instance: each mesh bone palette entry (0x38 bytes: bone Symbol, box, sphere, vertex count; no bind matrix) is looked up by Symbol in the source's Skeleton (0x69ff30 → 0x68d8d0), so the bind is the source skeleton's rest, not the sharer's [EXE]. Where the two rests differ this matters: Ep104's beacon crowd has Gill → GenericMale01, Aiden → GenericMale03, Maya → GenericFemale04, whose eye and lid joints sit 6 cm lower. The port's rigs skin with the sharer's own inverse binds, so the player binding gives each sharer joint the source joint times R_src⁻¹·R_sharer (rest globals; local C_parent⁻¹·L_src·C), which yields the source's skinning matrices; until 2026-10-26 it copied the source's locals and those characters' lids closed (run 20261025-082517 dumps 13, 14).
- **Lights:** reach objects through `Light Groups` (`Set<Symbol>`) against each agent's `Render Lighting Groups`.
- **Cameras:** the unnamed floats `68af6db96e0722fb` (600) and `a78605bf8a5bb6d9` (0.25) are probably the far and near clip planes (inferred). The lens comes from `432a016a6c49ce78` → `lens_*.prop`.
- **Scene key names:** the scene prop's dialog keys are `44c71260290ab4ba` = crc64("Scene - Dialog") and `4be134a61ef2a52d` = crc64("Scene - Dialog Node").

**Slice example** (`adv_forestTreehouse.scene`): 287 agents. Of these, 40 are lights, 28 cameras (25 direct + 3 through `cam_cutscene.prop`) and 45 skinned agents on 14 skeletons. [LOCAL; research/2026-10-10/REPORT-slice-2d.md]

**Preload package** (`<scene>.scene.preloadpackagerts`) [LOCAL]
- MSV5 `PreloadPackage::RuntimeDataScene`, laid out as `u32 block, u32 n, n × (u64 name crc, u64 type crc)`. The treehouse has 634 entries.
- This is the engine's own asset list for the scene; use it to cross-check a static reference walk. Our walk covers 625 of the treehouse's 630 named entries; the misses are listed in `docs/reports/2026-10-10-sp2d1-slice-run.md`.

**Other reference-bearing files** [LOCAL, byte-exact `--check`]
- `.sprite` (`ParticleSprite`) parses losslessly (101/101).
- `.particle` round-trips with its tail codec (102/102; `visual.md` "Particles"). `.probe` has its own codec (`visual.md` LightProbeData).

## PropertySet (`.prop` and embedded)

S1 6fb5e7ba, S2 21f2bcc9. Identical wire format.

```
i32 mPropVersion (=2 everywhere); u32 mPropertyFlags (0x100 typical, 0 for module_*; 0x400 = embedded parent, unseen)
[block] u32 nParents; nParents × Symbol(parent .prop file name)
        u32 nTypes; nTypes × { u64 crc64(valueTypeName); u32 n; n × { u64 crc64(keyString); value (unblocked) } }
```

- **Value type names** are internal type names, e.g. `Handle<WalkBoxes>` or `Map<Symbol,Symbol,less<Symbol>>`. 102 distinct ones appear across S1. [LOCAL]
- **Inheritance** is a DAG of parent `.prop` files, up to 23 parents. Lookup is local first, then parents in list order. [SRC/INF; precedence not engine-verified]
- **Key names** resolve about 77% from exe strings plus known key lists. The converter must keep any unresolved key as its hash.

## Chore (`.chore`)

S1 types: Chore 90e0ab0f, ChoreResource 0e62c104, ChoreAgent e7b83a02, Block 869f4069.

```
Chore: String mName[b]; Flags; f32 mLength; i32 mNumResources; i32 mNumAgents; PropertySet mEditorProps[b];
       String mChoreSceneFile[b]; i32 mRenderDelay; LocalizeInfo[b]; DependencyLoader<1>[b]; ToolProps; Map<Symbol,WalkPath>[b];
       tail: mNumResources × ChoreResource; mNumAgents × ChoreAgent
ChoreResource: i32 mVersion(2); Symbol mResName; f32 mResLength; i32 mPriority; Flags; String mResourceGroup[b];
       HandleBase mhObject[b]; Animation mControlAnimation[b]; DCArray<Block{f32 start; f32 end; bool loop; f32 scale}>[b];
       8 × bool (mbNoPose, mbEmbedded, mbEnabled, mbIsAgentResource, 4 view flags); PropertySet mResourceProperties[b];
       Map<String,float>[b]; i32 mAAStatus; tail if embedded: 2 × u64 typeCrc + embedded object (e.g. a whole Chore)
ChoreAgent: String mAgentName[b]; Flags; DCArray<int> mResources[b]; Attachment[b]; ActorAgentBinding[b]{String}; Rule[b]
Animation (control curves): i32 ver(4); Flags; Symbol; f32 length; f32 additiveMask; ToolProps;
       [block] u32 nValues; u32 dataBufSize; u32 nTypes; nTypes × {u64 typeCrc; u16 count; u16 ver};
       values = KeyframedValue<T>{[b]{[b]{Symbol mName; i32 mFlags}}; T min; T max; [b]DCArray<Sample{f32 t; bool interp; i32 tangent; T v}>};
       u32 flags × nValues; u16 marker (present even when nValues == 0); if marker == 0: u64 name × nValues
```

**Resource kinds** [LOCAL]
- **Animation** (`.anm`): body, face and additive layers on timed blocks. Control curves are `time`, `contribution` and `additive`.
  - **Mirrored** (`mFlags & 0x10000`; 1,835 S1 resources in 1,155 chores, 104 in Ep101's 73; every one an `.anm`): AddResources sets the resource controller's bit 0x8000000 (0x6ed34e; `mFlags & 0x20000` sets 0x10000000 beside it), and the clip's skeletal values play mirrored (visual.md "Animation → bone transforms"). The control animation's own values (`absoluteNode` included), the clip's movers and properties play as authored. [EXE; LOCAL; research/2026-10-14/REPORT-mirror.md]
- **Chore:** nested chores (blinks, mood transitions, idles); sometimes embedded.
  - The resource's `mResourceProperties` key `d3f307f7bc0feea8` (`Map<String,String>`) renames parent agents to the nested chore's agents, e.g. `{"Jesse":"MinecraftGM"}`. [LOCAL]
  - `ChoreResource.mhObject` type CRCs: Animation `774cfa08ca715d06`, Chore `72b05ee52ab65857`, LanguageRes `3be17704e64cebda`, SoundEventData `809da55341ab9e70`, Procedural_LookAt `bc6b9f28cc33a947`, SoundEventSnapshotData `f9f4a9c47b852d14`.
  - **Embedded chores** (`mbEmbedded`) have a name CRC but no file.
    - In the treehouse, 40 of 58 are held by no `ChoreAgent`. For example, `cs_punchIt_2`'s 122 agents have empty `mResources`, and all of its content sits in 3 embedded chores. [LOCAL]
    - **Correction [EXE, REPORT-chore-nesting.md §5]:** a resource no agent lists is never instantiated when its chore plays. Embedded chores load inline and are registered under their `mResName` when resource `mFlags & 0x1000` (all 40 are), so they are reached only by name, e.g. through `Chore Scrubber - Chore` / `Struggle - Scrubbable Chore` handles. A resource with `mFlags & 0x4000` (master cut; 0x5000 = cut + master) is different: `Chore::Play` (0x6eda60) plays the embedded chore returned by `Chore::GetMasterCut` (0x6ec000: the first resource with 0x4000, else the chore itself; a cut chore (`mFlags & 0x40`) redirects to its owner) instead of the file's top level. Every engine/Lua play path passes 0 for the bypass argument. The master cut usually nests the original as a 0x2000 resource with a `Time` remap, e.g. `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` (17.95 s, original at 4.5–17.95). Nested instancing (0x6ede50) does not substitute. 428 of S1's chores have one. [EXE; research/2026-10-11/sp3f/REPORT-opening.md]
- **Animations owned by props:**
  - A character prop's `AnimOrChore` keys name its walk (`5204a0ae17d2876d` = `Walk Animation - Forward`), face default (`066fa99e785587be` = `Walk Animation - Idle Face`) and idle (`1a23907d9f49150b` = `Walk Animation - Idle`). [LOCAL, names resolved in SP3 research]
  - The WalkAnimator plays its chores (`Walk Animation - Idle`, `- Idle Face`, `- Eyes`, `- Forward`, `Talking`) with one remap: the agent's `Idle Agent Remap` (`Map<String,String>`, default empty) and then `default` → the agent, written last so it wins (0x6dcde0). Chore agent names match it case-sensitively (0x7dd6ac); a hit names the mapped agent, a miss keeps the chore agent's own name, which must then be a live scene agent. The whole map also reaches the chore instance, so a look-at's `Target Agent` resolves through it (0x826e05). Style idles use a separate `{default, Default, DEFAULT}` → agent map (0x619aee). [EXE; research/2026-10-14/REPORT-base-layer-remap.md] (Was: "prop chores address their agent as `default`", wrong for 801 of 878 Ep101 slots.)
  - **Bulk idles** [LOCAL: ChoreUtilities.lua, SkylandTownDestroyed.lua, env_skylandTownDestroyed.dlog]: `AgentSetBulkIdles(agents, base)` (and Ep105's scene-local copy `SkylandTownDestroyed_SetBulkIdles`, called from dialog script nodes) sets each listed agent's runtime `Walk Animation - Idle` to `<base>_<Skeleton Face>.chore` (the base gets `<scene>_` in front unless it starts with `adv_`; a base ending in `.chore` is used as is) and `Idle Force Start` −1. `Skeleton Face` is a character prop string (`jesse`, `ivor`, `petra`: the face rig the generic shares). The `<base>_<face>.chore` files have one agent, `default`, so they play through the WalkAnimator's remap on each agent. The dialog names them only from exchanges under a `Skeleton Face` conditional chain (cases Jesse/Petra/Ivor) that no script or node jump names, which keeps them in the build [INF: a reference holder]. The slicer binds a default-only chore of a scene ending in `_<face>` to that scene's agents of that face (Ep105: 23 crowd agents of adv_skylandTownDestroyed).
  - An `AnimOrChore` key whose animation handle (`mhAnim`, tried first) resolves plays that animation instead of a chore, on the owner itself: a fresh controller, looping (flags 0x40), with the clip's length, the same random draws as the chore path, added to the owner's AnimationManager (0x61f790 → 0x95fae0, flags −1, so its movers reach the Mover; the forward clip's −3 does not) and played. No remap. Its priority is the controller's before the branch, which `Chore::Play` would otherwise overwrite: Idle −1000 (0x6dd4ea), Idle Face **−1001** whatever the mode (0x6dd969; its chore is −1000 before Ver2), Eyes −1000, or −548 after Ver2 (0x6de2b3–0x6de2c7). Ep101 has 83 animation idles and 86 animation faces (pigs, chickens, chicks, sheep, squids, zombies, zombie pigmen, creepers, endermen, the Skeleton, the iron golem, the ghast, the Wither Storm), no animation eyes, and no key holding both; every clip is sliced for its owner's skeleton. `Talking`/`Talking Idle` (0x6dcf90, priority 10000 at 0x6dd068) have the same shape, anim first with flags −1 (0x6dd1b8–0x6dd1cc; not otherwise traced, and not implemented). [EXE 0x6dd5e6–0x6dd6a3, 0x6dd9fa–0x6ddabd, 0x6de3aa–0x6de46e; LOCAL census]
  - The draws before the branch (0x640aa0 on the engine generator 0xda3f94): the Idle's (scale in `Idle Scale Range`, random start, when `Idle Force Start` < 0); the Idle Face's and Eyes' are unconditional: time scale 0.85 + 0.3·u ([0xc4ce4c], [0xc4ce50]) and a start at u·length (0x6dd991–0x6dd9f5, 0x6de341–0x6de3a5). [EXE]
- **LanguageRes:** a voice line; name = crc64("<landbId>.lang"); the block gives the start time.
- **SoundEventData:** an FMOD one-shot; name = crc64("{event-guid}") (see [audio.md](audio.md)); the blocks give trigger times.
- **Agent property tracks** (`mbIsAgentResource`, mResName = crc64(agent)):
  - flags 0x8: keyframed property keys. Seen: `Runtime: Visible`, `Active Camera`, `Lens - Current Lens`, `Lens - Focal Length`, `Mesh <stem> - Visible`, `Style Idle`/`Style Guide`, `Sound Event Emitter - *`, `Sound Ambience - *`, `Sound Reverb - Snapshot`, `Scene: Location Info`.
  - **Lens keys** [CameraLens.lua, decrypted S1; `research/…/sp3c/CameraLens.dis`]: activating a camera or its lens (`InitFocalLength`, main/17) sets the focal length to the lens's `Lens Definition - Default Focal Length` clamped to its `Zoom Range`. A later change of `Lens - Focal Length` on the **current** camera (`OnFocalLengthChange`, main/24/2) is a zoom fraction, clamped to [0, 1] (to 0 on a fixed lens, min == max), and `SetFocalLength` (main/16) sets `Field of View` = fToFov(min + (max − min)·fraction), fToFov(f) = 2·deg(atan(43.2666 / 2f)). 17 treehouse chores key it on the zoom lenses `lens_35mm_120mm` and `lens_70mm_120mm`.
  - **`Mesh <stem> - Visible`** keys show and hide one of the agent's meshes; a chore may carry them only as hashes (`83d03a32621f7b82` = `Mesh obj_lampRedstoneForestTreehouse_default - Visible`).
    - Clips name the meshes as the animator's rig did, and some names match no mesh the agent has: the skeleton bow clips `obj_bowA_Skeleton_skM1_skeleton*` (toHoldBow, HoldBow_toStandA, HoldBow_shootArrow) key `Mesh obj_bowA_Skeleton_default/halfPulled/pulled - Visible`, the Ep105 ram clip `Mesh obj_bowA_skeleton01_* - Visible`, while the bow's meshes are `obj_bowA_default/halfPulled/pulled` (obj_bowA.prop). Such a key changes nothing in the exe and isn't even created on the agent: during Ep105 `amb_killSkeletonPetra_1`, with the nested toHoldBow playing since chore 2.71, `AgentGetProperty("obj_bowA_skeleton01", "Mesh obj_bowA_Skeleton_pulled - Visible")` is nil and the bow keeps its default mesh until the nested `skM1_action_petraSwingsPickAxeHitsSkeletonTowardsJesse` (chore 10.81, real names) switches it to pulled [ORACLE 2026-10-26, harness: master 10.524 default, 10.569 pulled; the port switches at the same chore time]. The port writes the unmatched key into the agent's properties (nothing reads it). [ORACLE; LOCAL]
  - flags 0x10: procedural transform tracks.

**S2:** `mAAStatus` becomes `AutoActStatus`; adds KV<Quaternion/Vector2/ScriptEnum/Handle<SoundData>>. Same reader otherwise.

**Runtime semantics** [EXE: `research/2026-10-10/sp3/REPORT-chores.md`, `REPORT-chore-nesting.md`; implemented in `packages/mcsm_chore`]:
- **Blocks:** they are editor metadata; resource time comes from each resource's `Time` curve.
- **Instancing per agent:** `ChorePlay` creates one agent instance per `ChoreAgent` whose (remapped) name is a scene agent; each lists its resources by index, and each (agent, enabled resource) gets its own manual controller under the chore's. Remap maps are case-sensitive; agent lookup is case-insensitive.
- **Agents no scene has** [EXE CreateAgents 0x7dd560: FindAgent 0x7dd876, fallback 0x7dd88c–0x7de0df, skip test 0x7de0fe; implemented in `ChoreInst`]: when the (remapped) name finds no agent, `CreateAgents` tries the bottom scene (`SceneGetBottomScene` 0x4949e0). A name ending in `.scene` (case-sensitive) becomes that scene's own agent (0x4995a0). A name starting with `audio_` and then one of `audio_ambience_interface_`, `audio_listener_interface_`, `audio_music_interface_`, `audio_reverb_interface_`, `audio_sfx_interface_` (a static table at 0xe0ed60) becomes that prefix + the bottom scene's name with its extension cut at the last `.`. Only then is an agent still missing skipped (unless `mFlags & 4`). So chores shared between scenes sound and switch cameras in whichever scene plays them: `skM1_craftingCreateItem*` use `adv_wildernessMine.scene` and `audio_sfx_interface_adv_wildernessMine`, the sword-swing and zombie-hit chores `audio_sfx_interface_adv_wilderness`, `env_theNetherTrainTile_combat_swingAtFireballs_1` its own scene's; the town fair, templeHubNight and townFairHall play them. [LOCAL: Ep101 run 20261015-185315, 17 such plays]
- **Enabled rules** [EXE AddResources 0x6ed1a0 at 0x6ed262 → 0x853bb0/0x854b60 → 0x8459b0 → `Rule::TestConditions` 0x845c40, skip at 0x6ed7bf; CreateAgents 0x7dd560 at 0x7dd646–0x7dd665; implemented]: a resource's `Chore Resource- Enabled Rule` property (Symbol `eb5c378a30aab3cc`, a `Rule`) and a `ChoreAgent`'s `mAgentEnabledRule` gate instancing when the chore plays. A rule whose conditions and actions are both deep-empty (0x8459b0) is never tested; otherwise a false `TestConditions` (the dialog rules' test, `dialog-runtime.md`) skips the resource or the agent: no binding, no values, no sound event. Nested chores test their resources the same way. Ep101: 40 gated resources in 19 chores (Reuben's `petraArrives_1` / `failSpiderStruggle_1` property resources on `"1 - Told Reuben to Run" == false`; NV_Reuben `SoundEventData` on `audio_sfx_interface_adv_wildernessMine` in the mine chores on `Reuben."Runtime: Visible" == true`; townFair `ivorIntro_1` / `shadyDeal_*`) and 14 agent rules (`ui_health_parent` in `ui_notification_*` on `ui_health.scene` visible; townFairHallBackstage `peek_golem_1`; wildernessTile `successFireWall_1`'s friends on `group_freerunJesseRig`'s obstacle chore).
- **Nested chores:** one new instance per (agent, resource), running on the resource controller (length `mResLength`, priority `mPriority`, never end-paused or looped). It instantiates exactly one nested agent: the parent chore agent's name through `Chore- Agent Name Remap`, else the nested `default` agent. That agent drives the parent's scene agent, and its mixers enter the parent's at the resource priority. The slicer walks a nested chore the same way (one agent per parent agent, `default` bound to the parent's agent; 2026-10-20), so a nested chore's other tracks get no clips and no clip gaps [LOCAL].
- **Time:** `Time(t) × length` goes through `SetTime`, which clamps above the length (unless looping), fmod-wraps below 0, adopts the time as length when the length is 0, and gives 0 for a negative length (the −100000 sentinel). A resource without a `Time` curve is time-synced: it takes the chore's time with no clamp.
- **Empty curves:** a `KeyframedValue<float>` with no samples evaluates to 0 and is still bound by name, so an empty `Time` holds at 0 and an empty `contribution` mutes the resource.
- **Value kinds** (the top byte of a value's `mFlags`) route values to agents (0x7df970):

  | Kind | Value | Effect |
  |---|---|---|
  | 1 / 2 / 6 | `Time` / `contribution` / `additive` | bind the controller only |
  | 4 | blocking `absoluteNode`; clip `absoluteNode`; `pathDistanceNode` (`CompressedPathBlockingValue`, the editor's walk paths on `<agent> path blocking` agent resources, `mFlags` 0x800, and on `_Loco` chore resources) | the agent's mover; a path has its own per-name mixer that meets `absoluteNode`'s in the Mover at the chore's priority (a weighted mean) and faces along the path with a 12.5/s turn lag [EXE 0x84f9b0, 0x7da840; research/2026-10-14/REPORT-compressed-path-blocking.md] |
  | 5 | property | an agent property |
  | 7 | `absoluteNode` on Animation/Chore control animations (targeted mover) | never added to agents (0x7dfa8d) |
  | 8 | `SkeletonPose` (`SkeletonPoseValue`) on blocking agent resources (`mFlags` 0x10, priority 100000, null handle): hand-authored bone poses (chest lids, levers, pistons, tentacles, neck tweaks) | the agent's skeleton pose mixer (0x690db0), at the resource priority × contribution × bone mask |
  | 33–43 | audio parameters on LanguageRes/SoundEventData (`pAN`, `pitch`, `Reverb Wet Level`, `LangRes Volume`…) | stay with the resource |

  - Value flag 0x1 means disabled (parked, 0x6b3710).
  - **Several controllers on one property at one priority average** [ORACLE 2026-10-31, Wine, Ep105 adv_skylandTownDestroyed]: the scene's lightning idle `fx_lightningStrikeSkylandTownDestroyed_idle` plays four times (WalkAnimator idles, priority 100000 values on the light agents' `Light Intensity`), and the light's value is the plain mean of the playing controllers' keys; a stopped controller (`ControllerIsPlaying` false) is left out. At T 10.522 the controllers stood at 13.797, 18.349, 1.071 (playing) and 29.474 (stopped): `light_lightningAll` read 1.617 = (2.776 + 2.072 + 0)/3 and `light_env_skydome_amb` 3.659 = (5.731 + 4.500 + 0.75)/3; with the stopped one counted they would be 1.399 and 3.291. The port's mixer gives the same values (0.884 / 2.336 / 1.777 for the three lightning lights with the port's controller times set into the exe). [ORACLE; LOCAL]
  - **The other lightning and light-flicker effects** [ORACLE 2026-10-31, loose1, Wine; data/evidence/loose1/i2]: S1 has three more, each driven as the port drives it. (1) Ep104's `fx_lightningFlashWither_idle` (5 s) is the WalkAnimator idle of the particle emitter `fx_lightningFlashWither` (fx_camFlashA, on `group_witherstorm`) in adv_forestChasm, adv_forestCave and adv_sorenCourtyard104Destroyed; it keys `Emitter - Enabled` true from 0.0142 to 0.1475 s, so the emitter flashes once a loop, with a random start and time scale (0.85–1.15) like Ep105's. With the port's idle time and scale set into the exe the controllers advance identically (exe 4.0151 → 0.3131 over 45 frames, the port's to 4 decimals) and `Emitter - Enabled` turns on at the same chore time; in the courtyard's `cs_Enter_3` the flash glow appears and fades at the same frames, in the same place and size, once every scene idle (96, the Wither's included) has the capture's phase. In the chasm's ride shots the flash sits behind the camera (an exe frame with the emitter hidden differs only by the riders' random motion). (2) Ep106's `env_everywhere_lightningEffect` (2.25 s) is no idle: eight cutscene chores play it as a nested resource (e.g. `parlor_cs_Enter_32`, block 8.469–9.084), keying `Light Intensity` on `light_ENV_lightning_*` and the shared fill, and `FX Color Tint` on the cutscene camera; the parlor light reads 3.8100564 / 4.1457067 and the fill 2.7371898 / 2.7917142 at chore 8.5 / 8.8667 in the exe, the port's within 2e-3, and the frames match. (3) Ep107's `fx_lightFlickerBuildingChippingExcavated` (2 s) is the WalkAnimator idle of `light_env_chippingBuildingInterior` in adv_badlandsTownExcavated; at the port's phase its `Light Intensity` matches the exe's to 1e-6 over 15 frames and the `cs_Enter_1` frame matches; `adv_badlandsTownExcavated_vrStationLightsFlicker` is a nested resource of the helmet-struggle blocker (chore timing, no random phase). Ep101–103 and Ep108 have no lightning chores. All random-start idles take their phases from the never-seeded 0xda3f94 (mods rows 59, 60). [ORACLE; LOCAL]
  - Resource or chore-agent `mFlags & 1` drops every kind-4 value, the control animation's included, and every value flagged 0x400000 (the clip `Scene: Location Info` keys) (0x569bcd: `flags & 0xff000000 == 0x4000000` or `flags >> 22 & 1`; the same test at 0x7df9b1). [EXE; ORACLE 2026-10-23: Ep104 adv_biomeMontage, the riders' idle clips key an attach to "skM5_horse"/"Horse" on resources with mFlags 1; in the exe the riders stay on their horses and the Location Info callback 0x4ebfa0 never fires for them]
  - **Chore `SkeletonPoseValue`** (209 values in 151 S1 chores; none in the treehouse) is the `.anm` pose class (`ComputeValue` 0x83c6a0). Each listed bone (all 337 S1 entries have flag 0x200, homogeneous) gets an **absolute** local pose: `localQ = Qs`, `localT = R·(S·Ts)`. Bones it doesn't list are untouched, and a bone it stops driving holds its last value. It is evaluated at the owning chore's time (no `Time` curve). Interpolation: linear (slerp/lerp) only when **both** samples' tangents are 2; a stepped (1) lo sample holds; every other pair is uniform Catmull-Rom with `KeyframedValue<Transform>`'s control points (mode 4 reflects to the other end, mode 3 uses the neighbour, else reflected). So a lo-2/hi-1 pair is a spline here, not a slerp. The output Q is normalised (identity when |q|² < 1e-20). [EXE 0x83c6a0, 0x83c310, 0x7dfffb; LOCAL; research/2026-10-13/REPORT-skeleton-pose-value.md]
    - Example: Axel's map-room idle (`adv_templeHubInterior_axelMapRoom.chore`, his `Walk Animation - Idle` from `cs_mapRoom_1` at 41.84 s) has one on its blocking resource (contribution 1 from −1 s): spine1–4 −5.7°, −12.8°, −6.7°, −10.9° and neck −30° about x (the neck also turns ±20° over the 11 s loop), plus both upper arms, over `skM1_idle_axelHandsOnHips`. Axel faces the wall map, so he stands hands on hips leaning back to look up at it and scan it (chest ≈ 45°, head ≈ 67° from vertical). It plays whenever that idle shows: before and after `use_axel_1`, whose own 9900 pose covers it meanwhile. No other map-room idle has a body pose. [LOCAL Ep101 slice]
  - **Key gaps of at most 1e-4 s hold.** At load every keyed value stores each key's 1/(next.time − time), and stores 0 when the gap is ≤ 1e-4 s (`[0xc4064c]`; 0x5bce40 and its copies for the other value types, e.g. 0x7d4ba8), so a segment that short evaluates its earlier key until the next one starts [EXE; ORACLE 2026-10-24, harness, Ep104 SorenValley104 `getOnHorse_20`: Petra's turnL45 resource fades 1 → 0 over keys 0.0999 ms apart (2.2708066, 2.2709064), right where her blocking steps on; frames landing at 2.27081–2.27092 leave her exactly in place in the exe, while the port's interpolated 0.996 let her body idle's origin `absoluteNode` pull her 0.43 m for one frame (run 20261022-152724 dump 3)].
  - `KeyframedValue<Transform>` (0x5bdde0): a linear segment (lo linear, hi stepped or linear) lerps translation and slerps rotation (shortest arc, not renormalised). A stepped lo holds. Anything else is uniform Catmull-Rom: translation per component by the float rules, rotation by a pyramid of nlerps (0x677420) then renormalised. Reflected control points are 2a − b for translation and slerp(b, a, 2) for rotation.
  - **Mover** (0x7daf10): the mixed kind-4 Transform is the agent node's **local** transform, absolute in its parent's space. At weight < 1, a persistent anchor (last frame's result) moves that far toward it each frame. The additive part of the mix is then composed onto the anchor and kept there: `anchor ∘ additive` (`research/2026-10-10/sp3/REPORT-transform-values.md`).
  - **Transient movers** [EXE 0x7da840 at 0x7da99a–0x7da9b4, 0x7daf10 steps 2–5, 0x7daad0; LOCAL; implemented]: an `absoluteNode`/`pathDistanceNode` value whose flags have bit 0x100000 (transient, e.g. flags 0x4100100) is routed to the Mover's mixer +0x74, the others to +0x70 (the anchor). Each frame the Mover re-bases its anchor on the node when something else moved the node since the Mover last wrote it (step 2: a Location Info attach, Lua, a keep-world re-parent), lerps the +0x70 mix into the anchor and composes its additive part (step 3, persisted), then mixes +0x74 **on top of the anchor for that frame only** (`lerp/slerp(anchor, v, w) ∘ v.additive`, step 4) and writes the result as the node's local. When the chore ends its +0x74 values go (0x7daad0) and the node returns to the anchor. Ep101 has 988 transient `absoluteNode` values in 273 chores (netherTrain tile movers, wildernessTile `group_scrollingTiles`, `obj_lookAt*`, Jesse in `use_*` chores, `obj_chairTreehouseB` in `cs_treeHouse_1`); Wilderness `cs_zombieDeathBlow2(_1)` keys `adv_wilderness_meshesF` to y −5 (scene −4) and the foliage to y −1 for its shot only. **The transient mix lies over the anchor whatever the priorities** [ORACLE 2026-11-01, Wine oracle, ep106d; Ep106 chores forced from debug starts, agents logged every frame at 1/30 s]: a lower-priority transient clip hides a higher-priority persistent one (`cs_whitePumpkinRevealed_1`: the peephole clip at 35 over the `turnL180` turn at 45, Jesse turns 153° in one frame at 6.9079 when the peephole block ends), a walk clip's transient T∘clip hides blocking that comes back before it ends (graveyard `cs_Enter_19`, 4.8587 → 5.21 s), and when it ends the agent returns to the anchor (clues `use_portrait_1` at 1.655 s, `use_portrait_8` at its end, branches `cs_branchCDan_1` 18.784–18.982 s). The port matches the exe in all of them; they are authoring artefacts the shipped game shows (docs/mods/README.md rows 67–73).
  - **A killed chore leaves its non-transient movers where they were** [ORACLE 2026-10-23, Ep103 theEndMansion escape, `tools/oracle` script `leftovers/oracle/soren2.txt`]: `env_theEndMansion_escape_amb_theGangSwimsToTheTrapdoor` (ambient dialog `amb_gangSwimsToTrapdoor`) swims Soren to the trapdoor and hides him at 13.38 s; the `amb_saveGabetra` outcome chain's `Dialog_StopBackground()` stops that dialog at 10.3 s, which retires its Exchange with Stop + Kill (dialog-runtime.md). The exe then holds Soren visible at the swim's last point (28.32, −22.26, −44.24), on his `skM1_idle_soren` standing idle only (frames: standing in mid-water, as the user saw in the port, run 20261022-115412 dump 36); the port's dump has him at (28.39, −22.31, −44.36), visible, with the same chores. The hide key after the kill time never applies.
  - **A gap between a blocking resource and a clip shows the chore under it** [ORACLE 2026-10-28, VM 3, Ep105 Skyland Town `cs_skyCity_13`]: Lukas's blocking contribution steps to 0 at 5.43733 and back to 1 at 6.44136, and his `skM1_minecraftGM_turnR45` clip contributes over 5.43723–6.43723, so for 4.1 ms (6.43723–6.44136) nothing of the cutscene drives his Mover and the lower-priority dialog blocker (`bg_skylandTown_skyCity_blocker`, priority −500) puts him at its own key, 56 m away (11.242, 166.721, 206.836). The exe evaluates the same: stepped at 1.5 ms, Lukas is at (10.992, 166.721, 262.845) up to chore time 6.437, at (11.242, 166.721, 206.836) at 6.4385 and 6.4400, back at 6.4415; a captured frame at 6.439 (and the next, at 6.449) is drawn without him (`data/work/coordinator/agents/anim5/oracle/gap`). So a frame that lands in such a gap pops the agent in the shipped game too; at the port's 90–120 frames a second it happens about twice as often as at 60. The same data shape in Skyland Throne Room Night `use_tree_1` (Milo's blocking off at 17.73769, his turn clip from 17.74371: 6 ms on `adv_skylandThroneRoomNight_miloLingering`) is run 20261027-213511 dump 28; dump 13 is the Lukas case.
  - **Clip movers:** an animation clip's kind-4 values (`absoluteNode`, e.g. in `*_add.anm`) reach the Mover too, unless the playing resource has `mFlags & 1` (0x569bc7..0x569bef). In S1, 35 mover-clip resources set that bit and about 290 don't. Additive ones (value flag 0x10000; `skM1_mineCraftGMHoldSwordOpen_swingSwordBig_add` moves Jesse +1.068 along his local Z) compose as above. Non-additive clip `absoluteNode` values are absolute in the agent's parent space. When the playing resource's control animation carries a kind-7 `absoluteNode` T (targeted blocking; every S1 T is additive-flagged), the clip value is wrapped in a `BlockingValue` (0x7e07ec) and the Mover receives T ∘ clip(t) (0x9e5110), with T evaluated live at the owning chore's time and weight 1 (no anchor at the block start). T applies only if it has keys, isn't disabled (flag 1), and the resource's `Chore Resource- Targeted Blocking Agent Names` track (u64, stepped) is absent or equals the agent's parent symbol (0 for unparented or identity-ancestor agents, 0x9e4e90). The identity test reads each ancestor node's **live** local transform (q exactly (0,0,0,1), |t|² < 1e-8; node+0x1c/+0x2c), not the scene file's: templeHubNight's `dummy_shelterAttachments` is at the identity in the scene, its idle chore moves it to (-6, 29, -5), and the cookie and fight chores' names track holds crc64("dummy_shelterAttachments" + "dummy_shelterAttachments") (`cac0c94311fbdbc9`), which only the live test matches [EXE; LOCAL]. For a parent bone the symbol is crc64(bone name + parent agent): Ep102 `env_magnusVillage_cs_netherAxel_1` names `3cd30d731db4d3ed` = crc64("root" + "obj_mineCart") for Axel in his cart, the bow chores crc64(hand bone + "Jesse"). The CRC has init 0 and no final xor, so it continues from the bone's Symbol when the slice only knows the bone by its Symbol (the slicer keeps unknown joint names as 16-hex; all of `skM1_jesse` and the prop rigs) [LOCAL; Ep101: 7 keys, Ep102: 17]. The gate runs when the Mover pulls the BlockingValue, after the frame's property flush has re-parented the node, so a chore that changes the agent's `Scene: Location Info` in the frame a gated clip starts (netherAxel_1 at 8.479 s: the riders leave the carts as their walk clips, gated to "no parent", start) is gated against the new attachment [INFERRED from the call order and the seamless data; ours mixes that agent's movers again]. A nested chore resource's T is composed onto the nested mover mix. The editor bakes T from the blocking keys (T ∘ clip(0) = the blocking key to 0.03 mm). Resource or chore-agent `mFlags & 1` drops the kind-4 values. When every weight is 0 the Mover keeps its anchor. [EXE; LOCAL; footage; research/2026-10-11/sp3f/REPORT-blocking-movers.txt]
  - **T touches only the absolute slot; a zero-rotation T is inert on an additive mover** [ORACLE 2026-10-18, Ep101 `env_forestTreehouse_cs_treeHouse_1`; EXE 0x9e5110, 0x9ed610]. The mixer entry the BlockingValue fills is 0x4c bytes: absolute q at +0x00, t at +0x10; additive q at +0x20, t at +0x30; absolute weight +0x40, additive weight +0x44, +0x48 = 1. The mixer (0x9ed610) zeroes the absolute q/t before the value runs (0x9ed86d), so an entry the clip doesn't fill absolutely is all zeros. 0x9e5110 composes T onto the absolute slot only, by the plain Hamilton product, with no normalisation; the additive slot passes through. The entry joins the absolute blend only when +0x40 or +0x44 exceeds the epsilon (0x9ed8f0); the additive slot is blended with the resource weight (0x9ed957) either way. Measured: `skM1_mineCraftGMHoldSwordOpen_swingSwordBig_add.chore`'s T (one key, q (0, 0, 0, 0), t (0.7547, 15.9958, 0.1235)) gives the absolute slot q (0, 0, 0, 0), t = T.t on every frame of its 1.77 s, with both weights 0, while the additive t ramps 0 → 1.067898 along local Z (Jesse's step) and the additive q stays (0, 0, 0, 1). So in that shot the zero rotation never reaches the node. All 48 calls (over 1.73 s) were on one BlockingValue instance; with the debugger attached the game ran at about 25 fps under WARP. **The mixer normalises the absolute rotation; (0, 0, 0, 0) becomes identity** [ORACLE 2026-10-18, injected in the treehouse]. With a breakpoint at 0x9e5426 the composed absolute value of one BlockingValue (weight 1, the only absolute entry of its mixer) was overwritten for 48 frames, and the output of its mixer (0x9ed610, read at the return) was logged. With q = (0, 0, 0, 0) the output was q = (0, 0, 0, 1) every frame, translation unchanged. With q halved to (0, 0.2063, 0, −0.4555) the output was (0, 0.4125, 0, −0.9109), so normalised. Before and after the window the output was the composed value (blended with a second entry at the start). So a zero rotation that does reach the absolute blend (a zero T over an absolute clip mover with weight > 0) gives the parent's orientation, not a degenerate matrix. Port: `JointOps` (mcsm_chore mixer.dart) gives identity for a zero rotation (vector_math's normalize leaves it at zero); in the Ep101/Ep102 runs this changes the frames of `cs_enterIvor_3`, the NetherTrainTile tile movers and Ep102 `cs_axelArrival_19` (the ghast fireball). A T that interpolates from a zero key gives the other key's rotation once normalised. Where zero keys sit in the data [LOCAL, Ep101 + Ep102, every zero-rotation T over a non-additive clip]: they are either the last key at the instant the contribution track ends (so the mixer never evaluates them: e.g. `env_forestTile_cs_Enter_1`'s `skM5_reuben_run`, the three `turn90RToRun` T's in Nether Transition), or the first key with the next key at the same time (`walkBackwards`, `nohrAxel_1`), or 0.29 s before it (`cs_enterIvor_1/3`, `walk.anm`; the only real interpolation-from-zero spans). The additive and nested-chore cases observed (treehouse `swingSwordBig_add`, Town Fair Destroyed `cs_witherSucks_7`'s `skM1_minecraftGM_run_add`) are inert as above.
  - **Measured mover handovers: the exe's chore time agrees with the data, and the port matches** [ORACLE 2026-10-18 logs `cart.log`, `saveg.log`; re-read 2026-10-18 by `fix-timing`]. The node was read every frame (wall ticks of 15.6 ms). Wall time is not chore time in these runs, for two reasons: (1) a `Scene: Location Info` key holds its first value before it, so an attach keyed at 1.303 s fires when the chore starts (confirmed by the storm's events below, which sit at their data times only with the attach at 0) (`obj_scaleWitherStorm` onto WitherstormStageA in `cs_saveGabriel_1`), and (2) under the debugger the frames take 47–94 ms, so QuickTimeEvent.lua's `PlayerSucks` (`GetFrameTime() > 0.034`) eased the scene's time scale toward 0.9 during the ghast fight (engine-api.md "Scene time scale"). Calibrated on the data's own events instead, both shots play exactly as the port plays them; there is no chore-timing difference to fix.
    - **Ep102 `env_theNetherTransition_cs_getinCart_12`, `obj_mineCart`:** the turn (res 43, `obj_mineCart_skM1_jesseSittingInCart_turnCartLeft.anm` under its one-key T) enters at the blocking's contribution step at 5.6122 s (the node jumps from z −0.66 to 1.504, the blocking's eased approach cut off), and every one of the 34 frames to the handover lies on the port's T ∘ clip path within 1 cm and 1° (the 9° roll mid-turn included: q (−0.079, 0.179, −0.034, 0.980) at (−12.271, −0.007, 5.904)). The last frame before the jump back is at (−5.425, −0.021, 6.498) = T ∘ clip at chore 7.252 s; the next is the blocking key (−8.040, 0.007, 6.501) of 7.3121 s. So the 2.62 m jump back sits at the same chore time as the port's. The creep to (−7.025, 6.524) and the fast run after 8.1113 s follow the blocking keys. Between the 5.6122 and 7.3121 events the exe advanced 1.70 s of chore time in 1.89 s of wall time (scene scale ≈ 0.9). The frame advance is about 0.7 m at 8.6 m/s, whatever the wall gap.
      - Reached by winning the ghast fight: "Ghast Fight w/Axel", right click once (sword), then click every 0.45 s.
      - **`obj_mineCart2` measured too** [ORACLE 2026-10-19, `fix-ghastqte`; VM 2 log `sC.log`, fixed 1/30 s frames; its node taken from its own `Scene: Location Info` callback at the scene load]. In `getinCart_12` it enters the turn at (−12.484, 0.005, −0.216) (the port's 201.07 s frame: same to 1 mm), rolls to q (0.029, −0.073, 0.026, 0.997) and dips to y −0.18 m as the port does (every exe frame within 0.12 m of the port's path, sampled 0.25 m per frame, and 2.5°), and jumps back 3.36 m to the blocking key (−10.213, 0.005, 6.520) (the port: (−10.214, 0.005, 6.520)). In `cs_ghastEscape_Walk` all three carts jump 0.75 m at the chore's start (cart 2 4.824 → 4.071, behind the held cut) and then move along their blockings at 0.0142 m per frame (0.426 m/s) to the walk's end, as in the port; the user's run paused that walk with the pause menu (Space) at 171.37–172.66 s, so the carts stood still there. Cart 2 is faithful in both chores.
    - **Ep101 `env_townFairHall_cs_saveGabriel_1`, WitherstormStageA** (agent node, root-parented). With chore time 0 at the `obj_scaleWitherStorm` attach: it holds t (−0.374, 3.177, −5.042), q (0, 0.0183, 0, 0.9998) until about 2.18 s, then moves at 0.1 m per frame (2.17 m/s wall; −0.08 m/s in z) to (5.581, 3.177, −5.260), and snaps back to (1.604, 3.177, −5.114) about 5.02 s in. This is the data: `skM0_witherstormStageA_moveLeft.anm` (res 44, priority 2) moves its mover 6 m along +x over 1.9667 s, played over 2.1256–4.8968 s (2.165 m/s) under T = the start pose, and the blocking (res 17, priority 100000) is stepped: contribution 1 until 3.0397 s, 0 until 4.8933 s, then 1 again at its held key (1.604, −5.114). From 2.1256 to 3.0397 s the blocking's own linear segment lies on the same line as T ∘ clip (the editor's bake), so the motion shows no seam at 3.04 s; the snap is the blocking's return at 4.8933 s (2.768 s of chore time after the start against 2.84 s of wall). The port plays the same (route_bench `MCSM_TRACE` on run 20261015-185315).
      - Caveat: reached by patching the Town Fair Hall flow's jump to `cs_witherUnleashed` in memory so that it went straight to `cs_saveGabriel`. The earlier cuts did not play, so the agent's prior state may differ from a real playthrough; the storm's path in this chore comes from its own keys (the blocking holds its first key before 2.1256 s), so it does not depend on that. The camera was not captured; `cam_cutsceneChore` is driven by the chore's own blocking from 0 s (contribution 1, held before its first key), and the chore's "Active Camera" key at 3.1068 s (a String value) holds before it as the bool and handle values do [INFERRED for String], so the view is that camera from the start, as in the port.
  - **Unwrapped clip movers stay absolute.** With no T on the resource, the clip's non-additive `absoluteNode` enters the mixer raw (0x7e07dc → 0x7e088b). Nothing in the clip makes it relative: the controller's relative bit 0x10000000 comes only from resource `mFlags & 0x20000` (0x6ed366), and meta-op 3 (0x569ab0) forwards kind 4 unchanged. Under a non-empty group include the value is kept, unmasked (0x7e04f6, pref 0xdd13f8 on). An in-place walk or run cycle (`skM1_minecraftGM_walk.anm`, 0 → (0, 0, 1.31) per 0.8 s) therefore puts the agent at its parent's origin whenever it decides the Mover. Authors key the blocking off only behind a camera cut: in ForestStage `cs_competition_21`, Petra stands at the origin from cut 6.3829 to cut 8.9923, behind that shot's camera. [EXE; LOCAL; REPORT-unwrapped-clip-movers]
  - **`KeyframedValue<Handle<PropertySet>>`** (0x8ad840) also holds its first key before it, at full contribution; an empty track outputs weight 0 (0x8ad872). [EXE, REPORT-camera-fov D3]
  - **`KeyframedValue<bool>`:** before the first key it holds the first key's value (0x7d5091). A linear segment (lo mode 2, hi mode 1 or 2) switches at u ≥ 0.5 (0x7d5013..0x7d502f, the constant 0.5f at 0xc2c67c); S1's treehouse bool segments are all stepped (mode 1).
  - **`KeyframedValue<Vector3>` interpolates** like a float, per component, and mixes like a Color: Ep106 `obj_paintingRabbit`'s `Render Axis Scale` (env_creepyMansionInterior_branches_working_cs_Enter_10, nested in `use_peephole_8`: stepped to 2 at 1.811, then a knot pair 2 → 1 over 2.679–5.672 s) reads 1.99009, 1.74335, 1.51306, 1.24987, 1.14130, 1.01958 at peephole_8 times 2.75–5.70, each the same fraction of the way as the painting's own `absoluteNode` translation (a linear segment at the nested chore's time) [ORACLE 2026-11-01, Wine oracle, ep106c, `data/evidence/ep106c/oracle/s7.txt`]. The port stepped every property that was not a float or a Color until then, so the painting stayed at twice its size until 5.672 s and the peephole close-up framed its forehead with the eye holes at the bottom edge (run 20261101-111530 dump 11). S1 keys interpolating Vector3s on `Render Axis Scale` (9 Ep106 chores, e.g. Basement `cs_jumpScare_3`, `ui_craftingHighlight_idle`), the UI aspect-ratio `Extents Min`/`Max` and the dialog box buttons' select/deselect value. [ORACLE; LOCAL]
  - **Zero-quaternion keys in an additive camera clip leave the camera's rotation valid.** `cam_camCutscene_driveSlow_add.anm` (Ep101, Ep106, Ep108 slices; the only S1 prop clip with them) keys `absoluteNode` rotations (0, 0, 0, 0) everywhere but 0, 1.5, 1.533 and 2.4 s. In Ep106 Basement `cs_outroBasement_2` (played from 6.385 s, contribution up to 0.6) the exe's cam_cutsceneChore reads (−0.0154, 0.2346, 0.0041, 0.9720) at 7.897 s and (−0.0167, 0.2345, 0.0041, 0.9720) at 8.013 s, a steady shot [ORACLE 2026-11-01, Wine oracle, ep106c]. The rule is 0x83c310's: before its slerp from the identity (0x675830) a rotation with |q|² − 1e-20 < 0 becomes (0, 0, 0, 1) [EXE]. The port took the zero axis straight into the axis-angle and got (0, 0, 0, cos(πw/2)), at weight 1 a zero camera rotation from 6.41 s (the first zero key) except at 7.985–8.03 s, where the clip sits between its identity keys at 1.5/1.533 s; the degenerate camera drew another view and the right one flashed for three frames (run 20261101-111530 dump 15, "weird couple of frames"). Fixed 2026-11-01 (ep106c): the port's camera then reads (−0.01509, 0.23458, 0.00406, 0.97197) at 7.89 s. [EXE; ORACLE; LOCAL]
- **Mixing:** contribution and additive curves feed per-agent, per-value priority mixers; bone-group masks come from the skeleton's `mResourceGroupMembership`, applied at each nesting level.
  - Under a non-empty include, non-skeletal values (properties) are dropped unless the pref "Chore Agent Group Filter Includes Nonskeleton" is on or the receiving chore agent has `mFlags & 2`. S1's `project_general.prop` turns the pref **on**, so they are kept.
  - **Additive masks:** an entry masks the additive layers of lower priority groups by `1 + (r.additiveMix · ctrl.additiveMix − 1) · w`, the group minimum scaling what is left below (`ctrl.additiveMix` = 1 − the resource's `additive(t)`). w is the entry's weight, `mask · ctrl contribution · wParent` (0x9ed610), also for a nested chore's mixer entering the outer one: a nested chore fading out masks the layers below only as far as its resource controller still contributes [ORACLE 2026-10-24, harness, Ep102 SorenInterior `cs_potionOfSwiftness_3`: Gabriel's `swingSwordLunge` (resource 12, additive 1 from 0.735, contribution 1 → 0 over 1.419–1.718) lets his head look-at through as it fades — head yaw −69° at 1.583, −87° at 1.633, −105° at 1.683, −117° at 1.733; the port had applied the mask at the bone mask only, holding the head forward until the block's end and snapping 113° in one frame at 1.718 (run 20261022-111436 dump 19)]. A mixer's own output carries `out.additiveMix` = the product of its groups' minima, so a mask inside a nested chore reaches the outer mixers too: `jesse_lookAtsOff.chore` nested in the treehouse blocker idle (−500, the Background slot base; REPORT-executor Q6) masks the eyes chore's head look-at (−598) and every lower additive on the body groups. [EXE 0x926dfb, `research/2026-10-10/sp3/REPORT-transform-values.md`; LOCAL D1 data, footage pupils at 26/29/37 s]
  - **The list order of a mixer** (rebuild 0x6b3710, insert 0x6b3680, add 0x6b3fbb–0x6b3fdc) [EXE; ORACLE 2026-10-29]: each mixer keeps an active and an inactive list. A new entry goes to the **head** of the inactive list and marks the mixer dirty, as do a controller contribution crossing 1e-5 (0x6b38e0) and an additiveMix crossing 1 (0x6b3950). The next mix rebuilds: the active list followed by the inactive one is walked in order; a disabled entry or one whose controller contribution (+0x20) is under 1e-5 goes to the head of the inactive list, the rest are sorted in by controller priority, highest first, after those already there with the same priority. So within a priority the order is when each entry became active, and the resources a chore adds at once (its Play, resource order) start in **reverse** resource order. Additive layers of one priority compose in that order (acc = acc · a, 0x9ed610). Ep105 `env_newWorld_cs_freeFalling_8`: Isa's `headGesture_lookRight_add` (resource 31, contribution 0.3 from the start) composes before her two `lookUpNoEyes_add` (28, 30), and at 12.5 s, after 30 went inactive and came back at 12.09 s, still before it; exe head joint read with probe agents attached to the node (`AgentAttachToNode(probe, "Isa", "head", false)` + `AgentGetWorldRotQuat`) matches the port to 1e-5 at 2.267 and 12.5 s; the port composed in resource order until 2026-10-29 (3.4° off at 2.267 s). Port: `ChoreEngine._poseOrder`, the SkeletonPose mixer of each ChoreAgentInst (one per value kind, REPORT-chores); the property and mover mixers still take resource order (their own lists are not emulated yet). In S1 about a quarter of the chore agents with two or more pose resources have an equal-priority additive pair that this reorders (ep101 1,175 of 4,347, ep105 1,575 of 5,653; only pairs on the same bones change the pose). The treehouse D1 frames are unchanged.
  - **The skeleton pose mixer does the same, per bone** (`AnimationMixer<SkeletonPose>::ComputeValue` 0x9e72c0, traced 2026-10-16) [EXE]:
    - an entry whose first priority is below `mixer+0x34` (the lowest priority of any additive-flagged value or controller with additiveMix < 1, rebuild 0x6b3710) skips straight to the plain loop (0x9e76fd → 0x9e8651), where additive parts are never composed;
    - in the additive loop, a value adds to the group's mask only when it is additive-flagged (value byte +0x12 bit 0; a nested mixer has it when any of its entries does) or its controller's additiveMix (+0x4c) is not 1 (0x9e7c89–0x9e7ca2); the mask is `1 + (r.additiveMix[bone] · ctrl.additiveMix − 1) · w[bone]` (0x9e7da6–0x9e7dcc), min'd within the group (0x9e7f15);
    - **w[bone] is the bone mask · contribution on every bone, not only the bones the clip animates** [EXE 0x9e7da6, 0x9ed610; ORACLE 2026-10-28, VM 3, Ep105 `use_reggie_5`]: a face-only style idle keying `additive` = 1 (`skM1_idle_reggieSurpriseA`) hides the guards idle's `handToChinThinking_add` on Reggie's arm too, and his hand rises to his chin only when the harness kills that idle. Until 2026-10-28 the port masked only the bones the clip had tracks for, so when his hands-behind-back idle ended the gesture snapped in (run 20261027-213511 dump 17). Port: bones the clip lacks get an identity additive entry carrying the mask (`mcsm_chore` engine, `_animatedJoints`);
    - **the same for a nested chore resource whose `additive` curve is above 0**: its mixer entry masks the lower groups' additive layers on every bone its group mask reaches, not only on the bones the nested chore's own values touch [ORACLE 2026-11-01, Wine oracle, ep107c; Ep107 BadlandsTownConstruct `env_badlandsTownConstruct_struggle_yankHeartSecondTime_3`]: its resource 37 nests `jesse_eyes_lookAtsOff.chore` (a face clip only, `additive` 1, contribution 1 from 1.583 s); with it playing, killing `jesse_eyes_default` (−548, the head and eye look-ats) changes no bone of Jesse in the exe (head, `heel_L`, `wrist_R` equal to 1e-6 at 2.408 s), and his heel moves smoothly through 2.2–2.55 s (data/evidence/ep107c/oracle/M-with.json, M-without.json, L-heel.json). The port masked only the face bones, so the head look-at's whole-body `skM1_jesse_lookAtRightToLeft_add_noMask` axis clip reached his legs; its target almost straight above his head made the yaw swing 50–100° a frame and his feet jumped 0.25–0.3 m (run 20261101-181456 dump 12). Port: the bones no nested part covers get the identity additive entry with weight `mask`, mask weight `mask · contribution` (`mcsm_chore` engine, the `ResourceKind.chore` case);
    - on a priority change the remaining-additive buffer is multiplied by the last group's mask, then rated full / partial / zero (0x9e7881–0x9e7919); a full group ends the walk only when the remaining additive is zero (0x9e7961–0x9e7988);
    - a non-additive value at additiveMix 1 never touches the mask, whatever its weight: a full-body absolute pose at a higher priority (a dialog chore at 9900, a style idle at −600) does **not** hide a lower chore's additive layers; only an `additive` curve (or a nested mixer carrying one) does;
    - the per-bone result `out+0x10` (additiveMix) starts at 1 (0x98d590 / 0x98d5d0) and is written only at the end of the additive loop (0x9e79bb–0x9e7a44: the product of the two buffers); SPV/CSPK outputs (0x83c310, 0x843050) never write it.
  - So base-layer additives under dialogs are masked by content, not by the mixer: 198 of 261 S1 body style idle chores (`skM*_idle_*`) key `additive` = 1 and hide the walk idle's additive layers while they play; 63 key 0 and don't, among them PETRA-BODY StandA (`skM1_idle_petra.chore`; her LeftHandHip / HandsOnHips idles key 1) and REUBEN-BODY StandA. Example: in the townFair backstage, Petra's `Walk Animation - Idle` (`adv_townFairHallBackstage_petraInvestigateidle.chore`, −1000) keys two `skM1_minecraftGM_lookDown_add` layers at constant contributions 0.667 and 1.0; in `use_petra_3` her body is the dialog's `skM1_petraStandA_toLeftHandHip` (9900, contribution 1 before its first key) over the StandA style idle, so her head stays ≈ 52° down until the style idle turns to Hips at 6.19 s. [EXE above; LOCAL Ep101 slice]
  - **Strings and bools** don't blend (0x92c5d0 / 0x9253d0). In each priority group the last live entry wins, at the group's largest weight. The result is the highest group whose weight is at least half the largest. Additive (value flag 0x10000) strings never show.
  - **Handles** (`Handle<T>` values, e.g. a camera's "Lens - Current Lens") don't blend either, but their mixer (`AnimationMixer<Handle<T>>::ComputeValue`, the template family at 0x8f0cb0–0x90ca51, e.g. 0x8f16b0) has **no half-weight test**: per priority group the last live entry (weight > 1e-5) at the group's largest weight, a group above 0.99999 ends the walk, and the result is the highest group's value (0x8f1c43–0x8f1d05 overwrites from the lowest group up); the output weight is the largest group weight. So a higher-priority handle wins at any weight. [EXE; ORACLE 2026-11-01, Wine oracle, ep106d: in Ep106's clues `(dirTrim) cs_outroInvestigation_1` master, the nested `cs_portraits_1_toEMBED` (priority 1000, contribution ramp 6.90124 → 6.90154) brings lens_100mm over the outer chore's lens_70mm (priority 10, weight 1) at master 6.90127, weight 0.1; CameraLens.lua's lens callback then holds that frame with `RenderDelay(1)`. The same between two root chores: two plays of Ep102's `env_sorenCourtyard_timer_hopAcrossColumns_3`, 9900 at contribution 0.067 (lens_42mm) over 9899 at 1 (lens_35mm), give lens_42mm, FOV 54.504; at contribution 0 lens_35mm, 63.440 (corpus ep102-A t 2406.0, the QTE timer's crossfade). The port used the String rule for handles until fix-ep106d, so the lens and its hold came a frame late and the ramp's blended camera frame was drawn (run 20261101-111530 dump 7).]
  - **Voice lines:** a LanguageRes resource's controller runs at priority **10000** (0x626edf), whatever its `mPriority`. Its lip-sync clip's values (`Speaker - Mouth Shape`) enter the speaker's mixers there, so lip sync beats mood mouths (95/98) for the whole line (`research/2026-10-10/sp3/REPORT-mouth-mixing.md`).
- **End:** a chore releases its pose unless end-pause is set.
- **Procedural_LookAt** (resource typeCrc `bc6b9f28cc33a947` = CRC64("Procedural_LookAt")) [EXE, LOCAL, footage; `research/2026-10-11/sp3g/REPORT-lookat.txt`]:
  - The embedded object is empty; the settings are the resource's mResourceProperties over `module_procedual_look_at.prop`: Host Agent Node (default `head`), Target Agent (exactly `cam` means the bottom scene's camera: 0x826e4c compares the whole string with "cam" after the remap, then 0x4949e0 SceneGetBottom → 0x499cf0 its camera), Target Agent Node (default `LookHere`; ignored for a skeleton-less target), Target Agent Node Offset, Constraints (Max/Min LeftRight, Max/Min Up, LR/UD fixed offsets — the type's field names spell "Offsset"), X/Y Axis Chore (AnimOrChore), Rotate Host Node (default true), Maximum Per Second Angle Increment (default 300), Compute Stage (0 Idle, 1 Dialog Chore, 2 Final; default 1).
  - A character's `Walk Animation - Eyes` chore (`<name>_eyes_default.chore`, played by the WalkAnimator at priority **−598**, 0x6de4ec) holds two: the head (target `obj_lookAt<Name>`, stage 0, ±170/±80, full-body additive axis chores) and the eyes (`obj_lookAt<Name>Eyes`, stage 2, ±45/±20 — Olivia ±25 — pupil-slide clips). Reuben's uses the module defaults (stage 1, 300°/s).
  - Solve (0x826c50), once per frame when the agent's pose is first needed, after the frame's Movers (engine-api.md "The frame"): the target and the camera are where this frame's Movers put them; the host's skeleton is last frame's (the stage-0 absolute pose, the stage-2 final pose). P = the target node's world · offset; d = host node⁻¹ · P, with the host's world from the absolute pose (no additive layers) at stage 0 and the final pose at stage 2; yaw = sign(dx)·acos(dz/|dxz|), pitch = asin(dy/|d|) (sign(0) = 0, 1e-20 guards); per axis the constraint whose range is nearest wins (its fixed offset added; none: 0 within ±90); the rate limit clamps to last ± max/s·dt when max/s ≠ 0; x = yawC/MaxLR (or (yawC − MinLR)/(−MinLR) − 1 below 0), likewise y, clamped to [−1, 1]. Each axis chore (on a manual controller) is set to (x + 1)/2 of its length — an anim axis to that fraction — and its additive clip values enter the agent's mix as additive entries at the resource's priority and group mask; a missing target keeps the last times.
  - **Rotate Host Node** [EXE 0x825a94..0x825b4c, 0x829650, 0x829410, 0x8287fa..0x828b96, 0x825450; LOCAL Ep102 data]: AddToChoreInst makes a second value, Procedural_LookAt_Value (ctor 0x822fc0, vtable 0xc4355c, ComputeValue 0x829650), beside the animated one when axis chores are set. With **Use Private Node** (+0x70, default true; every S1 look-at that rotates its host) 0x825450 makes the skeleton node `<host>:procedural look` (fresh SklNode: identity, zero translation), attaches it to the host's parent and the host to it, and the value is a Transform value (type 3) named after that node. ComputeValue (0x829410) runs Solve and, when it succeeds, outputs `Quaternion::SetEuler(X = −pitchC·π/180, Y = yawC·π/180, Z = 0)` (0x675c90) = qY(yawC)·qX(−pitchC) with the node's current translation (zero), at the resource's contribution; a failed Solve (no target, a target-less module-default look-at) outputs identity (0x82959f). Without a private node it writes the host joint of the SkeletonPose (0x98d4d0) at the joint's contribution (flag 0x200). Solve's Rotate Host branch ignores the Compute Stage: it sets the host node's local rotation to +0x80 (identity, 0x825618), rebuilds its world from the parent's (final pose), takes d = conj(worldQ)·(P − worldT), and restores the rotation. So with the private node d is P in the host's parent frame. Ep101: `jesse_lookAt` (head, spine0/2/3) and the zombies' and endermen's `*_lookAt_combat` (spine0); Ep102: Calvin and IntellectualMaleB in EllieCourtyard (head, ±30/−20..35, 300°/s), Magnus at the temple.
  - The port: the private node's entries mix in its own mixer, nested like other non-skeletal values (dropped with them under a resource group include); its value holds when nothing drives it and a partly covered value blends from it (the SklNode hold rule; INFERRED for these nodes); the host's final local becomes (P·Q, P·T). The absolute pose (stage 0's source, bones only) leaves it out.
  - Targets: the WalkAnimator's `SetAgent` (0x6dfca0) registers 0x6df620 on `Eye Look-At Properties` (at 0x6dfeeb, before `Idle Agent Remap`) and fires it with the current value (0x42c6a0), and again on a change. With a handle that names a loading props (an empty handle is skipped: the sheep, lights and torches inherit module_walk_animator's), the pref `Project Generates Procedural Look At Targets` true (0x402620 on [0xdd5de8]; project_auto_acting.prop) and a global function `GenerateLookAtTargets` (0x512500), it calls that function on a new main-state thread resumed at once (0x512b40) with the agent and the props handle [EXE 0x6df620–0x6df8a7]. ProceduralLookAt.lua's GenerateLookAtTargets: `obj_lookAt<Name>` attached to the agent's root at `Eye Look-At Position` (0, 1.5, 1.5), and with `Eye Look-At Child Properties` `obj_lookAt<Name>Eyes` attached to it at the origin; chores key them with blocking tracks. `*_lookAtsOff.chore` masks the layers with additive = 1 entries (Jesse's head is masked for most of D1; his eyes are live).
  - Ep101's `jesse_eyes_lookRightLeft_add.anm` is a 2-sample CSPK (lerp): x = −1 slides the pupil 0.0319 (Ep105+ re-exported it as a 61-sample eased SPV, 0.045).

**More resolved key names** [LOCAL]:

| Hash | Name |
|---|---|
| a0cdef2c… | `Chore Resource- Targeted Blocking Agent Names` |
| ed39f3e4… | `Chore Resource Property- Clip Resource Filter` |
| 7ed5ab1e… | `Struggle - Scrubbable Chore` |
| 72502b1e… | `Chore Scrubber - Chore` |
| 6e40013e… | `Sound3d: Draw Min/Max Spheres` |

## Dialog (`.dlog`, class `Dlg`)

S1 Dlg a9817ccf, DlgNode 3342ae29.

```
Dlg: DlgObjIDOwner; TaskOwner; String mName; i32 mVersion; DlgObjID mDefFolderID; LanguageDB mLangDB (empty in MCSM);
     u32 mProjectID; Symbol mResourceLocationID; i32 mChronology; Flags; DependencyLoader<1>; PropertySet mProdReportProps;
     JiraRecordManager (empty); bool mbHasToolOnlyData;
     tail: u32 nFolders × DlgFolder; u32 nNodes × {u64 crc64(nodeClass); node}; bool toolFlag
DlgNode base: DlgObjIDOwner (id); DlgVisibilityConditionsOwner{bool mbDiesOff; Flags; DlgDownstreamVisibilityConditions;
     String mScriptVisCond (Lua); Rule if flags&1}; DlgObjectPropsOwner{Flags; &1 user, &2 production, &4 tool PropertySets};
     TaskOwner; DlgNodeLink mPrev; DlgNodeLink mNext; Symbol mName; Flags; i32 mChainContextTypeID
DlgNodeLink = {DlgObjIDOwner target; i32 mRequiredCCType}
DlgChild = {DlgChainHead{own id; DlgNodeLink first}; Symbol mName; vis; props; DlgNodeLink mParent}
Child/condition sets: u32 n × {u64 crc64(class); object}
```

**Node classes and their extra members**
- **Start:** PropertySet; its `mName` is the entry name.
- **Exchange:** f32 priority; `Handle<Chore>` (the performance chore); DCArray<{i32 id; i32 type}>; plus a DlgLineCollection holding landb IDs.
- **Text:** LanguageResProxy{u32 id}.
- **Choices:** choices (DlgChild + conditions), pre-choice and post-choice.
- **Conditional:** cases.
- **Logic:** Rule.
- **Script:** Lua text, `blocking`, `executeOnRetire`.
- **Jump:** target link or name; target class (name / parent / after-parent-wait); behaviour (jump / jump+return / return); choice transparency; visibility; Handle<Dlg>.
- **Idle:** Handle<Chore>, transition time, slot.
- **Wait:** conditions.
- **Chore:** handle, i32, loop.
- **Sequence:** elements, playback mode, criteria.
- **Marker, Notes, Exit.**
- **S1 only:** Parallel. **S2 only:** CancelChoices, StoryBoard. In the S2 install, DlgNodeCancelChoices is in 4 dlogs and DlgNodeStoryBoard only in `env_rivalTown.dlog`. Those are the only reason `dlogToFlow` stops on 5 of the 77 S2 dlogs; the other 72 convert with 0 validation problems [LOCAL 2026-11-02, `research/2026-11-02/s2survey/flow_check.dart`].

**Conditions and rules**
- Conditions: `DlgConditionInput` (empty = the player's pick), `DlgConditionTime{i32; f32 seconds}`, `DlgConditionRule{Rule}`.
- `Rule{String name; String runtimePropName; Flags; LogicGroup conditions, actions, else; String agentCategory}`.
- `LogicGroup{i32 op; Map<String agent, LogicItem>; DCArray<LogicGroup>; i32; i32; String}`.
- `LogicItem{PropertySet (key → value); String; Map<Symbol,bool> negate; Map<Symbol,int> comparison; Map<Symbol,int> action}`.
  - A rule's action items set their values on the agent the map key names, so an AnimOrChore value there is played on that agent: `env_templeHubInterior.dlog` sets Jesse's `Walk Animation - Forward` to `skM1_move_minecraftGMWalkSlow.anm` (the slicer binds such clips to the named agent; without the clip the WalkAnimator's forward velocity is 0 and DirectControl never moves him). [LOCAL: dump 58 of run 20261015-185315]

**Graph semantics** [LOCAL]
- Folders hold children; a child's `mLink` points to its chain's first node, a `DlgNodeStart`.
- Nodes chain through `mNext`. The end-of-chain sentinel id is `0x988d0903f713877b`, the same constant in every dlog.
- Every link carries `mRequiredCCType` 1/2/3, whose meaning isn't known yet.
- **Choices** use DlgConditionInput plus a `Choice Display Text` LanguageResProxy user prop, or `Choice - Default`.
- **Consequences** are Logic-node actions setting properties on agents such as `logic_game` (e.g. `'1 - Build Choice' = 1`), plus Script nodes running Lua (Notification_ShowChoice, Checkpoint, Game_EndScene, …). Conditions read those properties back.

**Census over all S1 dlogs**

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

**Slice example** (`env_forestTreehouse.dlog`): 289 nodes; entry starts `cs_*`, `use_*`, `logic_*`; the performance chores are named `env_forestTreehouse_<start>_<n>.chore`. [LOCAL]

**Runtime semantics:** in `dialog-runtime.md` [EXE, SP4c]:
- comparison codes 0–4 (=, <, >, ≤, ≥, agent vs item) and action codes 0–2 (set, add, subtract);
- conditional cases (the first visible in child order; no match continues);
- `mbDiesOff` (died once `NoteExecuted`, kept in `all_dlg_state`);
- choice transparency (never read at run time).

The flow format is in `flow.md`.

**Open:** `mRequiredCCType` (the walk's 0x7d0520 check against [0xc56ab0] is untraced).

**Enums [SRC TTL `Dialog.h`; used by the treehouse dlog]:**

| Enum | Values |
|---|---|
| JumpTargetClass | 1 by name, 2 parent, 3 after-parent-wait |
| JumpBehaviour | 1 jump, 2 jump+return, 3 return |
| Wait DurationClass | 1 timed, 2 indefinitely |
| Idle OverrideOption | 1 use defaults, 2 override |
| ChainContext | 1 unspecified, 2 action, 3 data |

**How a Choices node runs** [LOCAL data + script; engine scheduling INF; `research/2026-10-10/sp3/REPORT-scenario.md`]:
1. After a Choices node, the chain continues: an "Idle" Exchange, then a `Wait` (indefinitely).
2. `GameDialog.lua` sets the choice timer to the time left on that Exchange's controller. The default choice (`Choice - Default`) fires when the timer ends.
3. Picking a choice runs its chain, then the post-choice chain: an Idle-null ("Killer"), then a class-3 Jump to the node after the Wait.

## LanguageDB (`.landb`)

S1 LanguageDB 6f73c173, LanguageRes aaacec83.

```
LanguageDB: [b]UID::Owner; [b]UID::Generator; [b]Map<u32, LanguageRes>; [b]LocalizationRegistry{Map<Symbol,int>; Map<int,Symbol>};
            Flags; u32 mProjectID; [b]DCArray<ProjectDatabaseIDPair>
LanguageRes: Symbol mResName (=crc64("<id>.lang")); u32 mID; u32 mIDAlias; Handle<Animation>; Handle<SoundData>;
             DCArray<LanguageResLocal>; f32 mLengthOverride; LanguageResLocal mResolvedLocalData; EnumRecordingStatus; Flags
LanguageResLocal: String mPrefix (speaker); String mText; LocalizeInfo{Flags}
debug section: per entry {"<id>.lang", "<anm or ''>", "<wav or ''>"}, then registry strings
```

**Line → voice**
- A line plays `<mID>.wav` (FSB5) and `<mID>.anm` (lipsync), **unless its own `Handle<Animation>` / `Handle<SoundData>` are non-zero**. Those point at another line's recording, e.g. line 367345683 → `367076671.anm/.wav`. This applies to 22 of the treehouse's 256 lines; resolve the handles first. [LOCAL, 2d-1 review]
- Reused takes carry explicit handles instead, and the debug section spells them out.
- Flags: 1 synthesized, 2 ignore text lipsync, 4 hide subtitles, 8 voiced, 16 silent, 32 no animation.
- The gender variant comes from the enabled localization set, under the same file names. [LOCAL]
- The landb doesn't reference chores. Timing lives in the Exchange's performance chore as a LanguageRes resource.

## WalkBoxes (`.wbox`)

S1 7c4f3589 (Tri 99b0f37b, Edge 4923a099, Vert 81f4e436). The MCSM Edge has **no** `mFlags`, unlike TTL.

```
String mName[b]; DCArray<Tri>[b]; DCArray<Vert>[b]; DCArray<Vector3> mNormals[b]; DCArray<Quad>[b]
Tri = {[b]EnumMaterial{i32}; Flags; i32 mNormal; i32 mQuadBuddy; f32 mMaxRadius; [b]SArray<i32,3> verts;
       [b]SArray<Edge,3>; [b]SArray<i32,3> mVertOffsets; [b]SArray<f32,3> mVertScales}
Edge = {i32 v1, v2, edgeDest (neighbour tri, -1 = border), edgeDestEdge, edgeDir; f32 maxRadius}   (24 bytes)
Vert = {Flags; Vector3 pos}
```

- Edge j = (v[j], v[j+1]), and adjacency is symmetric. [LOCAL]
- Border edges contain uninitialised 0xFEEDFACE values.
- `mVertOffsets`/`mVertScales` look like insets into `mNormals` that can be recomputed. [INF]

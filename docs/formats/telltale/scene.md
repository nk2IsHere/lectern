# Scene, PropertySet and WalkBoxes

This file covers the `.scene`, `.prop` and `.wbox` classes, how a scene agent's `Scene: Location Info` attaches it, and the scene-side keys the exe reads.
The wire rules all of them share (blocking, primitives, class table) are in [archives](archives.md) "Shared serialization rules"; dlog and landb are in [dlg](dlg.md), chores in [chore](chore.md).

## Sources and verification

Member lists come from TelltaleToolLib and TelltaleToolKit, and from TelltaleToolKit's version databases keyed by the exact version CRCs. [SRC TelltaleToolLib] [SRC TelltaleToolKit versiondb]

An independent MSV5/MSV6 reader, asserting every block size and that each section is fully consumed, parses these byte-exact: [LOCAL]

| Type | S1 | S2 |
|---|---|---|
| Scenes | 200/200 | 153/154 |
| WalkBoxes | 84/84 | 49/49 |
| Props | 6332/6334 | 1299/1299 sampled |
| Chores | 950 sampled | 1094 sampled |
| Dlogs | 121/121 | 77/77 |
| English landbs | 121/121 | 77/77 |

The remaining failures are S2's `adv_prisonMaze.scene` (Enlighten data) and 2 S1 dev-only chorecorder props. [LOCAL]

## Scene (`.scene`)

S1 `Scene` fc6959f2 / `AgentInfo` a1094dee; S2 64d0d306 / 98207049; the member lists are the same. [LOCAL]

```
Scene: bool mbHidden; String mName[b]; DCArray<HandleLock<Scene>> mReferencedScenes[b];
       tail: [block] u32 nAgents; nAgents × AgentInfo
AgentInfo: String mAgentName[b]; PropertySet mAgentSceneProps[b]
```

An agent is a name plus a PropertySet. [LOCAL]
Every scene agent has `Scene: Start Visibility` (bool), `Scene: Transient` (bool) and `Scene: Location Info`. [LOCAL]
The agent's PropertySet has parent `.prop`s (usually `<agent>.prop`) that supply the real content: mesh handles, light and camera parameters, character modules. [LOCAL]
The scene overrides only the keys that changed. [LOCAL]

### The scene agent [LOCAL]

The agent named after the scene file links to:
- the walk boxes (`Walk Boxes`);
- the dialog (`Scene - Dialog`) and the entry dialog node (`Scene - Dialog Node`, e.g. `cs_treeHouse`);
- `LightEnv Probe Data`;
- the fog and LightEnv settings;
- `Scene Audio Event Banks` (the FMOD bank list).

The dialog keys are `44c71260290ab4ba` = crc64("Scene - Dialog") and `4be134a61ef2a52d` = crc64("Scene - Dialog Node"). [LOCAL]

### Agent kinds [LOCAL]

Agents are recognised by parent prop:
- meshes;
- lights (`module_light.prop`; `Light Type` 0 Directional, 1 Point, 2 Local Ambient, 3 Directional Shadows, …);
- cameras (`module_camera.prop`, `cam_lensKit.prop`);
- characters (`skM1_jesse.prop` → `player.prop` → `character.prop` → modules);
- groups, triggers, and audio interface and emitter agents.

### Renderable and character keys [LOCAL]

- Meshes: `module_renderable.prop` declares `D3D Mesh` (`Handle<D3DMesh>`, rigid props) and `D3D Mesh List` (`DCArray<Handle<D3DMesh>>`, characters).
- Per-mesh start visibility is `Mesh <mesh stem> - Visible` (bool).
  It covers 557 of the 677 unnamed scene-level keys.
- Skeleton: `Skeleton File` (`Handle<Skeleton>`), declared in `module_skeleton.prop` and set by the character prop.
  Related keys: `Skeleton Body`, `Skeleton Face`, `Render Share Skeleton With Agent`.
- Lights reach objects through `Light Groups` (`Set<Symbol>`) matched against each agent's `Render Lighting Groups`.
- Cameras: the unnamed floats `68af6db96e0722fb` (600) and `a78605bf8a5bb6d9` (0.25) are probably the far and near clip planes. [INF]
  The lens comes from `432a016a6c49ce78` → `lens_*.prop`.

### Render Share Skeleton With Agent [EXE 0x69bce0, 0x6a84a0, 0x4ec9d0, 0x6a8910, 0x69ff30, 0x68d8d0]

- The key is a String naming an agent; the render object keeps it (callback 0x69bce0 → render object +0x370). [EXE 0x69bce0]
- The render object's skeleton-instance getter 0x6a84a0 finds that agent by name (0x4ec9d0) and uses its SkeletonInstance, the component of type 0x4e9860 on agent+0x50. [EXE 0x6a84a0, 0x4ec9d0, 0x4e9860]
  It falls back to its own agent's (+0x1ec) when the name is empty or the named agent has none.
- The skinning (0x6a8910) reads it, so the sharer shows the source's pose at its own placement. [EXE 0x6a8910]
- The skinning skins the sharer's meshes with the source skeleton instance. [EXE 0x69ff30, 0x68d8d0]
  Each mesh bone-palette entry (0x38 bytes: bone Symbol, box, sphere, vertex count; no bind matrix) is looked up by Symbol in the source's Skeleton (0x69ff30 → 0x68d8d0).
  So the bind pose is the source skeleton's rest, not the sharer's.
- Where the two rests differ this is visible: Ep104's beacon crowd has Gill → GenericMale01, Aiden → GenericMale03 and Maya → GenericFemale04, whose eye and lid joints sit 6 cm lower than the source's. [LOCAL]
- Crowds use it: Ep101 has 66 sharers (TownFair, TownFairHall fans), Ep102 48 (griefers), Ep103 193, Ep104 272. [LOCAL]
  Ep103's include TheEndMansion's and the lab's endermen and SorenValley's spider children `Spider_childNN` → `Spider_parentNN`, whose chores animate only the parents.

### Slice example [LOCAL adv_forestTreehouse.scene]

`adv_forestTreehouse.scene` has 287 agents.
Of these, 40 are lights, 28 cameras (25 direct, 3 through `cam_cutscene.prop`) and 45 skinned agents on 14 skeletons.

## Location Info

`Scene: Location Info` carries an agent's transform and parenting. [LOCAL]

```
LocationInfo{String mAttachmentAgent[b]; Symbol mAttachmentNode;
             Transform mInitialLocalTransform{Quaternion mRot (x,y,z,w); Vector3 mTrans}}
```

- The transform is local to the attachment. [LOCAL]
- `mAttachmentNode == crc64(mAttachmentAgent)` means the target agent's root node; 102 of the treehouse's 103 attachments use it. [LOCAL]
  Otherwise it is a bone of that agent, e.g. `obj_redstonePile` on Olivia's `wrist_R`.

### One attach channel [EXE 0x77d0f0, 0x4ed470, 0x4ebfa0, 0x6d8de0, 0x68c380, 0x68d8d0, 0x6d8e95–0x6d8f4b]

- `Scene: Location Info` is the single attach channel. [EXE 0x77d0f0, 0x4ed470]
  Scene setup, chore `ChoreAgent::Attachment`, clip `KeyframedValue<LocationInfo>` keys and Lua `AgentAttach` (0x77d0f0 → 0x4ed470) all write it.
- The agent's handler (0x4ebfa0) re-parents the node under the target agent's root or bone (0x6d8de0 → 0x68c380), then sets its local transform to `mInitialLocalTransform`. [EXE 0x4ebfa0, 0x6d8de0, 0x68c380]
- The handler runs once per change of the property. [EXE 0x4ebfa0]
- A node Symbol the target's skeleton has no bone for (the bone search 0x68d8d0 returns −1) keeps the target's root node. [EXE 0x6d8e95–0x6d8f4b, 0x68d8d0] [LOCAL]
  The mine-cart riders of adv_theNetherTrainTile name seat Symbols (Jesse → obj_mineCartJesse, 643c441f77eb15ae) that obj_mineCart.skl lacks.
  Their chore resources' targeted-blocking names value is crc64(cart + cart), d9409ffd3e483e57, the root's gate symbol.
- The Mover then writes that node's local transform. [EXE]

### Keyed Location Info interpolates

- Between two `KeyframedValue<LocationInfo>` keys on the same agent and node, `mInitialLocalTransform` follows the Transform rules (tangent modes, Catmull-Rom and slerp), so a prop eases into a new grip; outside the keys the value steps.
  [ORACLE ep102 ForestTile env_forestTile_cs_Enter_60]
  In that chore obj_bowA's local rotation eases 7.5, 7.3, 6.6, 5.3, 3.5, 1.2, 0° a frame at 1/60 s into the flat key at 5.096 on Jesse's wrist_R.
- Across an attachment change the value steps. [INF]

### `ChoreAgent::Attachment` [EXE 0x7deb10, 0x7dce00, 0x7df430]

- Its layout: `+0x50` mbDoAttach, `+0x54` mAttachTo, `+0x70` mAttachToNode, `+0x8c` mAttachPos, `+0x98` mAttachQuat, `+0xa8` mbAttachPreserveWorldPos, `+0xa9` mbLeaveAttachedWhenComplete. [EXE]
- The controller callback 0x7deb10 applies it when the controller becomes active. [EXE 0x7deb10]
  `"nothing"` detaches.
  Otherwise `ChoreInst::Resolve(mAttachTo, recurse)` (0x7dce00) runs, then a scene lookup, and if no scene agent matches, the value is written back unchanged.
  The transform is (mAttachQuat, mAttachPos) unless the world pose is preserved.
- On deactivation without mbLeaveAttachedWhenComplete it detaches, keeping the world pose. [EXE 0x7deb10]
- The callback sits on the controller's +0x94 list (`ChoreAgentInst::SetController` 0x7df430), which runs at every activation, so a `ControllerStop`'d chore played again writes its attachments anew.
  [ORACLE harness ControllerStop then ControllerPlay]
  See [properties](engine-api/properties.md) "Chore-written values".
- Nested instances are controlled from the root's play, so their attachments apply then. [INF]

### Clip LocationInfo values [EXE 0x569eec, 0x569bcd, 0x7df9b1]

- Clip LocationInfo values flagged 0x400000 have each key's agent name resolved up the remap chain (0x569eec). [EXE 0x569eec]
- They are dropped on a resource or chore agent with `mFlags & 1` (0x569bcd, 0x7df9b1; see [chore values](chore-values.md)), a nested chore's included when its chore resource has the flag, as with its movers.
  [ORACLE ep104 biome montage master 16.5 s]
  There Reuben stays on Horse01 while the nested `skM5_action_reubenRidesOnHorseExcited` (its own resource mFlags 0, clip attach "Horse") plays under the master's mFlags-1 resource.

### Look-at targets [EXE 0x6df620] [LOCAL]

The agents `obj_lookAt<name>` and `obj_lookAt<name>Eyes` are created at run time by Lua `GenerateLookAtTargets` (ProceduralLookAt.lua), attached to each character with `Eye Look-At Properties` (callback 0x6df620); chores move them.
The look-at itself is in [chore mixing](chore-mixing.md) "Procedural_LookAt".

## Preload packages (`.scene.preloadpackagerts`, `.dlog.preloadpackagertd`) [LOCAL]

- `<scene>.scene.preloadpackagerts` is MSV5 `PreloadPackage::RuntimeDataScene`, laid out as `u32 block, u32 n, n × (u64 name crc, u64 type crc)`.
- It is the engine's own asset list for the scene; the treehouse's has 634 entries.
- S1 also ships `<dlog>.dlog.preloadpackagertd` (`PreloadPackage::RuntimeDataDialog`), with the classes and members of S2's
  ([s2/data-files](../s2/data-files.md) "Preload packages") but without `mRenderQualities`. S1 has no `_lowend` copies.
  The install holds 468 scene and 162 dialog packages, 207 and 118 of them winners.
- The winning scene packages list 103,068 keys: meshes 42,256, textures 23,366, property sets 18,483, chores 7,635, clips
  7,010, skeletons 1,420. A character's part meshes are listed one by one (`skM1_axel_armLeft.d3dmesh`) beside its
  property set (`skM1_axel.prop`), which the slicer turns into the character's rig.
- The dialog packages hold 3,378 resource vectors, 19,279 start-node offsets and 727,567 resources (clips 333,491,
  chores 206,561, meshes 46,900, sounds 30,019, textures 15,892). A mesh's or texture's earliest time is 14.2 s into its
  run at the median and 114.1 s at p90. No resource lists additional scenes.
- A latest time of 10,000 s marks a resource needed until the dialog ends, in both seasons: 438,027 of S1's dialog
  resources and 68,732 of Ep201's.
- S1's Lua preloads through them as S2's does. Preload.lua's `Preload_Scene` and `Preload_Dialog` call `ScenePreload`
  and `DlgPreload`. Game.lua's `OnStartNode` preloads a start node's `Game - Load Script On End` scene with the rest of
  the dialog as its budget (`Game_PreloadScene`). A scene's open preloads its dialog node blocking. Menu_Main.lua
  preloads the key art, the diorama and the menu's music scene. [LOCAL S1 script views]

## Other reference-bearing files [LOCAL byte-exact round trip]

- `.sprite` (`ParticleSprite`) parses losslessly (101/101).
- `.particle` round-trips with its tail codec (102/102); see [particles](visual/particles.md).
- `.probe` has its own codec; see [shading](visual/shading.md) "LightProbeData".

## PropertySet (`.prop` and embedded)

S1 6fb5e7ba, S2 21f2bcc9; the wire format is identical. [LOCAL]

```
i32 mPropVersion (=2 everywhere); u32 mPropertyFlags (0x100 typical, 0 for module_*; 0x400 = embedded parent, unseen)
[block] u32 nParents; nParents × Symbol(parent .prop file name)
        u32 nTypes; nTypes × { u64 crc64(valueTypeName); u32 n; n × { u64 crc64(keyString); value (unblocked) } }
```

- Value type names are internal type names, e.g. `Handle<WalkBoxes>` or `Map<Symbol,Symbol,less<Symbol>>`; 102 distinct ones appear across S1. [LOCAL]
- Inheritance is a DAG of parent `.prop` files, up to 23 parents. [LOCAL]
- Lookup is local first, then the parents in list order. [SRC TelltaleToolLib] [INF]
  The precedence is not traced in the exe.
- About 77 % of key names resolve from exe strings plus known key lists; the rest are known only by hash. [LOCAL]
- One S2 value type has no known name (CRC64 0xcebce1154ecbacf0, in the dialog tool's `module_dlgProps_production_exchangeNodes.prop`); a value of an unknown type can be skipped only when it is the set's last, where its bytes run to the block end. [LOCAL]

## WalkBoxes (`.wbox`)

S1 7c4f3589 (Tri 99b0f37b, Edge 4923a099, Vert 81f4e436). [LOCAL]
The MCSM Edge has no `mFlags`, unlike TelltaleToolLib's. [LOCAL]

```
String mName[b]; DCArray<Tri>[b]; DCArray<Vert>[b]; DCArray<Vector3> mNormals[b]; DCArray<Quad>[b]
Tri = {[b]EnumMaterial{i32}; Flags; i32 mNormal; i32 mQuadBuddy; f32 mMaxRadius; [b]SArray<i32,3> verts;
       [b]SArray<Edge,3>; [b]SArray<i32,3> mVertOffsets; [b]SArray<f32,3> mVertScales}
Edge = {i32 v1, v2, edgeDest (neighbour tri, -1 = border), edgeDestEdge, edgeDir; f32 maxRadius}   (24 bytes)
Vert = {Flags; Vector3 pos}
```

- Edge j is (v[j], v[j+1]), and adjacency is symmetric. [LOCAL]
- Border edges contain uninitialised 0xFEEDFACE values. [LOCAL]
- `mVertOffsets`/`mVertScales` look like insets into `mNormals` that can be recomputed. [INF]

How the exe paths over walk boxes is in [walking](engine-api/walking.md).

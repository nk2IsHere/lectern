# Slice composition (plan 2d): research report (2026-10-10)

> **Provenance.** This is a research agent's design spike for plan 2d, plus the executor's handedness probe. Confirmed format facts are folded into `docs/formats/narrative.md` and `docs/formats/visual.md`, which are the authoritative copies.
>
> Scripts: `research/2026-10-10/slice/*.py` (Python, run with `python3 -I`) and `slice/fscene_snippet.dart`. The scripts' paths point at a session scratchpad, so edit them before re-running. Game-derived outputs are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/slice/`: `chore_closure.json`, `pairs.json`, `meshes.json`, `skinlist.json`, `roots.json`, `preload_scene.json` and `pp/`.
>
> Tags:
> - [SRC scene/…]: pub package `scene` 0.4.1;
> - [SRC fs/…]: `flutter_scene` 0.24.3;
> - [DATA]: S1 game data or the slice JSON export.

## 1. The `scene` package (0.4.1)

**Document**
- `SceneDocument({DocumentId? documentId, IdAllocator? allocator, StageMetadata? stage})` holds `nodes` (Map<LocalId, NodeSpec>), `roots`, `resources`, `skins`, `animations`, `payloads`, `generator` and `formatVersion` (5). [SRC scene_document.dart:9,40-95]
- Nodes are added with `addNode(NodeSpec, {root})`, `createNode({name, transform, components, layers, root})` and `newId()`. [SRC scene_document.dart:115-145]

**Ids**
- `LocalId(session, index)` (Crockford base32 in JSON); `IdAllocator({session})` with `mint()`; `DocumentId(16 bytes)`.
- A fixed `documentId` and session give byte-identical reruns. [SRC id.dart:100-243]

**Nodes and transforms**
- `NodeSpec({id, name, transform, children, components, layers, skin, instance, visible, …})` [SRC specs.dart:263-318]:
  - the hierarchy is parent → `children`;
  - `name` is the label that animation binds by.
- `TrsTransform(translation, rotation (x,y,z,w), scale)`, held as vector_math float32, so f32 values survive exactly. [SRC specs.dart:12-59]
- **The document frame is fixed: left-handed, +Y up, +Z forward, metres.** [SRC specs.dart:1820-1825]

**Components**
- `ComponentSpec(type, properties: Map<String, PropertyValue>)` with tagged JSON values: `StringValue`, `DoubleValue`, `ListValue`, `MapValue`, `ColorValue`, `NodeRefValue`, …. [SRC specs.dart:66-85; property_value.dart:38-157]
- **Custom types need no registration.** flutter_scene skips a type it has no codec for, so our runtime registers codecs for `telltale.*` [SRC fs/lib/src/fscene/realize/realize.dart:175]. Asset references are `StringValue` paths by convention. [SRC schema/component_schema.dart:58-60]

**Assets, composition and serialisation**
- **External `.glb`:** referenced only through `PrefabInstanceSpec(source: AssetRef('../meshes/x.glb'), overrides, attachments, …)` [SRC specs.dart:156-232].
  - Paths resolve against the host document's directory, then the project root. [SRC fs/…/scene_registry.dart:206-216, 324-336, 594-605]
  - Overrides target prefab-local ids. The glTF importer mints them as `LocalId(0x5ce4e5, gltfNodeIndex)`. [SRC fs/…/fscene_emitter.dart:72-85]
  - `Attachment(hostNode, parent: prefabLocalId)` grafts a node under a prefab member, such as a bone. [SRC specs.dart:126-149]
- **Composition:** `composeScene` / `composeSceneAsync`. A single-root prefab merges into the instance node. [SRC compose/compose.dart:74-112, 241-258]
- **Skins and clips:** a skin is `NodeSpec.skin` → `SkinSpec` inside the same document, so skins travel in the `.glb` prefab. There is no external clip reference. flutter_scene binds clip channels **by node name** under a bind root [SRC fs/…/animation_clip.dart:9-12], so our runtime needs a component that lists the clips.
- **Serialisation:**
  - `writeFscene(doc)` / `readFscene(String)` (canonical JSON, JSONC in) [SRC json/fscene_json.dart:135-153];
  - `writeFsceneb` / `readFsceneb` ("FSCB" binary) [SRC binary/fsceneb.dart];
  - **NaN/±Inf throw `FsceneEncodeException`** [SRC json/canonical.dart:53-56], so Telltale NaNs must never reach a document.
- **Verified:** `slice/fscene_snippet.dart` builds a two-node document with a custom component and a `.glb` prefab instance, writes `.fscene` and `.fsceneb`, and both round-trip identically.

**flutter_scene caveats**
- The glTF cook negates Z (rotation → (−x, −y, z, w)). [SRC fs/…/gltf/coordinate_policy.dart:20-47]
- The offline glTF importer drops samplers, so cooked textures always repeat and filter. [SRC fs/…/fscene_emitter.dart:90-93]
- glTF extras probably don't survive the cook (inferred).

## 2. Handedness (executor probe)

**Question:** which frame is Telltale's world in? Two tests on S1 data, `scratchpad nprobe/handed.dart`:
1. **Texture readability.** Use the triple-product sign `dot(cross(N, dP/du), dP/dv)` over UV0 triangles. With D3D's v-down UVs, unmirrored texture regions give +1 in a left-handed world and −1 in a right-handed one.
   - Characters: `skM1` 0.1% +, `skM0` 0% +.
   - UI meshes (text): 0% +.
   - Per-mesh majority over 400 random meshes: 375 −1, 15 +1.
   - Environment blocks are mixed (`obj` 79% +, `adv` 22% +), because Minecraft block textures tile and are rotated or mirrored freely; they aren't a signal.
2. **Anatomy.** Jesse's eyes sit at +z (z 0.252), so he faces +z, and `leg_L` sits at +x (rest x = +0.132). Facing +z with the left side at +x is right-handed.

**Conclusion [LOCAL]:** the Telltale world is **right-handed, +Y up, characters facing +Z**: the glTF frame. The converted GLBs are already correct glTF. Only `.fscene` documents (left-handed) need converting: `T.z → −T.z` and `Q → (−x, −y, z, w)`, which is the same mapping flutter_scene's glTF cook applies. Check it visually in the render proof (2f): readable text, and the left hand on the left.

## 3. Treehouse scene → nodes [DATA]

**Scene and agents**
- `adv_forestTreehouse.scene` (no referenced scenes) has **287 agents**. My classification by prop chain:

  | Kind | Count |
  |---|---:|
  | Rigid mesh | 113 |
  | Skinned | 45 |
  | Light | 40 |
  | Camera | 28 |
  | Group | 5 |
  | Scene agent | 1 |
  | Other (audio 12, light probe 6, fx 15, dummy/ui 9, struggle 5, triggers 2, …) | 55 |

- 68 agents start invisible.

**`Scene: Location Info`**
- Value: `LocationInfo{mAttachmentAgent: String, mAttachmentNode: Symbol, mInitialLocalTransform: Transform{mRot xyzw, mTrans}}`, local to the attachment.
- 103 agents are attached.
  - 102 attach to the target's root node: `mAttachmentNode == crc64(mAttachmentAgent)`.
  - 1 attaches to a bone: `obj_redstonePile` on Olivia's `wrist_R` (35f49fbb806ff800).

**Props → meshes**
- An agent's parent props are `mAgentSceneProps.parents[]`, and each `.prop` has its own `parents`.
- `module_renderable.prop` declares `D3D Mesh` (`Handle<D3DMesh>`) and `D3D Mesh List` (`DCArray<Handle<D3DMesh>>`). Rigid props set the first, characters the second.
- **Per-mesh start visibility comes from the key `Mesh <mesh stem> - Visible` (bool).**
  - 49 of Jesse's 50 meshes have it.
  - It accounts for 557 of the 677 unnamed scene-level keys.
  - Across the scene: 3,569 agent-mesh instances, 2,617 visible at start.

**Skeletons**
- The key is **`Skeleton File` (`Handle<Skeleton>`)**. It is declared in `module_skeleton.prop` and set by the character prop. Related keys: `Skeleton Body`, `Skeleton Face`, `Render Share Skeleton With Agent`.
- 45 skinned agents use 14 skeletons: Jesse, Axel, Olivia, Reuben, sheep ×22, chicken ×4, creeper ×3, squid ×3, and skinned props (dragon head and wings, chests, clouds, arrows).
- **Jesse:** parents `[skM1_jesse.prop]`. `D3D Mesh List` has 50 meshes, 12 of them visible at start. `Skeleton File` = `skM1_jesse.skl`.

**Lights** (40 agents, `module_light.prop`)
- `Light Type`: 0 directional ×6, 1 point ×19, 2 local ambient ×14, 3 directional-shadow ×1.
- Intensity, Color, Wrap Around, Max/Min Distance, Turned On, Cast Shadow, …
- Lights reach objects through `Light Groups` against each agent's `Render Lighting Groups`.

**Cameras** (28 agents: 25 with `module_camera.prop` directly, 3 through `cam_cutscene.prop`)
- `Field of View`, `Aspect Ratio`, `Exposure`, DOF, FX, …
- The unnamed floats `68af6db96e0722fb` = 600 and `a78605bf8a5bb6d9` = 0.25 are probably the far and near clip planes (inferred).
- The lens comes from `432a016a6c49ce78` → `lens_*.prop`.

**Scene agent links**
- `LightEnv Probe Data` → `.probe`; `Scene Audio Event Banks` → 101 banks; fog and LightEnv values.
- Through `adv_forestTreehouse.prop`:
  - `Walk Boxes` → `.wbox`;
  - `44c71260290ab4ba` = crc64("**Scene - Dialog**") → `env_forestTreehouse.dlog`;
  - `4be134a61ef2a52d` = crc64("**Scene - Dialog Node**") = "cs_treeHouse".

## 4. Chores → animations → agents [DATA]

**Structure**
- `Chore.$extra.resources[]` holds `ChoreResource`; `Chore.$extra.agents[]` holds `ChoreAgent{mAgentName, mResources (indices), mAttachment, mAABinding, …}`.
- `ChoreResource.mhObject = {$handle, file, typeCrc}`. Type CRCs:

  | typeCrc | Type |
  |---|---|
  | `774cfa08ca715d06` | Animation |
  | `72b05ee52ab65857` | Chore |
  | `3be17704e64cebda` | LanguageRes |
  | `bc6b9f28cc33a947` | Procedural_LookAt |
  | `f9f4a9c47b852d14` | SoundEventSnapshotData |

- Timing: `mBlocks[{mStartTime, mEndTime, mbLoopingBlock, mScale}]`, `mPriority`, `mControlAnimation`.
- **Nested chores remap agents.** The resource's `mResourceProperties` key `d3f307f7bc0feea8` is a `Map<String,String>` from parent agent to nested agent (e.g. `{"Jesse":"MinecraftGM"}`). Without a map, the names pass through (inferred).

**Example chain:** `env_forestTreehouse_cs_treeHouse_1.chore` → agent `Jesse` → resource 29 → `skM1_minecraftGM_weightShiftForward_add.anm` → `Skeleton File` `skM1_jesse.skl`. The same `.anm` also plays on Axel and Olivia.

**Counts** (transitive walk)
- **Chores:** 283 in total, 131 of them roots (100 from the dlog, 32 from scene and prop chains). The existing 108-chore JSON export is not the slice set.
- **Chore animations:** **650 (anm, skeleton) pairs** over 447 `.anm`, 124 of which play on more than one skeleton.
- **Lipsync:** **190 pairs**, `<landbID>.anm` on the speaker. 202 of the 256 lines have both `.anm` and `.wav`.
- **Total:** ≈ 840 clips.

**Gaps**
- 22 plays on agents with no skeleton (rigid objects, camera shakes).
- Plays on agents that only exist at runtime (`default`, `obj_swordA`, …).
- 5 animation handles with no file name.

## 5. Mesh → skeleton binding [DATA]

- **All 199 meshes** across the 14 skeletons convert with `convertMeshS1(mesh, skeleton:)`, with 0 palette bones missing.
- 14 have no bone palette: the sheep mouth visemes, `skM1_jesse_hairHelmetVR` and `skM1_jesse_timArmorMeshes`. Where Telltale places them is open (probably at the agent root).
- Rigid meshes: 1,036 named, plus 12 handles whose files aren't in the install.

## 6. Preload package cross-check [DATA]

- `adv_forestTreehouse.scene.preloadpackagerts` is MSV5 `PreloadPackage::RuntimeDataScene`, laid out as `u32 block, u32 n, n × (u64 name crc, u64 type crc)`.
- It has 634 entries (269 d3dmesh, 155 d3dtx, 124 prop, 31 chore, 31 anm, 8 skl, …), and 630 resolve by name.
- One preload mesh, `skM1_jesse_hairHelmet.d3dmesh`, is not reachable through props, so the static walk has gaps.

## 7. Proposed driver (adopted in plan 2d)

**Layout:** a self-contained slice directory, `converted/s1/slices/<scene>/`:
- `manifest.json`;
- `scenes/<scene>.fscene`;
- `meshes/` (rigid);
- `rigs/<prop>.glb`: one per character prop, holding the skeleton and every `D3D Mesh List` mesh with one shared skin;
- `textures/`;
- `animations/<skl>/<anm>.glb`;
- `skeletons/`;
- `json/`.

**Why rigs:** per-mesh skinned GLBs would give a character 50 joint trees, and binding clips by name would drive only one of them.

**Manifest:** every asset with source name, kind, outputs, status (`converted | failed | unresolved`) and `via` provenance. Unresolved references are listed, never dropped.

**Lesson:** a full chore JSON export doesn't fit on the internal disk. The driver converts one file at a time and never mass-exports.

## 8. Open questions

- Prop key lookup precedence across multiple parents (unverified).
- Placement of rigid meshes inside skinned characters.
- Visibility of `timArmorMeshes`, which has no Visible key.
- Agents that only exist at runtime.
- Lua references (`ForestTreehouse.lua`): scan its string constants.
- Clips on non-skeletal agents.
- No flutter_scene equivalent for local-ambient lights or light groups.
- Point sampling lost in the flutter_scene cook.
- Unnamed keys: `d3f307f7bc0feea8`, the camera clip planes, `1a23907d9f49150b` (idle `AnimOrChore`), `9f868d716a522ff6`.

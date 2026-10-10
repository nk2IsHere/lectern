# SP2d-1 — Slice Driver (reference walk, rigs, per-skeleton clips, manifest) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `mcsm slice s1 adv_forestTreehouse.scene` produces a self-contained slice directory:
- every asset the scene transitively references, converted;
- one rig GLB per character, with all of its meshes on one shared skin;
- every (animation, skeleton) pair the scene's chores and voice lines need, as a clip;
- typed-JSON records;
- a `manifest.json` that lists every asset, every agent and every unresolved reference.

Plan 2d-2 builds the `.fscene` from this manifest.

**Architecture:**
- **`telltale`:**
  - `PropChain` resolves PropertySet keys through the parent-prop DAG;
  - `handleCrcs` collects every reference in a value tree.
- **`mcsm_convert`:**
  - `convertRigS1` (skeleton + mesh list → one skinned GLB);
  - `SliceWalk`, over a `SliceSource` interface, which computes the asset closure, the agent model, the animation bindings (chores with nested-agent remaps, and lipsync) and the unresolved list.
- **`tools/mcsm`:** a `slice` command that runs the walk over the VFS, converts the assets one file at a time (never mass-export), and writes the manifest.

**Tech Stack:** Dart 3.13; no new dependencies.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md` (D2, plan 2d, "slice driver and manifest"). Research: `research/2026-10-10/REPORT-slice-2d.md`. Formats: `docs/formats/narrative.md` (scene, prop, chore, LanguageDB), `docs/formats/visual.md`.

## Global Constraints

- `telltale` stays free of Flutter and FFI. `mcsm_convert` and `tools/mcsm` have no Flutter dependency.
- **Key and name CRCs:**
  - property keys are `crc64OfName(keyName)`;
  - parent props in `MetaPropertySet.parents` are `crc64OfName(fileName)`;
  - file handles resolve to names through the VFS name dictionary (`MapSymbolNames` of every file name). [LOCAL]
- **Prop lookup order:** the local PropertySet first, then each parent in list order, depth-first, skipping a prop that was already visited. This precedence isn't engine-verified (visual.md open item).
- **Keys used:**

  | Key | Type | Meaning |
  |---|---|---|
  | `Scene: Location Info` | `LocationInfo` | `{mAttachmentAgent, mAttachmentNode, mInitialLocalTransform{mRot xyzw, mTrans}}` |
  | `Scene: Start Visibility` | bool | |
  | `D3D Mesh` | `Handle<D3DMesh>` | rigid mesh |
  | `D3D Mesh List` | `DCArray<Handle<D3DMesh>>` | character meshes |
  | `Mesh <mesh stem> - Visible` | bool | default true when absent |
  | `Skeleton File` | `Handle<Skeleton>` | |

- **Chore binding:**
  - A `ChoreAgent{mAgentName, mResources}` plays `ChoreResource`s by index.
  - A resource's object is `mhObject` (`MetaHandleBase`); classify it by the resolved name's extension.
  - **Nested chores:** the resource's `mResourceProperties` key `d3f307f7bc0feea8` (`Map<String,String>`, parent agent → nested agent) renames agents. The nested agent `n` maps back to `remap(parent)`; an unmapped name passes through unchanged.
  - Embedded chores (`mbEmbedded`, `extra['embedded']`) recurse the same way.
  - **Voice lines:** a resource whose handle CRC is `crc64OfName('<id>.lang')`, for a LanguageDB line `id`, plays the lipsync clip `<id>.anm` (and voice `<id>.wav`) on that chore agent.
- **Output root:** `<out>/slices/<scene stem>/`. It is self-contained (copied into a Flutter assets folder later), with these subdirectories:

  | Path | Contents |
  |---|---|
  | `meshes/` | rigid GLBs |
  | `rigs/` | character GLBs |
  | `textures/` | PNG + JSON sidecar |
  | `skeletons/` | skeleton JSON |
  | `animations/<skeleton stem>/` | clip GLB + JSON sidecar |
  | `json/<ext>/` | typed-JSON records |
  | `manifest.json` | the manifest |

  File names go through `safeFileName`, and lookups compare names lowercased (exFAT is case-insensitive).
- **Validation:** every GLB passes `validateGltf` before it is written. A failure is recorded in the manifest with `status: failed` and the run continues.
- **Nothing is dropped silently.** A handle with no name, a chore agent that isn't in the scene, a character without a skeleton, or a skeleton-less agent playing an animation each becomes an `unresolved` entry carrying `ref`, `kind`, `from` and `reason`.

## Review Focus

1. **Nested-chore agent remap:** the nested agent `MinecraftGM` under `{"Jesse":"MinecraftGM"}` must bind to **Jesse's** skeleton, and an unmapped nested agent keeps its name. Test: `nested chore remaps agents to the parent's names` (Task 3).
2. **Prop lookup:** a scene-level override beats the prop default (`Mesh X - Visible` false in the scene, true in the prop), and parents are searched in list order. Tests: `local beats parents; parents in list order, depth-first` (Task 1), `scene override hides a mesh` (Task 3).
3. **Rig skin sharing:** every skinned mesh in a rig uses **one** skin over **one** joint tree. Meshes without a bone palette sit unskinned under the rig root, and none are dropped. Test: `rig: meshes share one skin; palette-less mesh unskinned` (Task 2).
4. **One animation on many skeletons:** an `.anm` played by Jesse and Olivia yields two clips, `animations/skM1_jesse/x.glb` and `animations/skM1_olivia/x.glb`. Test: `an animation on two characters binds to both skeletons` (Task 3).
5. **Unresolvable references:** unnamed handles, agents that only exist at runtime, and skeleton-less animation targets are listed with a reason, never dropped. Test: `unresolved references are listed with a reason` (Task 3).

---

## File Structure

```
packages/telltale/lib/src/props/prop_chain.dart        PropChain, PropValue
packages/telltale/lib/src/meta/handles.dart            handleCrcs(Object?)
packages/telltale/lib/telltale.dart                    + exports
packages/telltale/test/props/prop_chain_test.dart
packages/telltale/test/meta/handles_test.dart
packages/mcsm_convert/lib/src/mesh/mesh_convert.dart   split: addMeshS1 (shared by mesh + rig)
packages/mcsm_convert/lib/src/rig/rig_convert.dart     convertRigS1
packages/mcsm_convert/lib/src/slice/slice_walk.dart    SliceSource, SliceWalk, SliceGraph, SliceAgent, AnimBinding, Unresolved
packages/mcsm_convert/lib/mcsm_convert.dart            + exports
packages/mcsm_convert/test/rig_test.dart
packages/mcsm_convert/test/slice_walk_test.dart
tools/mcsm/lib/src/slice_job.dart                      VfsSliceSource; runSlice (convert + manifest)
tools/mcsm/lib/src/commands/slice_command.dart
tools/mcsm/lib/mcsm_tool.dart                          + register command
tools/mcsm/test/slice_command_test.dart
tools/mcsm/test/support/asset_bytes.dart               + sceneBytes, propBytes
docs/reports/2026-10-10-sp2d1-slice-run.md
```

---

### Task 1: `PropChain` and `handleCrcs` (telltale)

**Files:** create `lib/src/props/prop_chain.dart`, `lib/src/meta/handles.dart` and their tests; export both.

**Interfaces:**
- Produces:

```dart
class PropValue {
  const PropValue(this.value, this.typeName, this.definedIn);
  final Object? value; final String typeName;
  final int? definedIn;                       // crc of the .prop that defined it; null = the local set
}
class PropChain {
  PropChain(this.load);                       // load(parentCrc) → that .prop's PropertySet, or null if missing
  final MetaPropertySet? Function(int crc) load;
  PropValue? lookup(MetaPropertySet local, String key);   // by crc64OfName(key)
  PropValue? lookupCrc(MetaPropertySet local, int keyCrc);
  List<int> parentsInOrder(MetaPropertySet local);        // every reachable parent crc, lookup order, unique
}
Set<int> handleCrcs(Object? value);           // non-zero MetaHandle/MetaHandleBase crcs + PropertySet parents, recursively
```

- [ ] **Step 1: Failing tests.** `test/props/prop_chain_test.dart`:

```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

MetaPropertySet ps(List<String> parents, Map<String, (String, Object?)> keys) => MetaPropertySet(
      2, 0x100, [for (final p in parents) crc64OfName(p)],
      [for (final e in keys.entries) MetaPropGroup(e.value.$1, [(crc64OfName(e.key), e.value.$2)])],
    );

void main() {
  final props = {
    'a.prop': ps(['c.prop'], {'K': ('int', 1)}),
    'b.prop': ps([], {'K': ('int', 2), 'Only B': ('bool', true)}),
    'c.prop': ps([], {'K': ('int', 3), 'Deep': ('int', 9)}),
  };
  final chain = PropChain((crc) => props.entries
      .where((e) => crc64OfName(e.key) == crc).map((e) => e.value).firstOrNull);

  test('local beats parents; parents in list order, depth-first', () {
    final local = ps(['a.prop', 'b.prop'], {});
    expect(chain.lookup(local, 'K')!.value, 1);                 // a before b
    expect(chain.lookup(local, 'K')!.definedIn, crc64OfName('a.prop'));
    expect(chain.lookup(local, 'Deep')!.value, 9);              // a → c before b
    expect(chain.lookup(local, 'Only B')!.value, true);
    expect(chain.lookup(ps(['a.prop'], {'K': ('int', 7)}), 'K')!.definedIn, isNull);
    expect(chain.lookup(local, 'Missing'), isNull);
    expect(chain.parentsInOrder(local), [for (final p in ['a.prop', 'c.prop', 'b.prop']) crc64OfName(p)]);
  });

  test('cycles and missing parents are safe', () {
    final cyc = {'x.prop': ps(['y.prop'], {}), 'y.prop': ps(['x.prop', 'gone.prop'], {'Y': ('int', 4)})};
    final c = PropChain((crc) => cyc.entries.where((e) => crc64OfName(e.key) == crc).map((e) => e.value).firstOrNull);
    expect(c.lookup(ps(['x.prop'], {}), 'Y')!.value, 4);
    expect(c.lookup(ps(['x.prop'], {}), 'Nope'), isNull);
  });
}
```

  `test/meta/handles_test.dart`:

```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('handleCrcs walks objects, lists, maps, property sets; skips 0', () {
    final v = MetaObject('X', fields: {
      'a': const MetaHandle(11),
      'b': [const MetaHandleBase(12, 99), const MetaHandle(0)],
      'm': MetaMap([(const MetaSymbol(5), MetaObject('Y', fields: {'h': const MetaHandle(13)}))]),
      'p': MetaPropertySet(2, 0, [14], [MetaPropGroup('Handle<Chore>', [(1, const MetaHandle(15))])]),
    }, extra: {'e': const MetaHandle(16)});
    expect(handleCrcs(v), {11, 12, 13, 14, 15, 16});
  });
}
```

- [ ] **Step 2: Run, expect FAIL.** `cd packages/telltale && dart test test/props test/meta/handles_test.dart`. Expected: compile errors (`PropChain`, `handleCrcs` undefined).
- [ ] **Step 3: Implement.**
  - **`PropChain.lookupCrc`:** search the local `groups` for the key first. Then walk `parentsInOrder(local)`; for each, `load(crc)` and search its own groups only.
  - **`parentsInOrder`:** depth-first, in list order (a parent, then its parents, then the next parent), with a visited set.
  - **`handleCrcs`:** recurse through `MetaObject.fields` and `.extra`, `List`, `MetaMap.entries` (keys and values), `MetaPropertySet` (`parents` + group entry values + `embedded`), `MetaHandle.crc` and `MetaHandleBase.crc`; skip 0.
  - Export both from `lib/telltale.dart`.
- [ ] **Step 4: Run, expect PASS.** Same command.
- [ ] **Step 5: Commit.** `git commit -m "Add PropChain (prop DAG lookup) and handleCrcs"`

### Task 2: `convertRigS1` (one character, one skin)

**Files:**
- Modify `packages/mcsm_convert/lib/src/mesh/mesh_convert.dart`: extract `addMeshS1`, and keep `convertMeshS1` behaviour identical (all mesh tests stay green).
- Create `lib/src/rig/rig_convert.dart` and `test/rig_test.dart`; export it.

**Interfaces:**
- Produces:

```dart
/// Adds [mesh]'s primitives, materials and textures to [b]; returns the glTF mesh index (null for an empty mesh).
/// With [skeleton] + [jointNodes] + a non-empty bone palette, writes JOINTS_0/WEIGHTS_0 against those joints.
int? addMeshS1(GltfBuilder b, MeshS1 mesh, {SkeletonInfo? skeleton, TextureBinding? Function(int)? textures, SymbolNames? names});
class RigMesh { const RigMesh(this.name, this.mesh, {this.visible = true}); final String name; final MeshS1 mesh; final bool visible; }
Uint8List convertRigS1(SkeletonInfo skeleton, List<RigMesh> meshes, {required String name, TextureBinding? Function(int)? textures, SymbolNames? names});
```

  **Rig layout:**
  - a root node `name` with children = the joint root plus one node per mesh;
  - mesh nodes are named after the mesh stem;
  - skinned meshes (bone palette present) use `skin: 0`;
  - palette-less meshes have no skin;
  - each mesh node's `extras` is `{'visible': visible}`;
  - **one** skin (`joints` = all joint nodes, one inverse-bind matrix accessor);
  - the scene is `[root]`.

  Material de-duplication across meshes isn't required.
- [ ] **Step 1: Failing test** `test/rig_test.dart`. Use `meshFile` and `skeletonFile` from `support/meta_fixtures.dart`:
  - two skinned meshes on palettes over joints `a` and `b`;
  - one palette-less mesh (`palettes: []`, `blend: null`), `visible: false`.

  Assert:
  - `validateGltf` is empty;
  - `skins.length == 1`;
  - the skin's `joints.length == 3` (root, a, b);
  - the node names include `body`, `arm` and `hat`;
  - exactly 2 mesh nodes carry `skin`, and `hat` has none and has `extras.visible == false`;
  - `jointsOf` on the first mesh reads joint indices of the shared skin.

  Name it `rig: meshes share one skin; palette-less mesh unskinned`.
- [ ] **Step 2: Run, expect FAIL** (compile: `convertRigS1` undefined).
- [ ] **Step 3: Implement.**
  - Move the per-mesh body of `convertMeshS1` (attributes, the skin data arrays, materials, primitives) into `addMeshS1`.
  - `convertMeshS1` becomes: builder → skeleton nodes + skin (if skinned) → `addMeshS1` → node → scene, keeping its node order and output identical (the existing tests pin this).
  - `convertRigS1` builds the joints once (`addSkeletonNodes`) plus one skin, then calls `addMeshS1` per mesh, and validates. The inverse-bind code is shared: extract `_addSkin(b, skeleton, jointNodes)`.
- [ ] **Step 4: Run, expect PASS.** `cd packages/mcsm_convert && dart test -x gamedata`.
- [ ] **Step 5: Commit.** `git commit -m "Add convertRigS1: a character's meshes on one shared skin"`

### Task 3: `SliceWalk` (closure, agents, bindings, unresolved)

**Files:** create `packages/mcsm_convert/lib/src/slice/slice_walk.dart` and `test/slice_walk_test.dart`; export them.

**Interfaces:**
- Consumes: `PropChain`, `handleCrcs` (Task 1).
- Produces:

```dart
abstract interface class SliceSource {
  Object? root(String name);                 // parsed MetaFile root, or null if the file is missing
  String? nameOf(int crc);                   // file-name dictionary
}
enum AgentKind { character, mesh, light, camera, scene, other }
class SliceAgent {
  final String name; final AgentKind kind;
  final String? attachAgent; final int attachNode;        // attachNode == crc64OfName(attachAgent) → root
  final List<double> rotation, translation;               // Telltale frame (right-handed), xyzw / xyz
  final bool startVisible;
  final List<(String mesh, bool visible)> meshes;         // D3D Mesh + D3D Mesh List, resolved names
  final String? skeleton;                                  // Skeleton File
  final String? meshListProp;                              // the .prop that defined D3D Mesh List (rig name)
  final List<String> props;                                // parentsInOrder, resolved names
}
class AnimBinding { final String animation, skeleton, agent, via; }   // via: "chore:<name>#<res>@<agent>" / "lipsync:<id>@<agent>"
class Unresolved { final String ref, kind, from, reason; }
class SliceGraph {
  final String scene; final List<SliceAgent> agents;
  final Map<String, Set<String>> files;      // extension → names in the closure (scene, prop, chore, dlog, landb, wbox, d3dmesh, d3dtx, skl, anm, …)
  final List<AnimBinding> animations; final List<Unresolved> unresolved;
}
class SliceWalk {
  SliceWalk(this.source, {this.language = 'english'});
  SliceGraph walk(String sceneName);
}
```

  **Walk algorithm:**
  1. **Closure, BFS from the scene file.** For each file, if its extension is in `{scene, prop, chore, dlog, landb, d3dmesh}`, parse it (`source.root`) and enqueue every `handleCrcs` name; resolve each CRC with `nameOf`, else add `Unresolved(hex, 'handle', from, 'name not in install')`. Add the dlog's landb by convention: `<dlog stem lowercased>_<language>.landb`, if present.
  2. **Agents:** from `scene.extra['agents']`, with a `PropChain` over `source.root(name)` for `.prop` files. Kind:
     - `scene` if the name equals the scene file name;
     - `character` if there's a skeleton and a non-empty mesh list;
     - `mesh` if there are meshes;
     - `light` / `camera` if the parents include `module_light.prop` / `module_camera.prop`;
     - else `other`.
     Unnamed CRCs are classified only after the closure is complete. A CRC equal to `crc64OfName('<id>.lang')` for a line of a loaded landb is a voice line, not an unresolved reference.
  3. **Chore roots:** every chore referenced by at least one non-`.chore` file (track each file's referrers). Process each with the identity remap.
     - For each `ChoreAgent`: name = `remap(mAgentName)`. For each resource index:
       - `.anm` → binding;
       - `.chore` → recurse with the derived remap;
       - a CRC matching `crc64OfName('<id>.lang')` for a landb line → lipsync binding `<id>.anm` (if it's in the install).
     - Embedded chores recurse too.
     - Guard against revisiting a (chore, remap) pair.
  4. **Binding:**
     - agent → `SliceAgent` by name, case-insensitive;
     - not found → `Unresolved(agent, 'agent', via, 'not in scene (runtime-only)')`;
     - no skeleton → `Unresolved(anm, 'animation', via, 'agent has no skeleton')`.
  5. Sort and de-duplicate bindings by (animation, skeleton), keeping all `via`s in the manifest; the graph may hold duplicates.

- [ ] **Step 1: Failing tests** `test/slice_walk_test.dart`, with an in-memory `SliceSource` (`Map<String, Object?> files`; `nameOf` over the map keys plus extra names). Builders:
  - `agent(name, props, {parents})` → `MetaObject('Scene::AgentInfo', fields: {'mAgentName': name, 'mAgentSceneProps': ps})`;
  - `scene(agents)` → `MetaObject('Scene', fields: {'mName': 'a.scene'}, extra: {'agents': …})`;
  - `chore(agents: [(name, [resIdx])], resources: [(fileName, {remap})])` → `MetaObject('Chore', extra: {'resources': [MetaObject('ChoreResource', fields: {'mhObject': MetaHandleBase(crc64OfName(file), 1), 'mbEmbedded': false, 'mResourceProperties': ps with key 0xd3f307f7bc0feea8 → MetaMap([(parent, nested)…])})], 'agents': [MetaObject('ChoreAgent', fields: {'mAgentName': n, 'mResources': idx})]})`;
  - `dlog(chores)` → `MetaObject('Dlg', fields: {'x': [MetaHandle(crc64OfName(c)) …]})`;
  - `landb(ids)` → `MetaObject('LanguageDB', fields: {'mLanguageResources': MetaMap([(id, MetaObject('LanguageRes', fields: {'mID': id}))…])})`.

  The tests:
  - **`character agent: skeleton, meshes, scene override hides a mesh, attachment`:**
    - `Jesse` with parents `[skM1_jesse.prop]`, where the prop sets `Skeleton File` = `skM1_jesse.skl`, `D3D Mesh List` = [`skM1_jesse_torso.d3dmesh`, `skM1_jesse_hat.d3dmesh`] and `Mesh skM1_jesse_hat - Visible` = true;
    - the scene sets `Mesh skM1_jesse_hat - Visible` = false and a `Scene: Location Info` attached to `group` (root node).

    Expect:
    - kind `character`;
    - skeleton `skM1_jesse.skl`;
    - meshes `[(torso, true), (hat, false)]`;
    - `meshListProp == 'skM1_jesse.prop'`;
    - `attachAgent == 'group'`;
    - the translation from `mInitialLocalTransform`.
  - **`nested chore remaps agents to the parent's names`:** the dlog references `root.chore`, where agent `Jesse` plays res 0 `wave.anm` and res 1 `nested.chore` with remap `{"Jesse":"GM"}`. `nested.chore`'s agent `GM` plays `jump.anm`, and its agent `Olivia` (unmapped) plays `nod.anm`. Expect these bindings:
    - `(wave.anm, skM1_jesse.skl, Jesse)`;
    - `(jump.anm, skM1_jesse.skl, Jesse)`;
    - `(nod.anm, skM1_olivia.skl, Olivia)`.
  - **`an animation on two characters binds to both skeletons`:** `wave.anm` on Jesse and on Olivia gives two bindings with different skeletons.
  - **`voice lines bind lipsync clips to the speaking agent`:** the landb has line 42 and `42.anm` exists; a chore resource with handle `crc64OfName('42.lang')` on agent `Olivia` gives `(42.anm, skM1_olivia.skl, Olivia)` with `via` starting `lipsync:42`.
  - **`unresolved references are listed with a reason`:**
    - a prop handle CRC with no name → `kind: handle`;
    - chore agent `ghost` → `kind: agent, reason contains 'runtime'`;
    - `obj_sword` (a mesh agent, no skeleton) playing `swing.anm` → `kind: animation, reason contains 'no skeleton'`.
  - **`closure: meshes pull their textures; files grouped by extension`:** a mesh root object with `mTextures: [[MetaObject('T', fields: {'mName': MetaHandle(crc64OfName('t.d3dtx'))})]]` puts `t.d3dtx` in `files['d3dtx']`.
- [ ] **Step 2: Run, expect FAIL** (compile).
- [ ] **Step 3: Implement** `slice_walk.dart` per the algorithm above. Read `LocationInfo` fields by name. A missing `Scene: Location Info` means the origin, identity rotation and no attachment.
- [ ] **Step 4: Run, expect PASS.** `cd packages/mcsm_convert && dart test -x gamedata`.
- [ ] **Step 5: Commit.** `git commit -m "Add SliceWalk: asset closure, agents, chore/lipsync bindings, unresolved list"`

### Task 4: `mcsm slice` (convert + manifest)

**Files:** create `tools/mcsm/lib/src/slice_job.dart`, `lib/src/commands/slice_command.dart`, `test/slice_command_test.dart`; modify `lib/mcsm_tool.dart` (register) and `test/support/asset_bytes.dart` (add `sceneBytes(agents)` and `propBytes(parents, keys)`: `Scene` serialises `mbHidden`, `mName`, `mReferencedScenes`, plus the agents tail; `Scene::AgentInfo` serialises `mAgentName`, `mAgentSceneProps`).

**Interfaces:**
- Consumes: `SliceWalk`, `convertRigS1`, `convertMeshS1`, `convertTexture`, `convertAnimationS1`, `SkeletonInfo`, `metaFileToJson`.
- Produces: `mcsm slice <install> <scene> [--out DIR] [--language english]`. It writes the layout in Global Constraints and prints `<n> converted, <f> failed, <u> unresolved -> <dir>`. The exit code is 0 when nothing failed; unresolved references don't fail the run.

  **`manifest.json`:**
  - `{slice, season, scene, converter: '2d1', agents: [...], assets: [...], unresolved: [...]}`;
  - `agents`: the `SliceAgent` fields, plus `rig` (`rigs/<meshListProp stem>.glb`) or `meshes` (`meshes/<stem>.glb`) output paths;
  - `assets`: `{source, kind, outputs: [...], status: 'converted' | 'failed', error?, skeleton?, via: [...]}`.

  **Conversions:**
  - **Rigs:** one per distinct `meshListProp` among character agents. Visibility comes from the prop's own defaults: compute it with the prop as the local set, not the scene override, since overrides are per agent and go into the manifest.
  - **Rigid meshes:** every `.d3dmesh` in the closure that isn't only used by rigs.
  - **Textures:** every `.d3dtx`.
  - **Skeletons:** every `.skl` (JSON as in `convert`).
  - **Clips:** every distinct (anm, skeleton) binding → `animations/<skl stem>/<anm stem>.glb` + `.json`.
  - **JSON records:** `json/<ext>/<name>.json` for scene, prop, chore, dlog, landb and wbox (`metaFileToJson`).

  Each file is parsed, converted, written and released before the next.
- [ ] **Step 1: Failing test** `test/slice_command_test.dart`: a fake install whose archive holds:
  - `a.scene`: agents `a.scene` (scene agent), `Hero` (parents `[hero.prop]`) and `Box` (parents `[box.prop]`);
  - `hero.prop`: `Skeleton File` rig.skl and `D3D Mesh List` [`tri.d3dmesh`];
  - `box.prop`: `D3D Mesh` `tri.d3dmesh`;
  - `rig.skl` (`skeletonBytes`), `tri.d3dmesh` (`triangleMeshBytes('red.d3dtx')`) and `red.d3dtx`.

  `slice <game> a.scene --out <o>` must exit 0, and:
  - `slices/a/rigs/hero.glb` validates and has 1 skin;
  - `slices/a/meshes/tri.glb` and `slices/a/textures/red.png` exist;
  - the manifest's `agents` include `Hero` (kind `character`, rig `rigs/hero.glb`) and `Box` (kind `mesh`);
  - `json/scene/a.scene.json` exists.
- [ ] **Step 2: Run, expect FAIL** (unknown command).
- [ ] **Step 3: Implement** `VfsSliceSource`:
  - `root(name)` = `MetaFile.parse(vfs.resolve(name).open(), reg).root`, cached per name for `.prop` only (props are re-read often);
  - `nameOf` = `MapSymbolNames` of every winner's name.

  Then `runSlice` and the command, modelled on `convert`. Validate every GLB before writing it.
- [ ] **Step 4: Run, expect PASS.** `cd tools/mcsm && dart test`.
- [ ] **Step 5: Commit.** `git commit -m "Add mcsm slice: convert a scene's closure with rigs, clips and a manifest"`

### Task 5: Treehouse run, cross-check, report

- [ ] **Step 1: Run.** `$SCRATCH/mcsm slice s1 adv_forestTreehouse.scene --out /Volumes/external/mcsm-data/converted/s1` (AOT build). Record the counts by kind, the time and the size.
- [ ] **Step 2: Validate.** `research/2026-10-10/gltfval/validate-all.sh /Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse 10`. Expected: 0 errors, 0 warnings.
- [ ] **Step 3: Cross-check** against the research numbers (`REPORT-slice-2d.md` §3–5): 287 agents, 45 characters on 14 skeletons, ≈ 650 chore pairs plus ≈ 190 lipsync pairs, and the unresolved categories. Also check against the engine preload list, using `research/2026-10-10/slice/preload.py` to list preload names, then diffing them against the manifest's sources. Explain every preload entry missing from the closure.
- [ ] **Step 4: Report.** Write `docs/reports/2026-10-10-sp2d1-slice-run.md`; update `narrative.md` with anything new; add `docs/memory/status-sp2d1.md` and its `CLAUDE.md` index line. Commit: `git commit -m "Record treehouse slice run"`.

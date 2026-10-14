# Engine misc API (2026-10-14)

I bound 22 of the 23 functions in a new `bindEngineMiscApi`. AgentSetName is left unbound (open item 1). All tests in the two packages I touched pass: mcsm_chore 249/249 and mcsm_game 306/306, including 4 new chore tests and 11 new game tests.

The patch is `/Volumes/external/mcsm-data/research/2026-10-14/misc/misc.patch`, built against f93b076. The worktree has been removed.
- **Apply conflict:** the patch no longer applies cleanly to the current HEAD (a88c3b3). That commit added `bindCombatApi` / `import 'api/combat.dart'` on the same lines of `session.dart` where my one import and one registration call go. `scenes.dart` applies cleanly; resolve by keeping both lines. None of my names are bound in a88c3b3.
- **exFAT file modes:** the drive made every file look like a mode change, so I generated the diff with `-c core.fileMode=false` and set the new files to mode 100644.

**Files:**
- `packages/mcsm_game/lib/src/api/engine_misc.dart` (new): all the bindings.
- `test/api_engine_misc_test.dart` (new), using `session_fixture.dart`.
- `session.dart`: one import and one `bindEngineMiscApi(this)` call.
- `scenes.dart`: a new `SceneManager.deleteNow(scene, info)`.
- `packages/mcsm_chore/lib/src/model.dart`: `ChoreData.length` is no longer final; added `computedLength`, `setLength`, `findAgent`, `resourceNamed`, `ResourceData.valueMaxTimes` and `ResourceData.addSample`.
- `packages/mcsm_chore/test/chore_edit_test.dart` (new).

**How I found the addresses:** each registration stub at 0xc1xxxx pushes the name string, then the function. The address after each name below is that function, not an inference. The script is `/Volumes/external/mcsm-data/research/2026-10-14/misc/tools/reg.py`.

**Per function (addresses are [EXE] unless tagged):**
- **RandomFloat** 0x74e900: returns lo + (hi − lo) · u32 · 2⁻³² as a float32. The u32 is read unsigned. It uses the engine RNG `[0xdd58e8]`, i.e. `s.rng`, the same state as RandomSeed and math.random. A test checks the shared sequence.
- **RandomInt** 0x74fec0: both arguments truncated with `_ftol2`, swapped if a > b, result lo + u32 mod (hi − lo + 1) using unsigned division.
- **TextSet / TextSetScale / TextSetWidth / TextSetHorizAlign / TextSetVertAlign** (0x730170 / 0x730bc0 / 0x730cb0 / 0x730da0 / 0x730ec0):
  - Each writes a key on the agent's props X with `SetKeyValue<T>(…, create = 1)` (0x40ba70, 0x4097b0, 0x733010). That is `PropSet.setLocal`, so the value lands in R.
  - Keys: "Text String" (a string or number, else ""), "Text Scale" and "Text Width" (float), "Text Alignment Horizontal" / "Text Alignment Vertical" (enum values: truncated, 1–3 kept, anything else 0).
- **RenderSetFeatureEnabled** 0x72d0d0:
  - The name is matched by Symbol against the 11-entry feature table (0x46d32e–0x46d44a): normalmap, shadows, shadowshq, dof, glow, motionblur, brush, lowresalpha, lineardepth, shadowlineardepth, particlelineardepth.
  - An unknown name only sets the ScriptError channel.
  - The setting is recorded in `renderFeatures(session)`; nothing reads it yet. Ep101 only calls it on iOS.
- **RenderGetQualityLevels** 0x72cf90: returns {1..n}. n is 9 when render-cap bit 6 of `[0xdd9060]` is set, else 6. The bit requires shader model 3 vertex and pixel shaders and at least 4 render targets (0x47e3ce–0x47e3f1). We return 9 [INFERRED for desktop GPUs].
- **RenderGetDeviceResolution** 0x72d340: the device size `[0xdd3d60]` as an {x, y} table (0x511bc0). We return the window size, which is also the render area in our model. It is not reached on PC.
- **DeviceToViewport** 0x74f5a0:
  - Formula: trunc(window size · v) (0x654b10), minus the render-area offset (device − screen)/2 (0x489820), divided by the render-area size (0x4897b0), with z = 0. It returns nil without a window.
  - All three sizes are the same in our model, so the visible effect is pixel quantisation.
- **MeshGetDiffuseTexture** 0x72b010:
  - Returns `mTextures[0][triangleSet0.mTxIndex[0]]`: the triangle-set array is at mesh+0xc8 (stride 0x150, index at +4), the textures at mesh+0xd8 (stride 0x40). The same layout is used at 0x73a13c (ShaderSetToonOutlineColor).
  - It returns nil for a missing mesh or a negative index.
  - Our version reads the slice glb: material `<mesh>#0`, its baseColorTexture image, then that image's sidecar `name`.
- **SceneDeleteAgent** 0x73b3f0:
  - The name comes from `lua_tolstring`. MenuAudioBank passes an agent table, which becomes "" and matches nothing in the shipped game; we do the same.
  - It finds the AgentInfo by Symbol (0x498990), destroys the agent and removes the info immediately. These are the same steps as the deferred-delete flush at 0x49a041–0x49a082.
- **PropertyGetKeyPropertySet** 0x74af70 → 0x42a9c0:
  - Takes the first parent that has the key. If that parent's own parents also have it, it recurses into them; otherwise it returns that parent.
  - The set itself is returned only when no parent has the key; nil when nothing has it.
- **ContainerRemoveElement** 0x6f93d0:
  - With exactly 3 arguments, the 3rd is a property set and gets flag 0x100 unless it has 0x200.
  - A string argument on a Map is an exact key search; a miss removes nothing. Otherwise the argument is truncated to an index.
  - Removal per container type (vtable +0x48):
    - DCArray (0x40b520): any index ≥ size−1 drops the last element; a negative index is UB, treated as element 0.
    - List (0x7644d0): a negative index erases the first element; an index ≥ size is UB, treated as a no-op.
    - Set and Map (0x5d70c0, 0xa00010): out-of-range indexes do nothing.
- **ChoreSetLength** 0x76c9f0 → Chore::SetLength 0x6ebb00:
  - Returns true when the chore loaded.
  - len > 0 sets the length; −2 sets the computed length; anything else sets max(old, computed).
  - Computed length (0x6eba10) = the latest of, over enabled resources, the last block's end time and each control value's max time. Max time is the last sample time (vtable slot 3: 0x5bcf30, 0x5bee80); it is 0 for a SkeletonPoseValue (0xa05cd0).
- **ChoreRemoveAgent** 0x76db90: FindAgent by Symbol (0x6eb6c0), then RemoveAgent (0x6ec300). The agent's resources stay in the chore. Returns true when an agent was removed.
- **ChoreAddAttachmentKey** 0x76f230:
  - Arguments: (chore, agent, time, attachTo, node [, tangent [, transient [, pos, quat]]]).
  - It needs the resource named after the agent (0x6f4b60 → 0x6eb8b0; confirmed against slice data); with none it does nothing.
  - It finds the "Scene: Location Info" value (0x568c80) or creates it with flags 0x5480000, or 0x5500000 when transient.
  - Tangent comes from 0x515310 (0–3 → 1–4, anything else 0, which AddSample turns into 2); the default is 1.
  - Transform: pos/quat when given; otherwise the live agent's world transform, or identity if the agent isn't live. With an attach agent, the transform is made relative to it (conj(q)·(p − pp)), or identity if the attach agent isn't found. With no attach agent the node is the root.
  - AddSample (0x769fb0) appends and sorts. Returns nothing.
- **GetSessionEventLogName** 0x776630 → 0x4fb4f0: returns name .. "_" .. session id in base 10. The session id is `_time64` at engine init (0x407ec3–0x407ee0); we take `s.time()` when the first Lua state is created.
- **ForceEventLogFlushPage** 0x776250: flushes a log page to disk; a no-op for us.
- **ProcessLogsForUpload** 0x775a00 → 0x57b940: returns false [INFERRED: our port has no upload service, so the check at 0x57b951 fails].
- **AgentRemovePropertyKeyValues** 0x784420:
  - The arguments are (agent, setA [, setB]); setB is the 3rd argument only when there are exactly 3, otherwise setB = setA.
  - Every key of setB (including inherited ones) that setA has is removed from the agent's runtime props R. RemoveKey 0x42c200 follows X's write target, so scene and class values show again.
  - Notable: LightComposerCharacter passes 4 arguments, so its "Light Color" / "Light Intensity" arguments are ignored and *every* module_light.prop key is restored.

**Open items:**
1. **AgentSetName** 0x77e9b0 is unbound. It is traced: a scene agent goes to Scene::SetName (0x49ad70); any other agent goes to Scene::RenameAgent (0x499650). That re-keys the AgentInfo, renames the runtime props resource through the object cache (0x455fb0), and calls Agent::SetNameInternal (0x4eedb0). Our model keys props, scene indexes, key callbacks and slice entries by name, so doing this properly needs a cross-package rename. Only the light-composer tool calls it.
2. ChoreAddAttachmentKey uses the attach agent's root world transform. The exe uses the attach node's (bone's) world transform when a node is given (0x6d8de0); bone world poses aren't available to mcsm_game.
3. ChoreRemoveAgent and ChoreAddAttachmentKey only matter in BlockBuilding's tool export, which also needs the still-unbound CreateResource, ChoreAddAgent and ChoreAddPropertyKey.
4. MeshGetDiffuseTexture returns nil when the slice didn't convert the diffuse texture (the glb then has no baseColorTexture). The converter should keep the slot-0 texture name in the material extras.
5. Edge behaviour on equal times differs: we keep insertion order, while the exe uses insertion sort below 33 samples and std::sort above.
6. These facts are not yet in `docs/formats/engine-api.md`. I didn't edit it because of the minimal-edit rule; the notable ones are AgentRemovePropertyKeyValues' argument rule, SceneDeleteAgent with a table being a no-op, the quality level count, and the session log name.

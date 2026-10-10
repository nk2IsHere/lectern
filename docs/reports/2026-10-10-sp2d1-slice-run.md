# SP2d-1: treehouse slice run (2026-10-10)

`mcsm slice s1 adv_forestTreehouse.scene --out /Volumes/external/mcsm-data/converted/s1` (AOT build) walks everything the treehouse scene references. It converts the closure one file at a time into `converted/s1/slices/adv_forestTreehouse/` (530 MB, off-repo; game-derived) and writes `manifest.json`.

**Result:** 2,506 converted, 0 failed, 52 unresolved, in 14.4 s.

| Asset kind | Count | Output |
|---|---:|---|
| Texture | 295 | `textures/*.png` + `.json` |
| Rigid mesh | 857 | `meshes/*.glb` |
| Rig (one per character prop; one shared skin) | 14 | `rigs/*.glb` |
| Skeleton | 14 | `skeletons/*.json` (now with `animTranslationScale`) |
| Clip, per (animation, skeleton) | 840 | `animations/<skl>/*.glb` + `.json` |
| Typed-JSON record (scene, props, chores, dlog, landb, wbox) | 486 | `json/<ext>/*.json` |

**Clips by skeleton:**

| Skeleton | Clips |
|---|---:|
| Jesse | 268 |
| Olivia | 212 |
| Axel | 172 |
| Reuben | 131 |
| Sheep | 23 |
| Dragon head | 16 |
| Dragon wings | 15 |
| Chests | 3 |

The 840 clips are 650 chore pairs plus 190 lipsync pairs, matching the research estimate of ≈ 840.

## Validation

- Every GLB passes our validator before it's written.
- **Khronos, uncapped, over all 1,711 slice GLBs: 0 errors, 0 warnings.** The infos are `NODE_EMPTY` (leaf joints), `URI_GLB`, `UNUSED_OBJECT`, 3 `UNUSED_MESH_TANGENT` and 1 `ACCESSOR_INDEX_TRIANGLE_DEGENERATE`.

## Cross-checks

- **Against the research spike** (`research/2026-10-10/REPORT-slice-2d.md`): 287 agents (113 mesh, 45 character, 40 light, 28 camera, 1 scene, 60 other); 14 skeletons, all rigged; 840 clips; the 22 skeleton-less animation plays and the 6 runtime-only agents. All match.
- **Against the engine's own preload list** (`adv_forestTreehouse.scene.preloadpackagerts`, 630 named entries): **625 are in our closure.** The 5 missing are:
  - `skM1_jesse_hairHelmet.d3dmesh`, unreachable through props (a gap the spike predicted);
  - `tile_cloudsA.d3dtx`, from the cloud props whose meshes are missing from the install;
  - `color_2f2e30.d3dtx`, `skM1_magnusArmored.d3dtx` and `minecraftGM_headGesture_tiltLeft_add.anm`, probably referenced from Lua, style guides or material overrides, none of which the walk reads yet.

## Unresolved (52; every one listed in the manifest)

- **22 animation plays on agents without a skeleton:**
  - `obj_swordWooden` ×9, `cam_cutsceneChore` ×4, `obj_standArmor` ×3, `cam_cutsceneChoreSpin` ×2;
  - `obj_circuitRedstone`, `obj_redstonePile`, `obj_flintSteel` and `obj_shears`, once each.

  These need a node-animation path (rigid-object and camera clips).
- **6 chore agents that only exist at runtime:** `default`, `obj_swordA`, `obj_firework`, `obj_swordStone`, `obj_steelA`, `obj_wingsDragon_reubenSpine1`.
- **24 handles with no name in the install:**
  - 11 meshes in `obj_cloudsForestStage.prop`;
  - 4 in the landb;
  - lens props;
  - sheep idle-montage animations;
  - a few others.

**References** (not files, kept for the audio plan): 127 `SoundEventData` (FMOD events) and 1 `SoundEventSnapshotData`.

## Fixed during the run (executor rulings)

1. **Rigs for single-mesh skinned props.** The dragon head and wings and both chests set `D3D Mesh` plus `Skeleton File`, so they got no rig and their 34 clips had nothing to drive. Rigs now key on the prop that sets the meshes (`meshProp`), else on the agent.
2. **Non-file resources.** Of the first run's 238 "unresolved", 186 were `SoundEventData`, `Procedural_LookAt`, `SoundEventSnapshotData` and embedded chores. `handleRefs` keeps each `HandleBase` type CRC; such references go to `manifest.references`, and embedded chores are skipped.
3. **Rig node layout.** Khronos warned `NODE_SKINNED_MESH_NON_ROOT` 166 times. Rigs are now multi-root: the joint root plus one root per mesh node, with the scene named after the rig. Our validator gained the check.
4. **Sprites are followed.** `ParticleSprite` parses losslessly (101/101). Particles (95/102 fail) and light probes (73/73 fail) still need codecs, so particle textures are found only through sprites.

## Not covered (later plans)

- The `.fscene` document (plan 2d-2 reads this manifest).
- Node-animation clips for rigid objects and cameras.
- Lua and style-guide references.
- Particle and probe codecs.
- Audio (voice `.wav` × 199 and banks are listed in `files`, not converted).

## Final review fixes (re-run)

The fresh review found that the walk silently dropped animation bindings in three patterns common in real data. The first run's "matches research" check was circular, because the research shared these blind spots. All three are fixed and pinned by unit tests plus a gamedata walk test, `slice_gamedata_test`:

- **Embedded chores held by no agent** (40 of 58). These are now walked, and siblings that play each other by name CRC run with the referencing remap. Example: `cs_punchIt_2`'s whole content.
- **Voice lines that reuse another line's recording** (22 of 256 have explicit `LanguageRes` handles). Lipsync now follows those handles.
- **Animations owned by props:** walk, idle and face `AnimOrChore` keys, plus prop chores that address their agent as `default`.

The completeness rule is now enforced: an animation in the closure that nobody plays is listed as `no player found`, and unresolved entries keep their source.

**Re-run:**
- 2,545 converted, 0 failed, 84 unresolved, in 14.4 s, 544 MB;
- **879 clips** (was 840): Jesse 287, Olivia 218, Axel 175, Reuben 134, sheep 24, dragon head 16, dragon wings 15, squid 3, chests 3, creeper 2, chicken 1, clouds 1;
- Khronos, uncapped, over 1,750 GLBs: **0 errors, 0 warnings**.

**Unresolved (84):**

| Kind | Count | Notes |
|---|---:|---|
| Animation plays on skeleton-less agents | 45 | now counted per source: swords, cameras, torches, … |
| Unnamed handles | 24 | |
| Runtime-only agent plays | 8 | |
| Voice lines with no lipsync animation | 2 | |
| No player found | 5 | procedural look-at eye chores for Axel, Jesse and Reuben |

## Deferred minors (final review)

- A prop setting both `D3D Mesh` X and `D3D Mesh List` [X, …] lists X twice. This affects the arrow rigs; the engine semantics are unverified.
- Rig keying ignores the mesh list (no treehouse case differs).
- Remap lookups are case-sensitive (0 of 73 treehouse pairs differ).
- A missing or mistyped scene exits 0 with an empty slice.
- The output directory isn't cleared before a run (stale outputs survive), and two-file assets can leave an orphan.
- `firstOf` keeps the last binding.
- The walk keeps every parsed mesh root in memory.
- The skeleton JSON differs between `convert` and `slice`.
- Root attachments emit `attachNode` = crc64(agent) rather than null.

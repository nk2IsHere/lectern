# Treehouse montage play-test bugs

Run: `/Volumes/external/mcsm-data/runs/20261013-171851/dumps/1..11`. Each finding comes from a headless exact replay of that dump's `route.jsonl` (`InputReplay`, the slice at `/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse`). The probes are deleted and no code was changed.

Tags:
- **[EXE]** traced in GameApp.exe, using the `research/2026-10-10/sp3e2/dis.py` listing;
- **[LOCAL]** read from the slice data or our code;
- **[INFERRED]** not traced;
- **[SIM]** observed in our replay.

Footage: `/Volumes/external/mcsm-data/reference/footage/ep101-gamezard-0-10m.mp4` is 600 s long and covers runtime up to about 346 s. **None of the montage beats are in it**, so they are accepted on chore data. The chest-A flint pickup is in it, at about 521 s of footage.

## Summary

| # | Bug | Root cause | Fix (where) | Confidence |
|---|---|---|---|---|
| 1 | Squid is a flat cube | **S2:** skinned meshes are frustum-culled against their bind-pose box | `mcsm_slice_scene/lib/src/load.dart` | high |
| 2 | Jesse upright in one-arm push-ups | No key callback for `Walk Animation - Idle` / `Idle Face` / `Eyes` (exe 0x6dd2d0 / 0x6dd780 / 0x6de120) | `mcsm_game/lib/src/session.dart`, `mcsm_runtime/lib/src/runtime.dart` | high |
| 3 | Flint and steel stays in Jesse's hand | `PropSet.applyChoreValue` equality guard compares against the resolved X (E shadows R), not against the destination R (0x95ed30) | `mcsm_runtime/lib/src/property_store.dart:244` | high |
| 4 | Jesse has no head in the sit-ups | **S2** | as 1 | high |
| 5 | Stone mining plays the "dirt" sound | **Not a port bug:** the shipped 2-2 scrubber keys `DIG_source_multi_gravel` | docs fact + pin test | high |
| 6 | Sheep shearing: Jesse frozen, sheep don't change | **S1:** sibling cut references in master cuts are dropped. The paused-controller hypothesis is rejected | `mcsm_chore` `model.dart` + `chore_inst.dart` | high |
| 8 | No block-break animation | (A) the renderer ignores per-texture `<tex> - Move V` (crack atlas); (B) the particle emitter caps live particles at Max, which the exe doesn't do | `mcsm_look`/`mcsm_look_scene` shaders; `mcsm_particles/lib/src/emitter.dart:182` | A high, B medium-high |
| 9 | Camera stuck on the pig after punchIt | **S1** | as 6 | high |
| 10 | Reuben deformed in the hands-in | **S2** (no joint is stretched; meshes are missing) | as 1 | high (body/face parts), medium-high ("ear" reading) |

Two shared causes account for six of the nine bugs:
- **S1**, master cuts that point at a sibling cut, explains bugs 6 and 9.
- **S2**, frustum culling of skinned meshes, explains bugs 1, 4 and 10.

## Shared root cause S1: master cuts that name a sibling cut (bugs 6 and 9)

**Cause.** Some chores contain a master cut (a resource with `mFlags & 0x4000`). `Chore::Play` runs that master cut. Inside it, the content is a 0x2000 chore resource with `mbEmbedded = false` and no file. Its `mhObject.$handle` is the CRC of the full name of a **sibling** embedded cut in the same owner file. That sibling is an owner resource with `mFlags & 0x1000`, and its `mResName` is the same CRC.

`ChoreInst._nest` (`packages/mcsm_chore/lib/src/chore_inst.dart:286-297`) only tries `r.embeddedChore`, then `loader(r.file)`. For these references it gets null and returns null. It records no problem, because the problem branch requires `r.file != null`. The cut's whole content (animations, mover/blocking, camera, Location Info, visibility) is therefore never instanced.

**Exe semantics.**
- [EXE 0x854b90 → 0x854f57..0x854fea, REPORT-chore-nesting §5]: embedded chores load inline and are registered in the object cache under their `mResName` when the resource has `mFlags & 0x1000`. That registration is what lets a `Handle<Chore>` with that CRC resolve to them.
- [INFERRED]: the master cut's 0x2000 handle resolves through that registration.
- REPORT-chore-nesting §8 already said: "Index named ones (`mFlags & 0x1000`) by `mResName`, so they resolve as `Handle<Chore>` targets." That was never implemented on the nested path.

**Data** [LOCAL, json/chore]
- **`env_forestTreehouse_choreScrubber_collectaton2-4_1`.**
  - The top level has two resources:
    - R0 `(Sheep Shearing) …` has flags 0x1000, an embedded chore and length 3.0. It holds Jesse's punch clips (`skM1_idle_jesseStandPunching`, `…GMStandPunching`, `skM1_minecraftGMRun_punchObjects`, `skM1_action_jessePunchesIvor`). It holds Jesse's 29-key blocking track, which walks him from sheep to sheep. It holds the shears' Location Info, and each sheep's mesh-visibility swaps (wool → sheared, e.g. Sheep01 keys at 0.0377 and 0.1885).
    - R1 `(Sheep Struggle Chore) …` has flags 0x5000 (cut + master) and length 4.25.
  - In the master, every agent lists only R0. R0 has flags 0x2000, no file, handle `06c1e9ebd3dfa512` (= R0's `mResName`), Time 0→1 over 0–4.25, and contribution 1 from 0.354.
- **`env_forestTreehouse_cs_punchIt_2`** (verified by the bug-9 investigator):
  - The master `(PunchIt)` has R0, handle `9a47c22adc30bd98` = `symbolOf("(punching Tree 02) env_forestTreehouse_cs_punchIt_2.chore")`, over block 0–0.54.
  - It also has R1, handle `689f9f10d35afe18` = `(Reuben Nod Suite) …`, over block 0.54–2.0.
  - Every camera key (absoluteNode, lens, `Active Camera`) and every character key of the beat lives in those two cuts.
- **Census** (whole slice): 99 chores have a master cut, and 22 of them reference a sibling (34 references in all). The others (77 chores, 118 references) name their original by file, which is why D1 (`cs_treeHouse_1`) never hit this.
  - Treehouse: `choreScrubber_collectaton2-4_1` and `cs_punchIt_2`.
  - Later scenes: forestStage `crowdPart2`, `reubenFlees_8` and `teamChoice_6/9`; templeHubInterior `pressurePlate_1`; townFair `chickenMayhem_1` and `gabrielAppears_1`; townFairHall `kickedOut_1` (4) and `witherUnleashed_*`; townFairHallBackstage `confrontation_7`, `enterIvor_*` and `fancyPotion_7`; wilderness `failSpiderStruggle_1` and `petraArrives_1`; wildernessTile `gaidenChoice_1`, `keepGoing_1` and `preBigChoice_1`.

**Probe** (replay of dumps/8 route to 489.49):
- `(Sheep Struggle Chore)` has 28 bindings of kind chore at time 1.205, each with `nested = null`.
- `engine.problems` contains nothing about them.
- While the scrubber time moves 0.21 → 1.71 (481–485 s), Jesse's joints barely change (≤ 0.02 in a quaternion component). The only things driving him are the timer chore's `adv_montageJesseRest` (StandAction idle) and `skM1_idle_minecraftGMRHandUp`.

### Proposed fix (mcsm_chore)
1. **`model.dart`: give embedded chores an owner link.**
   - After `ChoreData.fromJson` builds the resources, set `owner` on each `embeddedChore`. A late field works, since the constructor is private.
   - Add `ChoreData? cutNamed(String crc)`. It walks to the root owner and returns the embedded chore of the owner resource with `flags & 0x1000` whose `nameCrc == crc`.
   - Update the `masterCut` doc comment ("the slice holds no owner links").
2. **`chore_inst.dart` `_nest` (line 287): resolve sibling cuts.**
   ```dart
   final d = r.embeddedChore ??
       (r.file != null ? _loader?.call(r.file!) : data.cutNamed(r.handleCrc));
   ```
   - When a chore resource has neither a file nor a match, add a problem: `'${data.name}: chore resource ${r.handleCrc} resolves to nothing'`, so it can't be silent again.
   - `ChoreInst._nested` passes its own `data`, so nested instances keep the owner chain through `data.owner`.
3. **Optional, later:** a slice-wide registry of every loaded file's 0x1000 embedded chores by `mResName` would be closer to the exe's object cache (a Lua `ChorePlay` / `Chore Scrubber - Chore` handle by CRC). The per-file owner link covers all 34 references in the data.

### Tests
- **`packages/mcsm_chore/test/model_data_test.dart`** (slicedata): for every slice chore with a master cut, each `ResourceKind.chore` resource reachable from the master resolves to a ChoreData (embedded, file, or `cutNamed`). Today 34 fail.
- **`packages/mcsm_chore/test/engine_data_test.dart`:**
  - Play `env_forestTreehouse_choreScrubber_collectaton2-4_1.chore`, pause it, then `setTime(1.7)` and evaluate:
    - Jesse has a non-null mover;
    - Jesse's pose differs from `adv_montageJesseRest`'s;
    - Sheep01's `Mesh … - Visible` properties are present;
    - `problems` is empty.
  - Play `cs_punchIt_2` and advance to 1.76:
    - `cam_cutsceneChore` has a mover near (−13.6…−13.9, 1.15…1.34, −13.7…−14.6);
    - the scene's `Active Camera` = `(Reuben Nod Suite) …:cam_cutsceneChore`.
- **Optional `mcsm_game` data test:**
  - Replay `dumps/10/route.jsonl` to 518.0: the camera is within 1 m of (−13.7, 1.2, −14.2).
  - Replay `dumps/8` to 485: Jesse's root moves as the scrubber advances.

---

## Bug 6: sheep shearing, where Jesse is frozen and the sheep don't change

**Cause:** S1 above. The sheep scrubber's master cut nests only its sibling `(Sheep Shearing)` cut, and we never instance it. So Jesse's walk between sheep (blocking track), his punch clips, the shears' attachment and every sheep's wool/sheared mesh swap are all missing. What remains is the timer chore's `adv_montageJesseRest` (StandAction) plus `skM1_idle_minecraftGMRHandUp`: a static pose. The sheep play only their subtle `adv_sheep_idleMontage0N` idles (pigStandA + weight shifts). They do play (quaternions move by about 0.01), but nothing visibly changes.

**The paused-controller hypothesis was checked and rejected** [LOCAL]:
- `ChoreEngine.evaluate` (`engine.dart:265-276`) calls `ChoreInst.update()` on every root every frame.
- `update()` sets each resource from `controller.time` whether or not the controller is paused (`chore_inst.dart` `ResourceBinding.update`).
- A paused controller stays active, so its `contribution` stays 1 (`controller.dart` `pause()`).
- Probe on the dump 9 route:
  - The `(punching Tree 02) choreScrubber_punchThatTree_2` (paused, `ControllerSetTimePercent`-driven) moves Jesse's joints with its time: t 0.22 → 2.15 → 4.16 gives arm quaternion x −0.39 → −0.37 → +0.19.
  - `choreScrubber_collectaton2-2_1` does too (−0.09 → +0.01 → −0.11).
- This matches the exe's step-16 mixer write from the controller's current time (REPORT-property-restore Q1).
- The other scrubber beats (punchThatTree, collectaton1, 2-2, pickingUpFlowers) are not affected. Only 2-4's master cut uses a sibling reference.

**Fix:** S1. **Test:** S1's 2-4 test. A whole-run check: after the fix, the dump 8 replay shows Jesse's root translation following the 29-key blocking track as the mash advances.

**Confidence:** high (data, code path and probe agree; the sibling-resolution step in the exe is INFERRED).

---

---

## Shared root cause S2: skinned meshes are culled by their bind-pose box (bugs 1, 4 and 10)

**Cause** [LOCAL, flutter_scene 0.24.3 in `~/.pub-cache/hosted/pub.dev/flutter_scene-0.24.3/lib/src/`]:
- `importer/src/fscene_emitter/fscene_emitter.dart:12-16, 123-127, 607` and `importer/src/gltf/bounds_baker.dart:179-320` bake each skinned primitive's bounds as a "pose union" over the GLB's own animation keyframes, with sample times `{0.0}` plus every key time.
- Our `rigs/*.glb` carry **no animations**, so that box is the bind (T-)pose.
- `fscene/realize/resource_realizer.dart:646-654` stores it as `geometry.localBounds`.
- `render/render_scene.dart:589-590, 978` culls each draw item when `frustumCulled && worldBounds != null`. The world bounds are `localBounds × the mesh node's world matrix`, which is the agent transform and ignores the bones.
- `render/shadow_encoder.dart:158-165` culls the shadow passes the same way.
- `Node.frustumCulled` defaults to true (`node.dart:132`). Nothing in `apps/mcsm_player`, `mcsm_slice_scene` or `mcsm_look_scene` clears it.
- The comment at `node.dart:129-131` ("skinned subtrees are unbounded") is stale for this version.

**Exe** [EXE 0x6a8910 → 0x69dac0, research/2026-10-10/sp3e3/REPORT-caster-bounds.md Q1]:
- The exe rebuilds a skinned agent's box every frame from the bone-palette spheres under the current skinning matrices, so its box follows the pose.
- That the same box culls the main view is [INFERRED]. Either way, drawing the mesh is the faithful result.
- `mcsm_look_scene/lib/src/shadows.dart:369-379` already builds this palette box (`paletteBox`, `mcsm_look/lib/src/shadows.dart:182`), but only to fit the shadow maps.

**Evidence.** The investigators projected the real skinned vertices (pose × inverse bind matrices) and each mesh's bind box (× agent world transform) through the dumped camera (`binding/camera.dart` projection, 1280×720). Every missing part is exactly a mesh whose bind box falls outside the frustum while its posed vertices are on screen:
- **Bug 1, the squid** (dump 1, t 399.64):
  - The pose is correct: `skM1_action_jesseWrestlesSquid.chore` (prio 30) → `skM0_squid_skM1_action_jesseWrestlesSquid.anm` drives all 16 joints; the tentacles are rotated 110–135° about X; there are no scale channels.
  - The legs: the bind box sits at NDC y −2.71…−1.56 (off screen), while all 160 posed vertices are on screen. **Culled.**
  - The pupils are culled while the eyelids are drawn ("eyes odd").
  - The head is drawn at px 337–659 × 196–513, which matches the screenshot cube.
  - The rig's inverse bind matrices match the skeleton JSON.
  - `skM0_idle_creeperStandA` in `animations/skM0_squid/` is S1's own data: `env_wildernessMine_bridgeEscapeFalling(2).chore` keys it on agents named Squid01/02. It isn't bound in the treehouse.
- **Bug 4, Jesse's head** (dump 5, t 463.05):
  - Jesse lies down: root q ≈ (−0.68, …, 0.73), head joint at rest translation.
  - The camera is 2.17 m from the head; the near plane is 0.25.
  - No `Mesh … - Visible` / `D3D Mesh` / `Runtime: Visible` key falls on Jesse.
  - Bind boxes: head y 1.51–2.01, hair 1.53–2.09, arms 1.25–1.5. These sit above this low camera's frustum, so the head, hair, eyes, lids, brows, mouths, arms and hands are **culled**. Torso and legs are in. That matches the screenshot: torso and legs only.
- **Bug 10, Reuben** (dump 11, t 531.88):
  - `skM1_action_jesseGangHandsInCenter.chore` (prio 300): root pitched −66°, head +54°, every joint translation within about 0.1 m of rest, so nothing is stretched.
  - The pupils are culled: the "blank pale-green squares" are the eye whites in the head texture.
  - The eyelids, brows, all 13 mouths, the torso and the legs are culled.
  - The "ear stretched to the ground" is the head mesh's own side face (px x 163–215 down to y ≈ 639), seen with the body missing.
  - **Same cause as the squid.**

**Ruled out:**
- clip, priority or mixing errors;
- hex joint-name mapping;
- scale channels;
- additive layers;
- mesh visibility keys;
- converter inverse bind matrices;
- the camera near plane.

**Proposed fix:**
- In `packages/mcsm_slice_scene/lib/src/load.dart` `loadSlice`, after `realizeSceneAsync` (around line 138, next to `forceNearestSampling`, or in the `_counts` walk around line 168), set `n.frustumCulled = false` on every node with `n.skin != null`. That is 386 nodes in the treehouse.
- Export it as `unculledSkinned(Node root)` and count it in the load log line.
- It fixes the main, shadow and outline passes, because they share the flag.
- `Node.clone` does not copy `frustumCulled` (`node.dart:1513-1540`), so any runtime clone of a rig (AgentDuplicate) must call it again.
- **Tighter alternative, later:** cull per agent against the live `paletteBox`. That needs our own visibility pass, because the geometry `localBounds` is shared between instances (Squid01/02/03).

**Tests:**
- **`mcsm_slice_scene/test` unit test:** `unculledSkinned` clears the flag on a node with `skin` set and leaves a rigid mesh node alone.
- **Slice structural test:** after `loadSlice` of the treehouse, every node with `skin != null` has `frustumCulled == false`.
- **Guard test:** `glbDocument('$slice/rigs/skM0_squid.glb')`: the legs' bounds are the bind pose (max.y ≈ 0, min.y ≈ −1.475). This fails loudly if a flutter_scene upgrade changes the baking.
- **Optional scenario test:** replay dumps/1 to 399.637. Squid01's live `paletteBox` intersects the `cam_cutsceneChore` frustum while the legs' rest box doesn't.
- **Visual check after the fix:** `--route=<dump>/route.jsonl --start-at=t:<time>` for dumps 1, 5 and 11.

**Open:**
- Whether the exe's main view culls with the palette box (0x6aa980 submission) is untraced. It doesn't change the fix.
- Other close-ups with big root motion (lying, crawling) are affected the same way and are fixed by the same change.

---

## Bug 9: the camera stays on the pig after punchIt (dump 10, t 518.59)

**Cause: S1.**
- `cs_punchIt_2`'s top level has three embedded cuts:
  - R0 `(Reuben Nod Suite)` (0x1000, 4.0 s);
  - R1 `(punching Tree 02)` (0x1000, 6.0 s);
  - R2 `(PunchIt)` (0x5000, 2.0 s), the cut that `Chore::Play` runs.
- `(PunchIt)` (11 resources) reaches the content only through its R0, which plays punching Tree 02 from 4.11 to 4.66 over block 0–0.54, and its R1, which plays Reuben Nod Suite from 2.2 to 3.46 over block 0.54–2.0.
- Every camera key lives in those two cuts: absoluteNode, `lens_85mm` → `lens_100mm`, `Active Camera`. So do Jesse's punch animation, absoluteNode and `Scene: Location Info`, and Reuben's nods.

**Evidence** [SIM, dumps/10 replay]:
- Until 514.83, the camera follows the scrubber's time.
- At 515.226 the scrubber and `resourceMontage_16` end and `(PunchIt)` starts.
- From 515.31 to 518.59 `cam_cutsceneChore` is bit-identical: frozen at the scrubber-end pose (−12.21, 0.75, −7.92).
- At master time 1.76 the shipped data has a 100 mm close-up of a nodding Reuben from (−13.6…−13.9, 1.15…1.34, −13.7…−14.6). We show a wide tilted shot from about 9 m away.
- [LOCAL] `ChoreEngine.play('…cs_punchIt_2.chore')` at t = 1.76: the camera mover is null, the scene has no `Active Camera`, and `problems` is empty.

**Ruled out:**
- No other chore writes the camera; the scrubber and montage_16 ended at 515.226.
- `CameraActivate("cam_cutsceneChore")` from the struggle entry is the right camera.
- No Lua camera push or pop happens in this beat.
- Paused-controller output is not involved.

**Side finding (open):**
- During `(PunchIt)`, Jesse falls back to a `Scene: Location Info` left over from the stone montage. He is attached to `obj_montageStonePunchingMineForestTreehouseBlocks` at y −96.3 (attaches at 467.516, 496.165 and 515.257).
- In the shipped data, punching Tree 02's R8 keys his Location Info to the root, so S1 probably hides this.
- Re-check after S1. If it persists, look at which transient Location Info is removed from E at 515.257 and lets R's leftover persistent attach show through.
- The bug 3 fix doesn't change it (verified in a scratch copy).

**Fix and tests:** S1.

---

## Bug 2: Jesse stands upright in the one-handed push-ups (dumps 2 and 3)

**Cause.** The `Walk Animation - Idle` key callback is missing.
- Flow logic node `44c45899895522d0` (after `ab6fa41c52ddfcd3`) sets Jesse's `Walk Animation - Idle` (AnimOrChore) to `skM1_idle_jesseReubenOneArmPushUpRightReady.chore`.
- During the beat, the QTE action chores key it again. `action_alternatingOneHandedPushUpRight_1` R2 `aaf33da7ee05a7ba` sets `…RightReady` at 0.06 and `…LeftReady` at 1.11.
- The cutscene does not pose Jesse itself. `cs_resourceMontage_15`'s push-up resources are **`mbEnabled = false`** [LOCAL]: R36 `skM1_idle_jesseReubenAlternateArmsPushUps.chore`, and R33/R38 headGesture. The body pose is meant to come from the WalkAnimator idle.

**Probe** [SIM, dumps/3 replay]:
- The property reads `…OneArmPushUpRightReady.chore` at 421.53 and `…LeftReady.chore` at 430.0 and 433.86, so the chore keys do reach the PropertySet.
- Jesse's −1000 base layer is still `adv_everywhere_jesse.chore` (`skM1_idle_minecraftGM.anm`, standing).
- Nothing else poses his body: montage_15 has only lookAtsOff, blocking and props, and `skM1_idle_jesseAngryA` (−599) is face only.

**Exe** [EXE, traced for this report]:
- WalkAnimator `SetAgent` 0x6dfca0 registers one key callback per key, and the keys are static-initialised Symbols: 0xc045e0 → [0xdd5998] "Walk Animation - Idle"; 0xc045f0 → [0xdd59a0] "… Idle Face"; 0xc045d0 → [0xdd5990] "… Eyes"; 0xc04600 → [0xdd59a8] "… Forward".
  - **Idle → 0x6dd2d0** (registered at 0x6e0089..0x6e00a5).
  - **Idle Face → 0x6dd780** (0x6e00f5..0x6e0111).
  - **Eyes → 0x6de120** (0x6e0162..0x6e017e).
  - Forward → 0x6ddbb0 (0x6dfd90..0x6dfdac). We already model this one, in `walk_animator.dart:56`.
- **0x6dd2d0** works as follows:
  1. If an idle controller exists (+0x10) and the new AnimOrChore equals the old one (0x5356b0), it returns (0x6dd390).
  2. Otherwise it **Kills** the old controller (0x5fd710 at 0x6dd398) and releases it.
  3. With the agent flag at +0xb0 set, it defers (0x6dd3c8 → 0x6dd75f; not traced).
  4. It creates a new controller (0x5fcca0), with priority −1000 ([0xc2d424] = 0xfffffc18 via 0x5fc660), flags |= 0x40, and length from the resource (0x5fc260).
  5. It randomises the idle (0x6dd513–0x6dd5e1): `Idle Scale Range` time scale and a random start, or scale 1 and start max(force, 0), then `SetTime` 0x5fc7b0.
  6. It plays the resource: an anm is linked at 0x95fae0 (0x6dd6a3), a chore goes through `Chore::Play` 0x6eda60 (0x6dd737).
  - There is no fade: it is a hard replace.
- **Idle Face 0x6dd780** works the same way:
  - it Kills the old controller (0x6dd7fb) and creates a new one (0x6dd937);
  - its priority is −1000, or −1001 when [0xdd5a84] bit 0 is set (0x6ddb02);
  - it plays an anm (0x6ddabd) or a chore (0x6ddb70).
- **Eyes 0x6de120** works the same way:
  - it Kills the old controller (0x6de19b);
  - its priority is −1000, or [0xd892e0] (−598, or −548 under Ver2) (0x6de2b8..0x6de2c7);
  - it plays an anm (0x6de46e) or a chore (0x6de507).

**Ours** [LOCAL]:
- `GameSession.initAgent` (`packages/mcsm_game/lib/src/session.dart:1331-1351`) calls `runtime.startBaseLayersFor` (`packages/mcsm_runtime/lib/src/runtime.dart:240-283`) once, at agent creation.
- That code reads the **slice's static** value (`slice.agentValue`).
- No key callback is registered for these three keys.

**Proposed fix.**
1. **`runtime.dart`:** factor out `startBaseLayer(SliceAgent a, String key, Object? animOrChore, {int? priority})`, which returns a handle or null. `startBaseLayersFor` becomes the loop over the keys.
2. **`session.dart` `initAgent`:**
   - Keep the base layers per key: make `GameAgent.baseLayers` (`scenes.dart:72`) a `Map<String, ChoreHandle>`.
   - For agents with the walk-animator module, register `agentProps(a.name).addKeyCallback(symbolOfLua(key), …)` for the three keys. The callback reads the **live** AnimOrChore and returns if its handle equals the current one. Otherwise it kills the old handle and starts the new chore at the key's priority (−1000 / −1001 / −548 under Ver2) with `loop: true` and `remap {'default': a.name}`. For Idle it also calls `_randomiseIdle`.
   - Read the live value at init too, rather than `slice.agentValue`. `SetAgent` runs the callbacks with the current values.
   - An AnimOrChore holding an anm should play as a clip layer (exe 0x95fae0). Today it only logs a warning.
3. **`api/pathing.dart:242-244`:** `AgentGetWalkAnimatorIdleController` returns the Idle key's handle, not `baseLayers.first`.
4. **`destroyAgent`** (session.dart around line 1526) kills the map's values.

**Tests:**
- **`mcsm_game/test/walk_animator_test.dart`** (fixture):
  - Setting `Walk Animation - Idle` to chore X puts X at −1000 for the agent; the old idle's controller is finished; the getter returns X's controller.
  - Setting the same value again doesn't restart X.
  - Setting `Idle Face` plays the new chore at −1001 under Ver2.
- **`montage_data_test.dart`:**
  - At the first `action_alternatingOneHandedPushUpRight_1` start, Jesse's −1000 chore is `skM1_idle_jesseReubenOneArmPushUp*Ready.chore`.
  - Alternatively, replay dumps/3 to 433.86, assert the same, and compare Jesse's root height and spine pitch with the `…OneArmPushUpLeft` clip.

**Open:**
- The +0xb0 defer branch.
- Style idles at −600 (`skM1_idle_jesse.chore` in dumps 1 and 5) outrank this −1000 layer by the exe's own order. They aren't active during the push-ups.

---

## Bug 3: the flint and steel stays in Jesse's hand (all dumps)

**Cause.** `PropSet.applyChoreValue` (`packages/mcsm_runtime/lib/src/property_store.dart:244-252`, called from `property_view.dart:72`) does `cur = get(crc)`. That resolves X → E → R. A persistent chore value that equals the **transient E** value is therefore skipped and never reaches R. When the chore ends, E's key is removed, X falls back to R's stale `true`, and the flint reappears.

**Exe** [EXE 0x95ed30, 0x95eee0–0x95ef3c; REPORT-property-restore Q1–Q2]:
- A persistent node is written into dst = R, unless the value equals **dst's** value (MetaOp 9).
- Transient nodes go into E and are deleted at controller removal (0x42c200).

**Data** [LOCAL]:
- `env_forestTreehouse_use_chestA_1` (5.6 s), R10 on `obj_flintSteel`: `Runtime: Visible`, flags 0x05100000 (transient): false@1.293, true@1.885, false@3.930.
- R9 nests `skM1_action_jesseFindsFlintAndSteelInChest.chore` (block 0.945–5.368), which renames `obj_flintSteel` → `obj_flintA`. Its clip keys:
  - `Runtime: Visible` persistent (0x05080000): false@0, true@0.467, true@0.933, false@2.633, false@3.8;
  - a persistent Location Info attaching to Jesse at node `35f49fbb806ff800`.
- The scene's `Scene: Start Visibility` is false.

**Trace** [SIM, dumps/1 replay; chest A runs 175.57–181.23]:
- From 179.667, the persistent output is `false` while E is `false`, so R stays `true` (never written).
- At 181.233 (chore end) the log shows `visible obj_flintSteel true`.

**Footage:** at about 521 s, "Hm. Flint and steel, not too shabby"; from 522 s Jesse's hands are empty. The shears from chest B (452–461 s of footage) are the same case.

**Proposed fix** (`property_store.dart`):
```dart
void applyChoreValue(int crc, Object? value) {
  final dst = _target(crc);          // R for an agent's props X
  final cur = dst.get(crc);          // 0x95ed30: equality against dst
  if (cur == null) {
    dst._writeLocal(crc, get(crc)?.type ?? inferPropType(value), value);
    return;
  }
  if (propEquals(cur.type, cur.value, value)) return;
  dst._writeLocal(crc, cur.type, value);
}
```
- `PropertyView._notify` still compares X before and after, so a write into R under a set E key doesn't notify (the key's owner is E, [EXE 0x42ca96]).
- Verified in a scratch copy: the dumps/1 replay ends with R = false and the flint hidden, still attached (persistent attachments aren't restored, Q2). All `mcsm_runtime` tests pass, including the D1 and look-at data tests.

**Test** (`mcsm_runtime/test/runtime_test.dart`, group `properties`). It fails today with "Expected: false, Actual: true" and passes with the fix:
```dart
test('a persistent value under an equal transient one still lands in R (0x95ed30 guards against dst)', () async {
  fx.chore('flint.chore', chore('flint.chore', 1, [
    resource(resName: '3333333333333333', agentResource: true, flags: 0x8, values: [
      kv('bool', 'Runtime: Visible', [sample(0, false, 1)], flags: 0x05100000)]),
    resource(resName: '4444444444444444', agentResource: true, flags: 0x8, values: [
      kv('bool', 'Runtime: Visible', [sample(0, true, 1), sample(0.5, false, 1)], flags: 0x05080000)]),
  ], [('Reuben', [0, 1])]));
  final rt = runtime();
  rt.properties('Reuben')['Runtime: Visible'] = false;
  final h = rt.playChore('flint.chore');
  await run(rt, 0.75);
  expect(rt.agentRuntimeSet('Reuben').get(keyOf('Runtime: Visible'))?.value, false);
  await run(rt, 1);
  expect(h.isPlaying, isFalse);
  expect(rt.properties('Reuben')['Runtime: Visible'], false);
});
```
Add a data check too: in `free_walk_data_test`, after `use_chestA_1` ends, `obj_flintSteel` is hidden and attached to Jesse.

**Open:** the 0x2000 "force write" for a new entry isn't modelled (it isn't needed here).

---

## Bug 5: stone mining plays the "dirt" sound

**Finding: not a port bug.** The scrubber chores key `audio_event_emitter_Punch` directly. The keys are `Sound Event Emitter - Play` (`f557bb62ada9d56c`), `- Event Name` (`1f371fd7af0a33e4`) and `- Volume` (`50ba87b892893148`). No material parameter or switch exists, and no Lua touches the emitter [LOCAL].

| Beat (scrubber) | Blocks | `Event Name` key | Volume |
|---|---|---|---|
| `collectaton1_1` | `obj_montageSandABlocks` | `DIG_source_multi_stone` | 1.067 |
| **`collectaton2-2_1` (stone; dumps 6 and 7)** | `obj_montageStonePunching…Blocks` + pickaxe | **`DIG_source_multi_gravel`** (`744eab47d7fa0851`, key at 0.215) | 0.533 |
| `collectaton2-3_1` | `obj_sugarCaneBlocks` | `DIG_source_multi_grass` | 0.4 |
| `punchThatTree_2` | tree | `DIG_source_multi_wood` | 2.0 |
| `pickingUpFlowers_1` | flowers | `101 SFX/02_env_forestStage/PunchingBushes` | — |

**How the event was identified** [LOCAL]:
- `744eab47d7fa0851` = crc64(`{415d68d4-9b84-4e9e-958e-ee0147ffdcd4}`). The strings bank names that GUID `…/dig/DIG_source_multi_gravel`.
- The Common bank's event model gives the GUID the waveforms `source_dig_gravel1–4`, named by the FSB subsounds.
- The dig events expose only `LowPass CutOff` and `Pan`.

[SIM] During 2-2 (467.5–480.2) the emitter's Event Name holds `744eab47…` from the first frame, and it reverts to null between beats.

**So:** S1 itself plays gravel on the stone beat (and stone on the sand beat). Our output matches the data.

**Action:**
- Record the per-beat dig events in `docs/formats/audio.md` as a [LOCAL] fact.
- Add a pin test (`mcsm_audio` bridge data-test style):
  - play `collectaton2-2_1` paused, then `ControllerSetTime(0.28)` (a Play key is true at 0.277), then `bridge.update()`;
  - expect `StartEvent('event:/Common/Com SFX/Mojang source SFX/dig/DIG_source_multi_gravel')`;
  - do the same for `collectaton1_1` → `…multi_stone` and `punchThatTree_2` → `…multi_wood`.

**Related (open):** the emitter's Play is edge-triggered on the value sampled each frame. When a scrubber frame jumps across a pulse, that pulse is lost: 29 of about 40 pulses fired [SIM]. Whether the exe fires keys that a jump crosses is untraced. [INFERRED]: it samples like any keyed property, which is what we do.

---

## Bug 8: no block-breaking animation (stone 2-2, tree punching)

**What S1 shows** [LOCAL]: `fx_blockBreak_breakGeneric.chore` (1 s) drives two things.
1. **A crack overlay:**
   - `fx_blockBreak.d3dmesh` is a 1.03-unit alpha-blend cube with UVs V ∈ [0, 0.0625], one cell of `fx_mcBlockBreak` (16×256: 10 crack stages, then 6 empty cells).
   - The chore keys `fx_mcBlockBreak - Move V` (`ada8f01722e22c01`), stepped 0 → 0.5625 in steps of 0.0625 every 0.1 s.
   - It also keys `Render Diffuse Color` (dark brown at 0.05) and `Runtime: Visible`.
2. **Chunk particles:**
   - `fx_blockBreakEmitter` uses `fx_chunksGolemBornEmitter.particle` with the `fx_particlesChopped` sprite.
   - Settings: Max 2, Burst 0.02 s, life 0.75–1, speed 9–12, gravity −30, cone 120°.
   - `Emitter - Enabled` is on for 0.025 s of every 0.1 s. The tree scrubber keys its own pulses, Max 4 and a colour.

**How the beats drive it:**
- **Stone:** `obj_montageStonePunchingMineForestTreehouseBlocks_buildOrder.chore` (110.1 s) plays breakGeneric per block every 0.55 s at 2× speed. The 2-2 scrubber drives buildOrder at about 15 s per scrubber second, so stages flicker. This follows from the data, and the exe should do the same.
- **Tree:** breakGeneric spans the scrubber's 0 → 4.157 s, so the crack follows mash progress.

**Cause A, main** [LOCAL]:
- The runtime carries `Move V`: it steps 0 → 0.5625 in the tree beat [SIM].
- But `tt_mesh.fmat:283` and `tt_mesh_blend.fmat:205` sample `texture(diffuse_map, GetUV0())` raw, and nothing in `mcsm_look`, `mcsm_look_scene` or the player reads `<tex> - Move U/V`. So the overlay stays on stage 0, an almost empty cell.

**Exe:**
- 0x697a60 registers per-texture properties `<texture> - Alpha / Move U / Move V / Scale U/V / Scale Origin / Shear …` [EXE 0x697b0c–0x697da1].
- 0x6a5920 registers their callbacks: Move U → 0x69e4e0 (+0x6c), Move V → 0x69e510 (+0x70), each marking dirty 4 via 0x6bc120 [EXE].
- The consumer is untraced. `uv + (moveU, moveV)` fits the atlas [INFERRED].

**Cause B** [LOCAL/EXE]:
- `packages/mcsm_particles/lib/src/emitter.dart:182-184` drops spawns while `particles.length >= pool` (marked INFERRED in the code). With Max 2 or 4 and lives of about 0.9 s, most bursts spawn nothing: 12 chunks instead of 44 in the stone beat, 24 instead of 52 for the tree [SIM].
- The exe has no live cap:
  - n = trunc(acc) [EXE 0x7f237b];
  - the spawn loop 0x7f23e0–0x7f3165 compares against Max only for the counter wrap [EXE 0x7f3142–0x7f3160];
  - +0x17c is only ever incremented [EXE 0x7f3172];
  - `AddParticles` 0x9a9050 grows the array [EXE 0x9a90eb–0x9a9198].

**Fixes:**
- **A:**
  - In `scene_look.dart` (`AgentLook`, around line 112), or in a small `TextureLook`, read `<stem> - Move U/V` and `- Scale U/V` through `ValueOf`, with the exe defaults: Move 0, Scale 1.
  - Add a `uv_xform` vec4 to the `material_params` of `tt_mesh.fmat` and `tt_mesh_blend.fmat`, and sample with `GetUV0() * uv_xform.xy + uv_xform.zw`.
  - Add the values to `look_binding.dart`'s per-frame `inputs` (around line 547) and to `_materialConstants`.
  - Log Shear, Origin and Rotate when they are keyed.
- **B:**
  - Delete the cap at `emitter.dart:182-184` and keep the `acc ≤ Max` clamp at lines 174–176.
  - Update `docs/formats/visual.md` "Particles (S1)" and the REPORT-particles open items.
  - Re-run the torch tests.

**Tests:**
- **`mcsm_look` unit test:** a fake `ValueOf` with `fx_mcBlockBreak - Move V` = 0.3125 gives uv_xform (1, 1, 0, 0.3125); with nothing keyed it gives (1, 1, 0, 0).
- **Slice-data test:** play `punchThatTree_2` paused and set its time to 3.75. The `fx_blockBreak` draw's uv_xform.w is 0.5625.
- **`mcsm_particles` `emitter_test`:** Max 2, Burst 0.02, life 1, dt 1/30, Enabled one frame in every three, run for 1 s. Expect spawned ≈ 2 × pulses (about 20) and more than 2 particles alive at once. Today it gives 2–4.

**Open:**
- The texture-matrix consumer (composition order, the sign of V, other texture slots).
- Whether keys crossed by a scrubber jump fire. This affects the Enabled and Play pulses.
- How visible the chunks are (PP Scale 0.03–0.05).

---

## Open items (all bugs)

- **S1:** the exe's lookup for a 0x2000 sibling handle is untraced. Candidates are object-cache registration by `mResName` at load, or the cut owner +0xf0 (0x6ec000).
- **Jesse attached to the stone blocks after punchIt:** re-check this side finding of bug 9 after S1.
- **WalkAnimator:** the +0xb0 defer in the idle callback.
- **S2:** whether the main view culls with the palette box.
- **Scrubber jumps:** whether pulses keyed in a scrubbed chore fire when a jump crosses them (bugs 5 and 8).
- **No footage covers the montage.** Accept on chore data, or find a montage clip.

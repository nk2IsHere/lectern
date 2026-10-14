# Mirrored chore resources (`mFlags & 0x10000`): research report (2026-10-14)

**Delivery.** The harness blocks report files, so this message is the whole report. Save it as `research/2026-10-14/REPORT-mirror.md`; the patch's code comments already point to that path.

**Patch:** `/Volumes/external/mcsm-data/research/2026-10-14/mirror/mirror.patch` (1,249 lines, 18 files).
- `git apply --check` passes from the repo root at the current HEAD `1bda9b6`. HEAD moved from `c9bee19` while I worked; I re-verified on `1bda9b6`.
- It touches `telltale`, `mcsm_convert`, `tools/mcsm`, `mcsm_chore`, one comment in a `mcsm_game` test, and `docs/formats/{visual,narrative}.md`.
- No repo file was edited.

**Scratch** is in `/Volumes/external/mcsm-data/research/2026-10-14/mirror/`:
- `ws2/`: `git archive` of HEAD `1bda9b6` with the patch applied. All test suites below pass there. `ws/` is the working copy, based on `c9bee19`.
- `converted/slices/ep101/`: a full scratch reslice of Ep101 with the patched tools (5.2 GB, safe to delete).
- `census.py` → `census.json` (all S1), `census_ep101.json`, `census_treehouse.json`.
- `sklsurvey.py` and `s1skl/` (all 314 S1 `.skl` files as typed JSON).
- `anm_survey*.txt`; the `zz_*.dart` dump tools (copy them into a package `bin/` to run).
- `ref.py`, an independent Python reference, and its output `expected.jsonl`.
- `*.stored.json`: stored samples decoded from the Minecraft101 archive copies.
- `tests*.log`, `reslice.log`, `glbdiff.txt`, `ep_*.log`.

**Tags:** [EXE addr] read in machine code; [EXE prior] proven in a cited report; [LOCAL] measured on S1 data; [INFERRED] fits the evidence but not traced to the end.

## Answer in one paragraph

**Where the flag comes from.** `Chore AddResources` (0x6ed1a0) creates one `PlaybackController` per (agent, resource). At 0x6ed34e it copies `ChoreResource.mFlags & 0x10000` (byte +0x1a bit 0, with `mFlags` at +0x18) into controller bit 0x8000000; `mFlags & 0x20000` goes to bit 0x10000000 beside it.

**Who reads it.** Only three `ComputeValue`s read that bit (every `shr …,0x1b` and `0x8000000` site checked): `SkeletonPoseValue` 0x83c6a0, `CompressedSkeletonPoseKeys` 0x843910, and `SkeletonPoseCompoundValue` 0x7e4750 (not a serialized S1 type). The bit is set on the controller the clip's values are added under, so it mirrors the clip's **skeletal** values: `.anm` SPV and CSPK, and a chore SPV if one were mirrored (none in S1).

**What it doesn't touch.** `KeyframedValue<Transform>` (0x5bdde0) never reads the bit. So kind-4 movers (`absoluteNode` in the clip or in the control animation), kind-9 root, kind-3 bone values and properties all play **unmirrored**.

**The math.** Each animated bone is mapped to its skeleton entry's `mMirrorBoneIndex` (Entry +0x20, stride 0xe8; 0x83c200 / 0x843600); index −1 drops the bone. The evaluated, normalised stored-space value then has **T.x, Q.y and Q.z negated**:
- SPV: sign −1.0 at 0xc2d028, applied in 0x83c310;
- CSPK: sign vector 0xc5a910, selected at 0x844425.

This happens **before** the bone rule. `SklNode::Update` (0x68cf70) then applies the **written bone's own** S and R, and the per-bone mask and weight are also those of the written bone.

**Can our converted clips be mirrored as they are?** Yes:
- the bone rule is invertible (S ≥ 1e-6, or exactly 1);
- reflection is linear and orthogonal, so it commutes with lerp, nlerp, the hemisphere test and normalisation.

So the engine can mirror exactly from the converted local keys plus the clip's existing `boneScale` / `boneRotationAdjust` / `boneAnimScale` / `nonHomogeneous` extras. The clip sidecar does **not** need stored-space values. The one converter addition is a `boneValues` extras list naming kind-3 joints, which must not mirror; no Ep101 mirrored clip has any.

**Fix.**
- The slice writes `mirror` (`mMirrorBoneIndex`) per joint in `skeletons/*.json`.
- `SkeletonData.mirror` reads it.
- `Clip.sampleMirrored` undoes the bone rule, reflects, and redoes it for the target joint; the engine routes mirrored clips and SPVs through it.
- **Skeletons must be resliced:** a full `mcsm slice` (about 2 min 45 s). Until then the engine behaves exactly as today and reports the same "played unmirrored" problem.
- On the scratch reslice, both Ep101 problems disappear: `skM1_action_petraOpensChest`, `skM1_idle_gabrielStandOnDragonSwordInAir`.

## 1. Format

### 1.1 `Skeleton::Entry` [LOCAL; `s1_types.g.dart:2043–2050`]

- **Serialized order:** `mJointName`, `mParentName`, `mParentIndex`, `mMirrorBoneName` (Symbol), `mMirrorBoneIndex` (int32), and so on.
- **In memory:** entries are 0xe8 bytes, with `mMirrorBoneIndex` at +0x20, read as `[skeleton+0x10] + idx·0xe8 + 0x20` [EXE 0x83c242..0x83c24b, 0x84368f..0x843698]. Offsets +0 / +8 / +0x10 / +0x18 / +0x20 follow the serialization order [INFERRED layout].

**Survey of all 314 S1 skeletons** (7,834 entries) [LOCAL `sklsurvey.py`]:

| Count | What |
|---|---|
| 2,467 | map to themselves (centre bones) |
| 5,348 | map to another joint; every pair is symmetric (`m[m[i]] == i`) |
| 0 | indices that disagree with the joint `mMirrorBoneName` names (so the serialized index is safe to use) |
| 19 | are −1, where the mirror bone is absent: `obj_witherstormStageCdamageStateA` (1), `obj_witherstormStageDLeft` / `Right` (9 each) |

- **Ep101's 122 slice skeletons:** 2,709 joints, 987 self, 1,722 paired, none −1. Jesse has 53 joints: 11 self and 42 paired.
- **Pairs are not exact rest mirrors:** 956 paired entries differ from the x-reflection of their partner by more than 1e-3. For example, Jesse joints 28/34 have S = 0.3723 / 0.3711. That is why the written bone's own S and R matter.

### 1.2 `ChoreResource.mFlags`

- 0x10000 = mirrored (this report).
- 0x20000 = relative; it sets controller bit 0x10000000.

### 1.3 New slice and clip fields (in the patch)

- `skeletons/<stem>.json`: each joint gains `"mirror": <int>` (−1 = none).
- Clip glTF: a pose layer's `extras` gains `"boneValues": [joint…]`, the joints a kind-3 `KeyframedValue<Transform>` drives.
  - Only `skM0_idle_witherstormStageA` changes in Ep101, and only in that extras key; its `.bin` is identical.
  - Its only S1 mirrored use is `skM1_jesseStandA_laugh_add` (kind 3, flags 0x3090000), which is not in Ep101.

## 2. How GameApp.exe applies it

### 2.1 Where the bit comes from [EXE 0x6ed1a0]

```
rc = new PlaybackController; rc.SetParent(choreCtrl)        0x6ed30e
rc.length = r.mResLength (+0x10); rc.priority = r.mPriority (+0x14)
rc.NOPOSE  = r.(+0x98)                                       0x6ed330
rc.name    = r.mResName (+0x8)                               0x6ed349
rc.0x8000000  = byte[r+0x1a] & 1   (mFlags & 0x10000)        0x6ed34e..0x6ed35f   ← mirror
rc.0x10000000 = (mFlags >> 17) & 1 (mFlags & 0x20000)        0x6ed366..0x6ed379
…
MetaOp3(r.mhObject, info{rc}) → Animation 0x569ab0 → ChoreAgentInst 0x7df970   0x6ed6c4
```

- **Clip values carry `rc`.** The clip's values enter the agent's per-name mixers under `rc` [EXE prior, REPORT-chore-nesting]. The mixer evaluates each entry with that entry's own controller (`ComputeValue(out, rc, [rc+0x18], &w)`) [EXE prior 0x9ed86d..0x9ed8e1]. So clip values see the bit.
- **Nested chores don't inherit it.** The bit is set only from the resource's own `mFlags`, and a nested chore's resources get their own controllers [INFERRED]. It is moot in S1: no mirrored resource is a chore.

**Other setters** (Lua), with names read from the registration thunks at 0xc175d0 and 0xc1a7a0..0xc1a7f5:

| Lua function | Function | Setter site | Notes |
|---|---|---|---|
| `ControllerSetMirrored` | 0x74c8b0 | 0x74c9a8 | |
| `PlayAnimation` | 0x77a8c0 | 0x77aab0 | conditional on a mirror argument [INFERRED] |
| `PlayAnimationLooping` | 0x77abe0 | 0x77ae0f | conditional |
| `PlayAnimationMirrored` | 0x77aec0 | 0x77b0ea | unconditional |

None of the Ep101 slice's 229 scripts mentions "Mirrored" [LOCAL].

### 2.2 Readers of bit 27 [EXE: every `shr reg,0x1b` (6 sites) and `0x8000000` test in `full_text.asm`]

- 0x83c6e7: SPV `ComputeValue` 0x83c6a0.
- 0x84396d: CSPK `ComputeValue` 0x843910.
- 0x7e4760: `SkeletonPoseCompoundValue` (vtable slot 8 at 0xc57114; RTTI `.?AVSkeletonPoseCompoundValue@@`).
- The rest are unrelated: 0x6a28dd and 0x83d2ae read other words; the `test 0x8000000` sites are CRT/string cleanup.
- The bit is never read by `KeyframedValue<T>` (0x5bdde0), mover, root, property or look-at code. Kind 4, kind 9, kind 3 and properties are therefore **not mirrored**.

### 2.3 SPV path [EXE]

```
mirror = (ctrl+0x2c >> 27) & 1                                0x83c6de..0x83c6ed
0x83c200(skel=[out+0x20], mirror): per BoneEntry idx = 0x68d8d0(name);
   if mirror && idx > −1: idx = skel.entries[idx].+0x20 (mMirrorBoneIndex)   0x83c231..0x83c24f
   cached per (skeleton, mirror) at +0x38/+0x3c
… evaluate (0x83c6a0, REPORT-skeleton-pose-value §2.2) …
0x83c310(out, w, temp, mirror): s = mirror ? −1.0 (0xc2d028) : 1.0
   per bone: idx = entry+0xc; idx < 0 → skip (0x83c37c / 0x83c52f)
   q = normalise(q) (identity if |q|² < 1e-20); T.x·s, q.y·s, q.z·s      0x83c601..0x83c61e (main)
   additive branch: same signs after slerp(I,q,w), T·w                 0x83c46f..0x83c4cc
   SetBone(idx) 0x98d4d0; weight = w[idx]   (0x83c538: w is indexed by the WRITTEN bone)
```

### 2.4 CSPK path [EXE]

- **Mirror byte:** `mirror = (ctrl+0x2c >> 27) & 1` is stored at [ebp−0x24] (0x84396a..0x843978).
- **Bone map:** 0x843710 → 0x843600 works per bone (0x84367c..0x8436cf):
  - idx = 0x68d8d0(symbol);
  - if mirrored and idx > −1, idx = Entry[idx]+0x20;
  - kept only if idx ≥ 0 **and w[idx] > 0** (comiss vs 0xc2c7f8), so the mask is read at the written bone.
- **The cache is rebuilt when the mirror byte changes** (0x843a5e..0x843af8).
- **The decode loop** (0x8444a0..0x844659) works on SoA blocks of 0x70 bytes, holding Tx, Ty, Tz, Qx, Qy, Qz, Qw:
  - T is lerped;
  - Q is nlerped with a sign from the dot product, then normalised;
  - then `Tx *= s`, `Qy *= s`, `Qz *= s`, with s = [ebp−0x80] = mirror ? (−1)×4 at 0xc5a910 : (1)×4 at 0xc5a8c0 (0x84441d..0x84445e);
  - the outputs are 0x844627 (Tx·s), 0x844651 (Qy·s), 0x844655 (Qz·s).
- **Output:** 0x843050 then copies the values to the pose at the mapped indices, with no further sign.

### 2.5 Into the bone [EXE prior, REPORT-anim-translation E3]

`SklNode::Update` 0x68cf70 for the **written** node m:
- `localT = R_m·(S_m·T')`, `localQ = Q'`;
- `SetHomogeneous` comes from the value's non-homogeneous **name** list (0x690db0), so the mode is the written node's [INFERRED: the list is by name and isn't remapped; every mirrored S1 bone is homogeneous: 0 non-homogeneous bones in 498 skeletal values].

**Size of the difference.** Negating the *local* T.x instead (the naive approach) would be wrong:
- Jesse joint 28→34 in `petraOpensChest`: exact T = (0.001586, −0.000398, 0.371131); naive = (0.001591, −0.000399, 0.372324), off by 1.2 mm.
- Petra 28→34: off by 1.1 mm.
- Skeletons with non-uniform A (Axel, Petra, horses) also have R ≠ identity.

## 3. Census [LOCAL `census.py`, `anm_survey*.py`]

**All S1** (17,838 chores, 718,506 resources): **1,835 mirrored resources** in 1,155 chore files.

| Measure | Count |
|---|---|
| `mFlags` 0x10000 | 1,349 |
| `mFlags` 0x10001 | 486 |
| `.anm` resources (not agent resources, not chores) | all 1,835: 1,832 resolved, plus 3 unresolved handles |
| inside embedded chores | 73 |
| disabled | 126 |
| with a control-animation `absoluteNode` | 200 |
| with a SkeletonPoseValue in the control animation | **0** (the engine's "mirrored SkeletonPose" path never fires in S1) |

- **Distinct anims:** 501. Taking the newest archive copy of each:
  - 450 SPV + 48 CSPK skeletal values;
  - 467 kind-9 root, 297 kind-4 mover, 19 property values;
  - 1 kind-3 value (`skM1_jesseStandA_laugh_add`).
- **Archive copies differ.** Later episodes ship uncompressed SPV copies; Ep101's own copies are CSPK.

**Ep101 episode slice:** **104 mirrored resources in 73 chores** (80 at 0x10000, 24 at 0x10001), 51 distinct anims.
- Taken from the Minecraft101 set: **49 of 49 found are CSPK**, with 21 mover and 47 root values and **no kind-3**.
- `skM1_action_axelPointsToMineCart` and `skM1_mineCraftGMCrouch_bobBack` are not in that set; both are on disabled resources.
- **Agents:** Jesse (≈30), Axel (≈15), Lukas, Olivia, Ivor, Petra, Gabriel, Reuben, Usher, Lydia, GenericMaleFair01/08, and Male/Female (`ui_characterSelect_appearance2/5`).

**Notable examples:**
- `env_forestTreehouse_use_chestA_1` / `chestB_1`: Jesse plays `skM1_action_petraOpensChest` mirrored at priority 246. This is in the playable treehouse.
- `env_theEnd_cs_orderOfTheStone_2`: Gabriel, `skM1_idle_gabrielStandOnDragonSwordInAir`. These two produced the known Ep101 problems.
- The temple apples / cookies cut-scenes (Axel, Lukas): `EatsApple`, `handToChinThinking_add`, `HoldGenericObject`.
- The town-fair hand gestures (`handPointRight_add`, `handCircle*_add`).
- Masked examples, where the mask applies at the written bone: `HoldGenericObject` with {ArmLeft 1, ArmRight −1, …}.

**Treehouse scene slice** (`adv_forestTreehouse`): 103 mirrored resources in 72 chores; it uses the same chore records.

## 4. Implementation (the patch)

1. **`telltale` `skeleton_info.dart`:** `Joint.mirrorBoneIndex` (named, default −1) is read from `mMirrorBoneIndex`.
2. **`tools/mcsm` `slice_job.dart`:** the skeleton writer adds `'mirror': j.mirrorBoneIndex`. The bulk `convert_job` skeleton writer is unchanged.
3. **`mcsm_convert` `anim_convert.dart`:** `_Layer.boneValues`; `keys(..., boneValue: kind == bone)`; the layer extras get `boneValues` when non-empty, and a value that loses a conflict doesn't mark its joint.
4. **`mcsm_chore`:**
   - **New `lib/src/mirror.dart`** (exported):
     - `mirrorStored(v)`: (x, −y, −z, w), (−x, y, z);
     - `storedToLocal(v, ops, {nonHomogeneous: A})`: R·(S·T), or A⊙T;
     - `localToStored`: its inverse (R⁻¹·T/S, or T/A with A = 0 giving 0).
   - **`slice_index.dart`:**
     - `SkeletonJoint.mirror` (optional positional, so existing callers are untouched);
     - `SkeletonData.mirror`: `List<int>?`, null unless every joint has it (an old slice);
     - the loader parses `mirror`.
   - **`clip.dart`:**
     - reads the `boneAnimScale`, pose-layer `nonHomogeneous`, and `boneValues` / `additiveBoneValues` extras;
     - `mirrors(joint, {additive})`;
     - `sampleMirrored(joint, to, t, {additive})`: pose = local → stored with the source's ops (or A) → reflect → `to`'s ops (or A, when `to` is listed); additive = reflect only.
   - **`engine.dart`, clip block:**
     - `mirror = r.flags & 0x10000 ? sk?.mirror : null`;
     - if the resource is mirrored and the skeleton has no map, the *same* problem text as today is reported ("mirrored resource X played unmirrored"), so old slices and the `mcsm_game` known-set test keep passing;
     - per joint: if mirrored and `clip.mirrors`, j = mirror[j] (skip if −1 or out of range) and v = `sampleMirrored(…, sk.joints[j].name, …)`; otherwise the old sample;
     - the mask and weight are read at the written j.
   - **`engine.dart`, SPV block:** same mapping; values go through `mirrorStored`. The homogeneous mode is the written joint's: the joint is homogeneous unless a non-homogeneous `BoneEntry` names it. The problem is still reported when no map exists.
5. **Docs:**
   - `visual.md`: the Skeleton entry's mirror index facts, and the expanded "Mirroring" bullet (scope, addresses, stored-space order, written-bone S/R and mask, INFERRED tag on homogeneity).
   - `narrative.md`: the mirrored-resource bullet under Animation.
   - `episode_m0_data_test.dart`: a comment says the two mirrored-clip problems last only until a reslice.

## 5. Tests (all pass; `dart analyze` clean on every touched package)

**New tests:**
- **`mcsm_chore/test/mirror_test.dart`** (6, synthetic):
  - the reflection;
  - the bone rule and its inverse (S 0.5, R 90°z; non-homogeneous A = (2, 1, 0), where the zero axis inverts to 0);
  - `sampleMirrored` from `arm_L` (S 0.2) onto `arm_R` (S 0.25, R 90°z): stored (1, 0.5, 0) becomes local (−0.125, −0.25, 0), and Q (0, s22, 0, c22) becomes (0, −s22, 0, c22);
  - a non-homogeneous source;
  - additive;
  - `boneValues` not mirrored.
- **`mirror_engine_test.dart`** (6; `SliceFixture` Jesse with `root` self, `arm_L` ↔ `arm_R`, `tail` −1):
  - a mirrored clip writes `arm_R` from `arm_L` under `arm_R`'s S; the root is reflected onto itself; `tail` is dropped and holds rest; `arm_L` holds rest;
  - an unmirrored control;
  - the group mask applies at the written joint (`AG_ArmRight` keeps it; `AG_ArmLeft` keeps nothing);
  - kind-3 joints stay put;
  - an old skeleton reports the problem and plays unmirrored;
  - a mirrored chore SkeletonPose (`mFlags` 0x10010) maps the same way.
- **`mirror_data_test.dart`** (4, `@Tags(['slicedata'])`):
  - Path: `$MCSM_EP101_SLICE`, defaulting to `converted/s1/slices/ep101`. It **skips** with "the Ep101 slice predates skeleton mirror indices (reslice)" until the reslice.
  - Mirror maps across all 122 skeletons: (2709, 987, 1722), symmetric.
  - 7 reference cases (tolerance 2e-5) from `ref.py`, which uses telltale's decode of the **Minecraft101** copy, then reflection, then the target bone's S/R computed from the `.skl`:
    - Petra `toLeftHandHip` 27→33 and 28→34 (non-uniform A);
    - Axel `EatsApple` 28→34 and 33→27;
    - Jesse `petraOpensChest` 28→34: (0.497589, −0.135714, 0.194402, 0.834383) / (0.001586, −0.000398, 0.371131);
    - two additive cases, e.g. `handPointRight_add` 33→27: T (0.602325, 0.166511, −0.000405).
  - `use_chestA_1` at chore time 0.6 s: the engine's Jesse joint `775f87b2…` equals the mirrored clip sample from `4fd69655…` (T.x > 0, where it would be < 0 unmirrored).
  - All 104 mirrored resources in 73 chores play with no "unmirrored" problem.
- **Converter and slicer tests:**
  - `anim_test`: `boneValues` emitted, and absent after a lost conflict;
  - `assets_test`: `mirrorBoneIndex` 0 and −1;
  - `slice_command_test`: the skeleton JSON carries `mirror`; the fixture skeleton now names itself.

**Suite results** on `ws2` (HEAD `1bda9b6` + patch, `MCSM_S1` / `MCSM_S2` set):

| Package | Result |
|---|---|
| telltale | 204 pass |
| mcsm_convert | 115 pass |
| tools/mcsm | 63 pass |
| mcsm_chore | 257 pass + 4 skipped (the 4 mirror data tests, skipped on the un-resliced slice) |
| mcsm_chore on the scratch reslice | 261 pass |
| mcsm_runtime | 56 pass |
| mcsm_audio | 96 pass |
| mcsm_look | 90 pass |
| mcsm_game | 310 pass |
| mcsm_game `episode_m0_data_test` on the scratch reslice | 2 pass |

**Episode test problems, before and after.** With a temporary print:
- on the current slice, the problem set includes both "mirrored resource … played unmirrored" lines;
- on the reslice they are gone, and no new problem appears.

`apps/mcsm_player` (Flutter) was not built. Its API use is unaffected because the changes are additive.

## 6. Reslice: required (skeletons)

The engine change has no effect until `skeletons/*.json` carry `mirror`. There is no skeleton-only option, so it takes a full reslice of each slice, as in its `RESLICE_COMMAND.txt`. For Ep101:
`dart run tools/mcsm/bin/mcsm.dart slice s1 --episode=Minecraft101 --out=/Volumes/external/mcsm-data/converted/s1 --views`
The scratch run took 2 min 44 s.

**Verified scratch reslice:**
- 20,383 converted, 0 failed, 743 unresolved;
- `manifest.json` byte-identical; same file list;
- skeletons differ only by `mirror`;
- 7,081 of 7,082 clip `.glb` files byte-identical; the one exception is `skM0_idle_witherstormStageA`, which gains `boneValues`.

Clips don't need reconverting for Ep101. Reslice the treehouse slice (`adv_forestTreehouse`, 103 mirrored resources including the chest uses) as well.

## 7. Follow-ups

1. Reslice `ep101` and `adv_forestTreehouse`. The mirror data tests then run by default.
2. **Footage check:** Jesse opening the treehouse chests (`use_chestA/B`) should reach with his other arm. Check against the 0–10 min clip if the chest is opened there; not checked.
3. **Lua:** `ControllerSetMirrored`, `PlayAnimation(…, mirrored)` and `PlayAnimationMirrored` set the same bit. Ep101 scripts never call them [LOCAL], so I didn't check how `mcsm_game` binds them.
4. **INFERRED, not traced to the end:**
   - written-node homogeneity (0x690db0's by-name list), which is identical in S1;
   - no mirror inheritance into nested chores (moot in S1);
   - the `PlayAnimation` argument semantics.
5. **`SkeletonPoseCompoundValue` (0x7e4750)** also reads the bit, with a double constant from 0xc42cb8 / 0xc3d7a0. It is not used by S1 data; not traced.
6. **The clip converter's SPV interpolation gap** (REPORT-skeleton-pose-value §6.1) is unchanged. Mirroring commutes with it, so mirrored clips inherit the same small gap.

## Addresses relied on

- **Read here:**
  - 0x6ed1a0: 0x6ed2d2..0x6ed38b, 0x6ed34e;
  - 0x83c200, 0x83c310 (0x83c321, 0x83c385, 0x83c46f..0x83c4cc, 0x83c538, 0x83c601..0x83c623), 0x83c6de..0x83c6f7, 0x83cc44 / 0x83cc7e;
  - 0x843910 (0x84396a..0x843978, 0x843a29..0x843b17, 0x84441d..0x844659, 0x84467d), 0x843710, 0x843600 (0x84367c..0x8436cf), 0x843050;
  - 0x7e4750..0x7e478f;
  - Lua 0x74c8b0 / 0x74c9a8, 0x77a8c0 / 0x77aab0, 0x77abe0 / 0x77ae0f, 0x77aec0 / 0x77b0ea; registration 0xc175d0, 0xc1a7a0..0xc1a7f5; strings 0xc52074, 0xc54d38, 0xc54d48, 0xc54d60;
  - constants 0xc2d028 (−1.0), 0xc2c674 (1.0), 0xc5a8c0 (1.0×4), 0xc5a910 (−1.0×4), 0xc2c7f8;
  - vtables 0xc43e7c (SPV slot 8), 0xc436ec (CSPK slot 8), 0xc570f4 / 0xc57114 (`SkeletonPoseCompoundValue`).
- **From earlier reports:** 0x68d8d0, 0x98d4d0, 0x690db0, 0x68cf70, 0x68c960, 0x692cc0, 0x68d4c0, 0x5bdde0, 0x7df970, 0x569ab0, 0x9ed610 / 0x9ed86d, 0x6ede50.

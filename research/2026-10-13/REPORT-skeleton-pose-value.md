# SkeletonPoseValue in chore resources: research report (2026-10-13)

> **Provenance.** Research subagent report, written from the `GameApp.exe` (S1, PE32) disassembly and checked against S1 chore data. Save as `research/2026-10-13/REPORT-skeleton-pose-value.md`.
> **Tooling.** I reused the earlier disassembly: `full_text.asm` and the `.asm` excerpts in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/`, plus `fn.py` and `pe.py` (copied from `research/2026-10-13/qteicon/`).
> **Scratch.** Everything is in `/Volumes/external/mcsm-data/research/2026-10-13/skelpose/`:
> - `f56b470.asm`, `f56b500.asm`, `f56b0c0.asm`: disassembly excerpts;
> - `xref.py`, `crc.py`: helpers;
> - `survey*.py`, `census.py`, `uses.py`, `abscheck.py`: data censuses;
> - `ref.py`: an independent Python reference of the exe evaluation;
> - `s1all/json/chore/`: all 17,838 S1 chores exported with `mcsm json`;
> - `pkg/mcsm_chore/`: a patched copy of the package, where all tests pass;
> - `skeleton-pose-value.patch`: a git-style patch, and `git apply --check` passes from the repo root.
>
> No repo file was edited.
> **Tags.** [EXE addr] = read in machine code at that address. [EXE prior] = proven in an earlier report, which is cited. [LOCAL] = measured on S1 data. [INFERRED] = a reading that fits the evidence but wasn't traced to the end.

## Answer in one paragraph

A chore `SkeletonPoseValue` is the same class as the uncompressed pose value in `.anm` files:
- vtable 0xc43e5c, `ComputeValue` 0x83c6a0;
- bone-normalised ("stored-space") per-bone Transforms;
- a per-bone tangent mode on every sample.

The chore editor stores it in the control `Animation` of an agent's blocking resource. Every S1 instance has: `mbIsAgentResource`, `mFlags` 0x10, `mPriority` 100000, a null handle, a `contribution` curve and usually an `absoluteNode`. In practice it is a bone pose authored by hand: open chest lids, thrown redstone levers, pistons, book covers, tentacle and grass bends, small neck and spine tweaks on characters.

The exe routes it like any kind-8 skeletal value:
1. `ChoreAgentInst` value add 0x7df970, which applies the per-bone group mask for kind 8;
2. `SkeletonInstance::AddAnimatedValue` 0x690db0, kind 8, into the pose mixer;
3. pose update 0x68e030;
4. `SklNode::Update` 0x68cf70.

It is therefore an **absolute local pose per listed bone**:
- `localQ = Qs`;
- `localT = R·(S·Ts)` (`mFlags` 512 = 0x200 = homogeneous);
- it blends by its resource contribution × bone mask at priority 100000, so it beats the chore's clips on those bones and leaves the other bones alone;
- a bone it stops driving holds its last value.

Interpolation is the SPV rule:
- linear only when **both** samples' tangents are 2;
- a stepped (1) start sample holds;
- every other pair is a uniform Catmull-Rom with the same control points as `KeyframedValue<Transform>`.

This differs from `KeyframedValue<Transform>` in one case: a lo-2/hi-1 pair is a spline, not a slerp.

**Fix:** parse it into a new `SkeletonPoseControl` kept in `ResourceData.poses`, then add one `MixEntry` per bone in `ChoreEngine._gather`. That is about 300 lines with tests. It is scratch-verified: the full `mcsm_chore` suite (223 tests, slice data included) and four new Ep101 data tests pass.

## 1. Format

### 1.1 Binary and meta

- **Serialized layout** [LOCAL, `docs/formats/visual.md` "SkeletonPoseValue (uncompressed, S1)"]:
  ```
  [b]{u64 name; i32 flags}
  [b]{u32 n; n × {u64 bone; u32 flags}}
  [b]{u32 m; m × {f32 time; f32 recip; [b]DCArray<Transform>; [b]DCArray<int>}}
  ```
- **Meta classes** [LOCAL, `packages/telltale/lib/src/meta/types/s1_types.g.dart:263–2082`]:

  | Class | CRC | Members |
  |---|---|---|
  | `SkeletonPoseValue` | 0x2e272e21 | `Baseclass_AnimationValueInterfaceBase` (+0x10 flags), `mBones`, `mSamples` |
  | `SkeletonPoseValue::BoneEntry` | 0xdabd3188 | `mName` Symbol, `mFlags` uint32 |
  | `SkeletonPoseValue::Sample` | 0x73e76855 | `mTime`, `mRecipTimeToNextSample`, `mValues` `DCArray<Transform>`, `mTangents` `DCArray<int>` |

  `packages/telltale` already decodes it, and the SP2a JSON mirror round-trips it. **No converter change is needed.**

### 1.2 The JSON mirror (slice `json/chore/*.chore.json`)

Inside `resources[i].mControlAnimation.$extra.values[]`, with `$extra.types` listing `["SkeletonPoseValue",1,0]` and `valueFlags` / `valueNames` alongside:

```json
{"$type":"SkeletonPoseValue",
 "Baseclass_AnimationValueInterfaceBase":{"mName":{"$sym":"72cd1b7b793305ea","name":"SkeletonPose"},"mFlags":134218240},
 "mBones":[{"$type":"SkeletonPoseValue::BoneEntry","mName":{"$sym":"d9b5611ea60c41c3"},"mFlags":512}],
 "mSamples":[{"$type":"SkeletonPoseValue::Sample","mTime":1.4847874641418457,"mRecipTimeToNextSample":1.0,
   "mValues":[{"$type":"Transform","mRot":[-0.5073846578598022,0,0,0.8617196679115295],"mTrans":[0,0.7893521785736084,-0.6139405965805054]}],
   "mTangents":[1]}]}
```

Two differences from `KeyframedValue<T>` matter to `Control.fromKeyframed`:
- the base sits **directly** under `Baseclass_AnimationValueInterfaceBase`, with no `Baseclass_AnimatedValueInterface<T>` level;
- every sample carries one Transform **and one tangent per bone**.

### 1.3 In memory [EXE]

- **Object** (ctor 0x83cca0, dtor 0x83cd40):

  | Offset | Content |
  |---|---|
  | +0 | vtable 0xc43e5c |
  | +0x8 | `mName` |
  | +0x10 | `mFlags` |
  | +0x18 | `DCArray<BoneEntry>`: vtable 0xc4333c; size +0x1c, data +0x24 |
  | +0x28 | `DCArray<Sample>`: vtable 0xc43394; size +0x2c, data +0x34 |
  | +0x38 / +0x3c | bone-map cache: skeleton pointer, mirror byte |

- **BoneEntry** is 16 bytes: Symbol +0, flags +8, and at +0xc a runtime skeleton index written by 0x83c200.
- **Sample** is 0x28 bytes [EXE 0x83c71a `lea edx,[esi+4*esi]` ×8; dtor 0x83cda0–0x83cdd4]:

  | Offset | Content |
  |---|---|
  | +0 | time |
  | +4 | recip |
  | +8 | `DCArray<Transform>` (vtable 0xc42fdc; size +0xc, data +0x14) |
  | +0x18 | `DCArray<int>` tangents (vtable 0xc359ac; size +0x1c, data +0x24) |

  Each Transform is 32 bytes: Q at +0, T at +0x10.
- **Vtable:** slot 5 = 0x83cea0 (`GetNonHomogeneousNames`), slot 8 = 0x83c6a0 (`ComputeValue`). Read from 0xc43e70 and 0xc43e7c.
- **0x83c280** resets the cache, sets the indices to the identity and recomputes `recip[i] = 1/(t[i+1]−t[i])` when that gap is > 1e-4 (constant 0xc4064c), 0 otherwise; the last sample gets 1.0.
  - No direct call or pointer xref was found. It is INFERRED to be a post-load hook.
  - Every stored recip in S1 chores matches this rule [LOCAL 396/396 Ep101, 0 mismatches S1-wide].

### 1.4 Census [LOCAL]

| Set | Chore files | SPV values |
|---|---|---|
| All S1 (17,838 chores) | 151 | 209 |
| Ep101 trial slice (`episode/ep101`) | 48 | 73 |
| Converted treehouse slice (`model_data_test`) | 45 | |

Across all 209 S1 values:
- Value `mFlags` = 0x8000200: kind 8, homogeneous; no additive (0x10000), no disabled (0x1).
- Resource: `mFlags` 0x10, `mbIsAgentResource`, null `mhObject`, `mPriority` 100000, `mbNoPose` false, enabled, empty `mResourceGroupInclude`, not mirrored.
- 337 of 337 BoneEntries have `mFlags` 512.
- Every sample has exactly one value and one tangent per bone.
- Tangent modes: 2 ×1,472, 1 ×852, 4 ×400, 3 ×99. All four occur, unlike `.anm` SPVs, which use only modes 1 and 2.
- (lo, hi) pairs: (2,2) 1,228, (1,1) 573, (4,4) 218, (4,1) 86, (1,4) 66, (3,3) 60, (2,4) 53, (2,1) 51, (4,2) 44, (1,2) 43, plus smaller counts.
- 75 values have a single sample (a constant pose). 134 have several.
- Every value sits beside a `contribution` `KeyframedValue<float>`; 143 of them start at (−1, 1.0) stepped. Some fade or switch, for example GolemPatrol 1 → 0 → 1.
- Kind-3 `KeyframedValue<Transform>` controls named after bones (`head`, `root`) also appear on these resources, with flags 0x3080300. All 13 in Ep101 are **empty**.

### 1.5 `mFlags` 512 on a BoneEntry

0x200 means **homogeneous**:
- `GetNonHomogeneousNames` 0x83cea0 collects the bones *without* 0x200 [EXE prior, REPORT-anim-translation E3].
- `AddAnimatedValue` 0x690db0 calls `SklNode::SetHomogeneous(h = bone ∉ set)` 0x68c790.
- With h true, the bone keeps S = |mLocalPos| (1 under 1e-6) and the rotation adjust R from 0x692cc0 / 0x68d4c0.
- With h false (never the case in S1 chores), S = mAnimTranslationScale per axis and R = identity.

The value-level 0x200 is not read for SPVs.

## 2. How GameApp.exe applies it

### 2.1 Routing [EXE prior + EXE]

1. The chore resource's control animation values go to `ChoreAgentInst` 0x7df970 (meta-op 3 on the Animation).
   - Time, contribution and additive only bind the controller. Kind 7 is dropped (0x7dfa8d).
   - **Kind 8 with a non-empty include takes the per-bone mask branch** (`cmp ecx,0x8000000` at 0x7dfffb). No S1 chore SPV has an include.
2. The value enters the agent instance's per-name mixer (name `SkeletonPose`, kind 8), under the resource controller: priority = `mPriority` 100000, contribution = the `contribution` curve.
3. Those mixers reach the agent's skeleton under the chore controller (0x95fae0) [prior].
4. `SkeletonInstance::AddAnimatedValue` 0x690db0, kind 8: SetHomogeneous on every node, then into the **pose mixer +0x40** [prior].
5. Each frame, 0x68e030 runs `AnimationMixer<SkeletonPose>::ComputeValue` 0x9e72c0, then `SklNode::Update` per bone (0x68cf70, or 0x68c960 when an additive layer is present) [prior].

The SPV is time-synced: the resource has no `Time` curve, so it is evaluated at the owning chore's time (0x5fc4a0) [prior, narrative.md]. Sample times are therefore chore times.

### 2.2 Evaluation, `SkeletonPoseValue::ComputeValue` 0x83c6a0 [EXE]

Arguments are `(out, controller, t, float* w_perBone)`.

```
if nSamples == 0: return                                    // 0x83c6d3
mirror = (controller+0x2c >> 27) & 1                        // 0x83c6de..0x83c6ed
map bones → skeleton indices (0x83c200: 0x68d8d0 by Symbol;
    mirrored → Entry.mMirrorBoneIndex (+0x20); cached per (skeleton, mirror))
if s[0].time > t or n == 1: emit(s[0].values)               // 0x83c703..0x83c714 → 0x83cc6f
if t >= s[n-1].time:        emit(s[n-1].values)             // 0x83c71d..0x83c734
lo = 0, hi = n-1; while hi-lo > 1: mid = (lo+hi)>>1; (t >= s[mid].time ? lo : hi) = mid   // 0x83c739..0x83c75e
u = (t - s[lo].time) * s[lo].recip                          // 0x83c786..0x83c79b
for bone i < s[hi].values.size:                             // 0x83c7c2, 0x83cc27
  A = s[lo].values[i], B = s[hi].values[i]; lt = s[lo].tangents[i], ht = s[hi].tangents[i]
  if lt == 2 and ht == 2:                                   // 0x83c819..0x83c826
     Q = slerp(A.q, B.q, u) (0x675b10); T = A.t + (B.t − A.t)·u        // 0x83c82c..0x83c8ef
  elif lt == 1: (Q,T) = A                                   // 0x83c8f9..0x83c92c
  else:                                                     // spline
     p0 = lt==4 ? B : lt==3 ? (hi−2 ≥ 0 ? s[lo−1] : A) : reflect(A about B)   // 0x83c971..0x83ca81
     p3 = ht==4 ? A : ht==3 ? (hi+1 < n ? s[hi+1] : B) : reflect(B about A)   // 0x83cab2..0x83cbba
        reflect(a about b) = (slerp(b.q, a.q, 2.0), b.t + (a.t − b.t)·2.0)   // const 2.0 @ 0xc33ce4
     0x56b470(p0, A, B, p3): quats copied (0x56b0c0); T coefficients via 0x56ad80
     0x56b500(u): T = Horner cubic with u clamped to [0,1]; Q = 0x677420 nlerp pyramid (raw u)
emit(temp)                                                  // 0x83cc44 → 0x83c310
```

- The cubic coefficients are a = −½p0+1.5p1−1.5p2+½p3, b = p0−2.5p1+2p2−½p3, c = −½p0+½p2, d = p1 (0x56ad80 [prior, REPORT-transform-values §1]).
- The pyramid is A1 = nlerp(q0,q1,u+1), A2 = nlerp(q1,q2,u), A3 = nlerp(q2,q3,u−1); B1 = nlerp(A1,A2,(u+1)/2), B2 = nlerp(A2,A3,u/2); result = nlerp(B1,B2,u) [prior].
- Because u = (t − t_lo)·recip with t_lo ≤ t < t_hi, u stays in [0,1); a gap of ≤ 1e-4 gives recip 0 and u = 0. The clamp asymmetry therefore never matters.

**Compared with `KeyframedValue<Transform>` 0x5bdde0:**
- KeyframedValue<Transform> is linear when lo = 2 and hi ∈ {1, 2}. The SPV is linear only when both are 2.
- A lo-2/hi-1 pair in an SPV is a spline with reflected ends. T comes out exactly linear, because Catmull-Rom with reflected end points is a straight line. Q comes out slightly off the slerp: 0.186 vs 0.195 on a 90° pair at u = .25.
- Everything else matches.

### 2.3 Output, 0x83c310 [EXE]

- **Normalise Q:** if |q|² − 1e-20 < 0, Q becomes the identity (0xc2d460) (0x83c3ca..0x83c446).
- **Mirror:** negate T.x, Q.y and Q.z (sign −1.0 from 0xc2d028).
- **Bone indices:** a bone whose skeleton index is −1 is skipped (0x83c37c additive, 0x83c52f main).
- **Non-additive:** `SkeletonPose::SetBone` 0x98d4d0 into out+0 (0x83c623). Then out.weights[bone] = w[bone], and the weights are summed. out+0x18 = 1 when the sum ≥ boneCount − 1e-6 (full), or 2 when it is > 1e-6 (partial) (0x83c62e..0x83c68d).
- **Additive** (value flag 0x10000, never set in S1 chores): Q = slerp(identity 0xd894c4, Q, w) (0x675830) and T ·= w, written into out+4; out+0x18 = 0 (0x83c349..0x83c4f5).
- **Weights:** w is a **per-bone array indexed by skeleton index** (`movss xmm0,[eax+4*ebx]` at 0x83c385 and 0x83c538). That is how the bone mask and contribution arrive.

### 2.4 Into the bone [EXE prior, REPORT-anim-translation E3]

`SklNode::Update` 0x68cf70:
- T = cur.T + (Ts − cur.T)·w;
- Q = Qs if w > 0.999999 (0xc43f98), else nlerp from current;
- then the local transform is written: **localQ = Q, localT = R·(S ⊙ T)**.

Consequences:
- A bone the value drives at full weight is replaced: the pose is **absolute**, not a delta.
- Bones it doesn't list aren't touched.
- When the chore ends, the bone **holds** its last transform (SklNode "current").

The engine already models these consequences: `_current` in `engine.dart`.

### 2.5 Same path as CompressedSkeletonPoseKeys and .anm SPVs?

**Yes.**
- `.anm` SPVs use this exact class and function.
- CSPK (0x843910) ends in 0x843050, which has the same contribution, additive and mirror split.
- All three are kind-8 pose-mixer values with the same S/R application.

Kind-9 root and kind-3 bone `KeyframedValue<Transform>` values use 0x5bdde0's interpolation, but the same SklNode application (0x690db0 sends kind 3 to the pose mixer and kind 9 to the root mixer).

### 2.6 Data check: absolute, bone-normalised [LOCAL `abscheck.py`, Ep101, 712 samples on non-zero-length bones]

- |S·Ts − mLocalPos|: median **8.2e-10**, p95 0.028, max 0.56. The tail is authored slides, for example on Axel's spine.
- The chest lid's Ts = (0, 0.7894, −0.6139) is the unit direction of the rest offset (0, 0.5625, −0.4375), length 0.7126.
- Zero-length bones (switch `lever`) store T = 0 and get S = 1.
- The angle between Qs and the rest Q has a median of 16.5° and a maximum of 170°. Qs is a full rotation.

## 3. What the chores use it for [LOCAL; bone names resolved by CRC64]

| Agents (S1 count) | Bones | Effect |
|---|---|---|
| obj_chestDoubleA/…ForestStage*/Badlands/chestA (≈50) | `lid` | lid held open: the competition blocker 61°, cs_competition_1 90.9°, open/close across GolemPatrol |
| obj_switchRedstone*, obj_lever* (≈40) | `lever` | lever thrown (use_switch: 0 → −67.6° on a flat 4/4 ease) |
| obj_piston (30), obj_bookOpenable/Enchanting, obj_doorHarper, redstone machines, grinder, crafting table | various | mechanism poses |
| obj_tentacleWitherstorm, skM0_witherstormStageB, obj_witherstormStageD* | `tentacle1..19`, `head`, `root` | tentacle bends |
| obj_grassTallA_reuben* | 1 bone | grass rustle (smooth mode 3) |
| Axel (spine1–4, neck, arm_L/R), Olivia/Reuben/Jesse/Enderman (`neck`), Jesse/Lukas (`root`), EnderDragon (`jaw`) | | posture adjustments (`*_headAdjust`) |

The failing Ep101 chores are those in §1.4. Treehouse chores have none.

**Footage:** the clips on the drive (`reference/footage`: 0–10 min, 1580–1652 s, 1975–2050 s, 3028–3058 s, 4615–4640 s) don't show the ForestStage competition chests, the temple switches or the backstage chests. The 0–10 min clip ends at the start of the forest walk. So the result can't be checked against footage yet. Grabbing the competition (≈ 10–25 min) would allow it. Without this fix, those lids render closed, at rest Q = identity.

## 4. Proposed implementation (scratch-verified)

The patch is `/Volumes/external/mcsm-data/research/2026-10-13/skelpose/skeleton-pose-value.patch`. Apply it with `git apply` from the repo root; it touches only `packages/mcsm_chore`.

1. **New `lib/src/skeleton_pose.dart`** (exported from `mcsm_chore.dart`):
   - `SkeletonPoseControl.fromJson` parses crc, name, flags (`kind`, `additive`, `disabled`), `bones: List<PoseBone(crc, flags; homogeneous = flags & 0x200)>` and `samples: List<PoseSample(time, recip, values[(rotation, translation)], tangents)>`.
   - Sizes are validated per sample.
   - `sample(t)` implements §2.2 exactly, then normalises Q. It reuses `quat.dart` (`qslerp` = 0x675b10, `qcatmullRom` = 0x677420, `qnormalize`) and adds a `_cr` helper with the 0x56ad80 coefficients.
   - It returns stored-space (Q, T) per bone, or null when there are no samples.
2. **`model.dart`:**
   - `ResourceData` gains `final List<SkeletonPoseControl> poses` (default `const []`).
   - `_resource` diverts `$type == 'SkeletonPoseValue'` values into it before `Control.fromKeyframed`.
   - `controls` is left unchanged, so the audio bridge, `mcsm_game` style/nav_cam/session and the rest API are untouched.
   - `CompressedPathBlockingValue` still throws: that is the separate 19-chore blocker.
3. **`slice_index.dart`:** `SkeletonData.indexOfSymbol(crc)` matches 16-hex joint names directly and plain names by `symbolOf`. BoneEntries are Symbols.
4. **`engine.dart` `_gather`:** after the control loop, when `sk != null && !gm.drop`, for each non-disabled pose:
   - report a problem if the resource is mirrored (`r.flags & 0x10000`, the existing clip convention);
   - `vals = p.sample(b.time)`;
   - per bone: j = `indexOfSymbol` (skip if null, as with index −1); mask mw;
   - value = additive ? the stored delta : homogeneous ? (Q, R·(S·Ts)) via `sk.jointOps[j]` : (Q, A ⊙ Ts);
   - `layer.joint(j).add(MixEntry(v, priority: rc.priority, weight: w*mw, additiveMix: b.additiveMix, additive: p.additive))`.

   From there the existing mixer, `_finish` hold, nesting and priority code does the rest.
5. **`testing/chore_json.dart`:**
   - new `skeletonPose(bones, [(t, [(rot, trans)], [tangent])], {flags = 0x8000200, boneFlags = 0x200})`, which fills recip by the 0x83c280 rule;
   - `control()` now reads `valueNames` from either base shape.
6. **`test/model_data_test.dart`:** the unmodelled map becomes `{'CompressedPathBlockingValue': 19}`, `ResourceKind.other` 9 → 10, embedded chores 173 → 184. These are the counts the 45 now-loading chores add.

## 5. Tests (all pass in scratch; `dart analyze` is clean)

- **`test/skeleton_pose_test.dart`** (synthetic, 11 tests). Expected values come from the independent Python `ref.py`. A = (identity, (0,1,0)), B = (90° about X, (0,0,1)), times 0 and 1, sampled at u = .25:

  | Case | Expected Q | Expected T |
  |---|---|---|
  | 2/2 (slerp) | (0.195090, 0, 0, 0.980785) | (0, .75, .25) |
  | 4/4 | (0.117312, 0, 0, 0.993095) | (0, .84375, .15625) |
  | 2/1 | (0.186106, 0, 0, 0.982530) | (0, .75, .25) |
  | 2/4 | (0.207762, 0, 0, 0.978179) | (0, .703125, .296875) |

  The other tests cover:
  - parsing;
  - holding at both ends;
  - 1/x stepping;
  - mode 3 with neighbours: at t 0.5 Q (0.402049, −0.034998, 0, 0.914949), T (−.0625, .5, .5625);
  - duplicate times (recip 0; the later sample from its time);
  - output normalisation;
  - `poses` kept apart from `controls`.
- **`test/skeleton_pose_engine_test.dart`** (`SliceFixture`; Jesse's head has S = 0.5):
  - the pose is absolute: Q replaced, T = 0.5·Ts;
  - priority 100000 beats a priority-100 clip on `head` only, with `root` keeping the clip's x = 7;
  - contribution 0.5 blends to (3.5, 0, 0.25);
  - bones the skeleton lacks are skipped.
- **`test/skeleton_pose_data_test.dart`** (`@Tags(['slicedata'])`; `$MCSM_EP101_SLICE`, defaulting to the pristine trial slice `research/2026-10-13/episode/ep101/slices/adv_forestTreehouse`):
  1. all 48 SPV chore files load: 73 values, all kind 8, blocking, 100000, homogeneous;
  2. `env_forestStage_cs_competition_1` at t = 3: obj_chestDoubleForestStageD lid (`d9b5611ea60c41c3`) local = Q (−0.712790, 0, 0, 0.701377), T (0, 0.5625, −0.4375);
  3. `env_templeHubInterior_use_switch1_1` at t = 0.70: lever (`5caeccb4ad9366dc`) Q (−0.114238, 0, 0, 0.993453). That is 13.1° eased; linear would give 19.3°.
  4. `env_wildernessTile_cs_portalRoom_1` resource 35 (tentacle, mixed 4/3/1/2), stored:
     - t = 27.6: bone 0 Q (0.282126, 0.082920, 0.025151, 0.955456); bone 2 holds (stepped) at 0.114252;
     - t = 28.0: bone 0 Q (0.215005, …, 0.973213).

  Tolerance is 2e-5 (the exe works in float32; we work in double).

## 6. Side findings and follow-ups

1. **The `.anm` clip converter diverges from 0x83c6a0.** `visual.md` "Open → Interpolation" says mode 1 was "untraced; clips play these LINEAR". It is now traced:
   - a mode-1 **lo** sample **holds** until the next sample (1,275 mid-clip S1 SPV samples);
   - a lo-2/hi-1 final segment (the 6,087 last-key mode-1 cases) is a reflected-end spline: T is identical, Q differs slightly.

   The effect is small (single-frame holds at 30 fps), but it is a fidelity gap. Update `visual.md` and consider STEP/baked segments in SP2c.
2. **`docs/formats/narrative.md` value-kinds table:** add kind 8, a SkeletonPose on blocking resources going to the skeleton pose mixer at the resource priority (100000). Note the SPV linear rule (both tangents 2) beside the `KeyframedValue<Transform>` rule.
3. **Kind-3 bone `KeyframedValue<Transform>` controls** (flags 0x3080300) are ignored by `_gather`. Every one in Ep101 is empty, so nothing is lost now; a populated one would need the same per-bone path (0x690db0 kind 3).
4. **Restore the trial data:** after the fix lands, put back `fs/` and `thfs/` chore JSON from `*.json.orig` (`strip_pose.py` patched 96 records).
5. **Still crashing:** the 19 `CompressedPathBlockingValue` chores are the next blocker of the same kind.
6. **Not traced:** who calls 0x83c280. The stored recips already match its rule.

## Addresses relied on

- **Read here:**
  - 0x83c6a0, 0x83c200, 0x83c280, 0x83c310, 0x83cca0, 0x83cd40, 0x83c1a0;
  - vtable 0xc43e5c (slots 5 and 8 at 0xc43e70 and 0xc43e7c);
  - 0x56b470, 0x56b0c0, 0x56b500;
  - 0x7dfffb (kind-8 include branch in 0x7df970);
  - constants: 0xc33ce4 = 2.0, 0xc2c674 = 1.0, 0xc2d028 = −1.0, 0xc2d460 = 1e-20, 0xc4064c = 1e-4, 0xc33cb0 = 1e-6, 0xc43f98 = 0.999999.
- **From earlier reports:**
  - 0x675b10, 0x675830, 0x677420, 0x56ad80, 0x5bdde0 (REPORT-transform-values);
  - 0x68d8d0, 0x98d4d0, 0x690db0, 0x83cea0, 0x68c790, 0x692cc0, 0x68d4c0, 0x68e030, 0x68cf70, 0x68c960, 0x9e72c0, 0x843910, 0x843050 (REPORT-anim-translation);
  - 0x7df970, 0x7dfa8d, 0x95fae0, 0x6b3710, 0x5fc4a0 (REPORT-chores, REPORT-mouth-mixing, narrative.md);
  - 0xd894c4 (identity quaternion);
  - 0x7dc310 (lazy fix-up on flag 0x8000, called at 0x83c342).
- **Seen as call targets only:** 0x481730 (Transform copy, INFERRED from use), 0x559cf0 / 0x559f00 / 0x559d40 (temporary buffer).

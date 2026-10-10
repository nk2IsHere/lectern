# Animation bone translation scale: research report (2026-10-10)

> **Provenance.** This is a research agent's report, written from `GameApp.exe` (S1, PE32) machine code and checked against S1 game data. The converter rules were folded into `docs/formats/visual.md` ("Animation → bone transforms"), which is the authoritative copy.
>
> Scripts are in `research/2026-10-10/visual/anim_scale_*.py`. They read game files through the research readers in that folder (`cli.py`, `anm.py`, `cspk1.py`, `skl_s1.py`), which stream them through the compiled `mcsm cat`. Disassembly excerpts, the full `.text` listing and the sweep outputs are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/`.
>
> Tags: **[EXE addr]** means read from `GameApp.exe` machine code at that address. **[LOCAL]** means measured on S1 game data.

## Answer in one paragraph

A skeletal animation stores each bone's local transform in a bone-normalised space. The engine applies the per-bone scale after evaluating and mixing every animation, when it writes a bone's scene-node local transform. The rule is `T_local = R_b · (S_b · T_mixed)` and `Q_local = Q_mixed`:
- `S_b = |mLocalPos|` when that length is greater than 1e-6, and 1 otherwise. It is a uniform scalar, not per-axis.
- `R_b` is a fixed per-bone rotation. It turns the direction `normalize(mLocalPos / mAnimTranslationScale)` onto `normalize(mLocalPos)`. It is the identity when `mAnimTranslationScale` is uniform, which covers 284 of the 314 S1 skeletons, Jesse's among them.
- Zero-length bones such as Jesse's eyes therefore use the stored translation unscaled (multiplied by 1, not 0).

The stored pose is absolute, not a delta: at full weight it replaces the rest local transform, rotation included. Additive animations are a separate layer, composed in the normalised space before the scale. All of this holds for uncompressed `SkeletonPoseValue`, `CompressedSkeletonPoseKeys` and root `KeyframedValue<Transform>` (value kind 9). Mover values (kind 4) never reach the skeleton.

## Method

1. Disassembled `.text` in full with Xcode `llvm-objdump`. The listing is off-repo.
2. Found vtables from RTTI (`anim_scale_rtti.py`), string cross-references (`anim_scale_xref.py`) and pattern scans over function bodies (`anim_scale_funcscan.py`). Printed excerpts with `anim_scale_dis.py`.
3. Started from `CompressedSkeletonPoseKeys::ComputeValue` (0x843910) and `SkeletonPoseValue::ComputeValue` (vtable slot 8). Followed their output into the `SkeletonPose` buffer and from there to its consumer, `SkeletonInstance`.
4. Found where `Skeleton::Entry` gets its non-serialised runtime fields. The meta member table names `mBoneLength`, which is flagged as not serialised.
5. Read the in-memory field offsets from the meta member registration [EXE 0x4e1e80–0x4e21a0].
6. Cross-checked every conclusion on data:
   - 30 random Jesse-rig animations (19 SPV, 11 CSPK; 1,811 frames);
   - the Jesse eye animations and eye meshes;
   - Axel, Petra, horse and cow animations, whose skeletons have non-uniform `mAnimTranslationScale`;
   - every S1 skeleton (314);
   - every S1 animation (26,083) for the value flags.

## Evidence: the code path

### E1. Where the scale is *not* applied: evaluation and mixing

| Address | Function | What it does |
|---|---|---|
| 0x83c6a0 | `SkeletonPoseValue::ComputeValue` (vtable 0xc43e5c, slot 8) [EXE] | Binary-searches the samples. Interpolates translation linearly (and with spline modes for tangent modes 3 and 4) and rotation with 0x675b10. Writes raw stored values to a temporary array of 32-byte Transforms, then calls 0x83c310. No skeleton data is read. |
| 0x83c200 | SPV bone map [EXE] | Maps each `BoneEntry` (16 bytes: symbol, u32 flags, skeleton index) to a skeleton index with 0x68d8d0. When the controller is mirrored, it maps to `Entry.mMirrorBoneIndex` (Entry+0x20) instead. |
| 0x83c310 | SPV pose output [EXE] | Normalises Q. Mirrored: negates T.x, Q.y and Q.z. **Additive values** (value flag 0x10000): Q = slerp(identity, Q, w) (0x675830), T = T·w, written to the additive pose (`out+4`). **Otherwise:** writes (Q, T) to the main pose (`out+0`) with 0x98d4d0 and stores the contribution w per bone. No bone length is involved. |
| 0x843910 | `CompressedSkeletonPoseKeys::ComputeValue` (vtable 0xc436cc, slot 8) [EXE] | SoA decode and lerp/nlerp, then 0x843050, which is the same contribution and additive split as 0x83c310. It reads `Entry` only for the mirror index (`imul 0xe8`, +0x20). |
| 0x98d4d0 | `SkeletonPose::SetBone` [EXE] | SoA store: 4-bone groups of 28 floats (tx[4] ty[4] tz[4] qx[4] qy[4] qz[4] qw[4]). |
| 0x9e72c0 | `AnimationMixer<SkeletonPose>::ComputeValue` (vtable 0xc5958c, slot 8) [EXE] | Mixes the pose buffers (SoA). It never indexes skeleton entries: the only 0xe0/0xe8 hits are stack offsets. |

So every pose value hands the mixer **stored-space** translations [EXE above].

### E2. Skeleton load: `mBoneLength` and the rotation adjust (`Skeleton` runtime data, 0x692cc0)

The meta table registers these `Skeleton::Entry` members (entry size 0xe8) [EXE 0x4e1e80–0x4e21a0]:

| Offset | Member |
|---|---|
| +0x10 | mParentIndex |
| +0x20 | mMirrorBoneIndex |
| **+0x24** | **mBoneLength** (member flag 1: not serialised; matches the file layout) |
| +0x44 | mLocalPos |
| +0x50 | mLocalQuat |
| +0x60 | mRestXform |
| +0x80 | mGlobalTranslationScale |
| +0x8c | mLocalTranslationScale |
| +0x98 | mAnimTranslationScale |
| +0xa4 | mResourceGroupMembership |
| +0xb8 | mConstraints |
| +0xe0 | mFlags |

The unregistered runtime fields at +0x28 (Vector3) and +0x34 (Quaternion) are written by 0x692cc0.

0x692cc0 runs once per Skeleton (guarded by a bool at Skeleton+0). It is called from 0x694780, the SkeletonInstance setup, before the instance's nodes are built (0x691de0), and from 0x694410 [EXE 0x69489e, 0x694943, 0x6944a7]. It does the following:

1. Builds a temporary instance and computes each bone's global rest transform. Writes it to `mRestXform` [EXE 0x6930f0–0x693148].
2. Computes `mBoneLength = sqrt(x² + y² + z²)` of `mLocalPos`, with no epsilon [EXE 0x69314e–0x693182].
3. Takes `n` = the bone's local offset in parent space (from the global rest, which equals `mLocalPos`), normalised.
   - Computes `m = normalize(n / mAnimTranslationScale)` (per-axis divide) [EXE 0x693698–0x6936bb].
   - If `n·m < 1`, it builds `R = (axis·sin(θ/2), cos(θ/2))` normalised, with `axis = normalize(m × n)` and `θ = acos(n·m)`. The calls are CRT SSE2 `acosf` 0xb56196, `sinf` 0xb50782 and `cosf` 0xb5062b.
   - Stores R at Entry+0x34 [EXE 0x693643–0x6938fc].

   R rotates `m` onto `n`. When `mAnimTranslationScale` is uniform, `m = n` and R is skipped. A skipped R leaves the vector unchanged under 0x675a00 whether Entry+0x34 holds the identity or zeros. (Which of the two the Entry constructor writes was not traced.)

### E3. Instance build and per-frame application (the scale itself)

| Address | Function | What it does |
|---|---|---|
| 0x68d4c0 | `SklNode::Init(node, entry, …)` (called from 0x691de0 per bone) [EXE] | Scene-node local T = `mLocalPos`, local Q = `mLocalQuat`, node+0x20 = `mRestXform`. **If `mBoneLength > 1e-6`** (`comiss` vs 1e-6 at 0xc33cb0, then `jbe`): node scale S (+0x40/+0x44/+0x48) = (L, L, L) and node rotation adjust R (+0x4c) = Entry+0x34. **Else:** S = (1, 1, 1) and R = identity (0, 0, 0, 1) [EXE 0x68d5ed–0x68d64d]. Then node "current" (+0x00 Q, +0x10 T) = (`mLocalQuat`, conj(R)·(`mLocalPos` / S)), the rest pose expressed in stored space [EXE 0x68d652–0x68d744]. |
| 0x694410 | Node re-sync from skeleton [EXE 0x69464d–0x694745] | The same S/R choice with the same 1e-6 threshold. It also copies `Entry.mFlags` into the node flags [EXE 0x69461a]. |
| 0x68c790 | `SklNode::SetHomogeneous(bool h, const Vector3* animScale)` (called from 0x690db0) [EXE] | **h = true:** sets node flag 8 and keeps S and R from Init; current.T = conj(R)·(restT / S). **h = false:** sets node flag 4, S = `mAnimTranslationScale` (per-axis), R = identity, current.T = restT / S. If a node already has the other flag, it raises an error state (globals +0x107c = 2) and refuses the value. This matches the string "Attempt to mix homogenous and non homogenous data in skeleton for bone %s". Flags 4 and 8 are only reset on node (re)init [EXE 0x68d48c, 0x692336, 0x69461a]. |
| 0x690db0 | `SkeletonInstance::AddAnimatedValue` [EXE] | **Kind 8 (skeleton pose):** collects the value's "non-homogeneous names" (vtable slot 5), then calls SetHomogeneous(name ∉ set, &Entry.mAnimTranslationScale) for **every** node. **Kinds 3 and 9:** h = value flag 0x200; the bone is looked up by name; kind 9 goes to the root mixer (+0x44), kind 3 to the pose mixer (+0x40). **Any other kind (4 = mover):** returns false, so the value is never applied to a bone [EXE 0x69100b–0x691013]. |
| 0x83cea0 | `SkeletonPoseValue::GetNonHomogeneousNames` (slot 5) [EXE] | Adds every `BoneEntry` whose flags lack 0x200. |
| 0x7dc520 | `AnimationValueInterfaceBase::GetNonHomogeneousNames` (default slot 5; CSPK uses it) [EXE] | Adds the value's own name if its flags (+0x10) lack 0x200. |
| 0x68e030 | `SkeletonInstance` pose update [EXE] | Pose mixer (+0x40, named "SkeletonPose") → `ComputeValue(&pose, …)` via vtable +0x20. Then, per bone i: `SklNode::Update(pose[i], additive[i], w_i, w_i, arg)`. Uses 0x68c960 when the mixer has the additive flag 0x10000, otherwise 0x68cf70. |
| 0x693a10 | Root update [EXE 0x693adf–0x693c90] | Root mixer (+0x44, named "RootNodeSkeletonPose", `AnimationMixer<Transform>`) → `SklNode[0].Update` with 0x68c960, the same function. |
| **0x68cf70** | **`SklNode::Update` (no additive layer)** [EXE] | T = cur.T + (value.T − cur.T)·wT. Q = value.Q if wQ > 0.999999 (0xc43f98); otherwise nlerp from cur.Q (node flag 2, set at construction 0x68d48c) or from the identity, with a hemisphere check. Stores (Q, T) as the new current. **Then** writes the scene-node local transform: **localQ = Q, localT = R·(S ⊙ T)** (`mulss` by +0x40/+0x44/+0x48, then 0x675a00 with R at +0x4c) [EXE 0x68d340–0x68d3e4]. |
| **0x68c960** | **`SklNode::Update` (with additive layer)** [EXE] | Same blend. Then T₂ = T + Q·T_add (0x675a00) and Q₂ = Q ⊗ Q_add (Hamilton) [EXE 0x68cd42–0x68ce4a]. **Then** localQ = Q₂, localT = R·(S ⊙ T₂) [EXE 0x68ce59–0x68cf10]. |
| 0x675a00 | `Vector3 = Quaternion * Vector3` [EXE] | v + w·t + u×t with t = 2·(u×v); a standard rotation. |

## Evidence: data cross-checks [LOCAL]

### E4. Skeleton data (all 314 S1 skeletons, 7,834 bones; `anim_scale_skl_sweep.py`, `anim_scale_skl_ats.py`, `anim_scale_skl_prod.py`)

- **Zero-length bones:** 417 bones in 273 skeletons have |mLocalPos| ≤ 1e-6, mostly object roots at the origin. Only one bone in all of S1 lies between 1e-6 and 1e-3, so the threshold is never borderline.
- **Jesse** (`skM1_jesse.skl`, 53 bones): the zero-length joints are **eye_L** (0x421c9fdeb783c8fc, index 47) and **eye_R** (0x7a958e3966711554, index 49), children of eyePivot_L/R. All three of his scale vectors are (1, 1, 1).
- **The translation scales are not always 1.** 30 skeletons have non-unit `mAnimTranslationScale`; 26 of them non-uniform. Examples:
  - Axel, Em, Slab, Bouncer, Usher, the gladiators: (1.1, 0.911, 1.1);
  - Petra, Gabriel, Otis, castleGuardCaptain: (1.0, 1.17, 1.0);
  - horses and donkey: 2.105 on some bones, non-uniform on others;
  - also cow, pig, sheep, cat, ocelot, polar bear, iron golem, skeleton;
  - chick, cave spider and baby zombie: mostly uniform 0.5.
- `mAnimTranslationScale = mGlobalTranslationScale ⊙ mLocalTranslationScale` holds on 7,834 of 7,834 bones. The traced runtime path reads only `mAnimTranslationScale` (Entry+0x98).

### E5. Jesse animations, the engine rule against the alternatives (`anim_scale_check.py`, `anim_scale_perbone.py`, `anim_scale_check2.py`; 30 random Jesse-rig anims: 19 SPV, 11 CSPK, 1,811 frames)

| Check | Engine rule: T = S·Ts, Q = Qs | Alternative | Verdict |
|---|---|---|---|
| \|Ts\| on bones that keep their length (legs, knees, ankles, spine, arms, elbows, wrists, neck) | 0.9994–1.0002, direction within 0.27° of `mLocalPos` | | Stored T is a unit vector along the rest offset |
| Off-axis rest offsets (pelvis, leg_L, leg_R, neck2; 7,244 samples): \|T − mLocalPos\| | scalar length: median 2.8e-6, max 6.2e-4 | per-axis \|P_k\|: median 0.007, max 0.008 | **Scalar**, not per-axis |
| Global bone-length error | median 0.47 (from sliding helper bones, see note) | no scale: median 55× | |
| Head joint height above the lowest heel | median **1.455** (p95 1.539; bind 1.54) | no scale: 11.1 | |
| Lowest heel y in agent space | median **−0.001** (p5 −0.018). Feet on the floor, which needs root S = 0.769 | | Holds for SPV (−0.0015) and CSPK (−0.0015) alike |
| Bones with non-identity rest rotation (shoulders: 90° about Y; kneeCornerBack: 180°) | angle(Qs, Q_rest) median **0.1°** (n = 7,244) | angle(Qs, identity) median 152.8° | **Q is the full local rotation**, not a delta |
| Root ("hips"): rest Q = identity | stored Q is 12.4° from rest at the median, 115.3° at most. Absolute and delta coincide on this bone, so the shoulder test is the one that decides | | |

Note on the bone-length row: helper bones (pelvisFront/Back*, kneeCorner*, shoulder, the four elbow helpers, head) really do translate. Their |Ts| ranges from 0.17 to 3.9 and their direction moves. That is authored squash and slide in the normalised space, not a rule error.

### E6. Zero-length bones (`anim_scale_eyes.py`, `anim_scale_zero.py`)

- `jesse_eyes_lookRightLeft.anm` and its `_add` variant animate **only** eye_L and eye_R. The rotation is the identity throughout; T.x sweeps −0.075 → +0.075, with y = z = 0. `jesse_eyes_lookDownUp.anm` sweeps T.y −0.0425 → +0.062. Multiplying by 0 would turn these animations into no-ops. The engine multiplies by 1.
- The magnitudes fit the eye mesh. `skM1_jesse_eyes.d3dmesh` gives each eye a 0.063 × 0.063 quad at z 0.252, centred on eyePivot (x ±0.123, y 1.789). The head is 0.502 wide, i.e. 8 Minecraft pixels of 0.063, and the eyelid strip spans x 0.063–0.188. A shift of ±0.075 is about one Minecraft pixel of pupil travel.
- In the 30 body animations, the eye bones have \|Ts\| ≤ 0.026 with identity rotation.
- Object roots at the origin get unscaled translation too. Example: `obj_bookOpenable_skM1_action_jesseWithInvitationHitByZombie.anm` moves the book root by up to 0.145.

### E7. Non-uniform `mAnimTranslationScale`: the rotation adjust R (`anim_scale_ats_check.py`)

These counts include only bone-frames whose |Ts| = 1, i.e. frames where the bone keeps its length.

| Skeleton | Anims | \|R·(L·Ts) − mLocalPos\| | without R | Largest n/m split; where Ts points |
|---|---|---|---|---|
| skM1_axel | 8 | median 2.9e-7, p90 5.1e-4 (n = 11,666) | median 7.0e-4, p90 1.1e-2 | heel 13.76°; Ts matches **m** to 0.000° (n: 13.763°) |
| skM1_petra | 6 | median 9.2e-7, p90 1.1e-3 (n = 8,331) | median 1.2e-4, p90 8.2e-3 | heel 4.43°; Ts matches m to 0.000° |
| skM5_horse | 6 | median 9.3e-7, p90 3.9e-5 (n = 11,357) | median 3.5e-3, p90 0.125 | neck2 52.84°; Ts matches m to 0.000° |
| skM5_cow | 6 | median 4.8e-7, p90 2.6e-5 (n = 16,004) | median 1.6e-2, p90 3.6e-2 | neck2 19.08°; Ts matches m to 0.000° |

So stored translations point along `m = normalize(P / mAnimTranslationScale)`, the direction of the proportions the animation was authored on. The engine's R turns them onto the character's real offset. This confirms E2 on data.

### E8. Value flags across every S1 animation (`anim_scale_flags_all.py`: 26,083 files, none failed to parse)

| Value | Count | 0x200 (homogeneous) | 0x10000 (additive) |
|---|---|---|---|
| SkeletonPoseValue (kind 8) | 13,555 | all; **all BoneEntries have 0x200** | 522 |
| CompressedSkeletonPoseKeys (kind 8) | 10,783 | all | 183 |
| KeyframedValue<Transform> kind 9 (root) | 4,989 | all | 495 |
| KeyframedValue<Transform> kind 4 (mover) | 5,383 | none (the skeleton ignores kind 4) | 57 |
| KeyframedValue<Transform> kind 3 (single bone) | 18, in 9 files | **none** | 3 |

- The 18 kind-3 values are in witherstorm stage A/D, `obj_grinderBroken`, `skM1_idle_jesseStrugglesWithSpiderInWater` and the three `jesse*laugh*_add`.
  - Examples: tongue T = 0; pelvis T = (0, −0.1875, 0); `pistonOuterUpper` T = (0, 0.5, −14.25). These are absolute local values.
  - By the code they would apply as `T = A ⊙ Ts` with R = identity. But a pose value sets the mode of **every** node when it is added (0x690db0). So if a pose value on the same instance came first, these are refused with the "mix homogenous" error. That is inferred and depends on the order values are added.
- Additive animations (`*_add.anm`) store small deltas in the same normalised space, e.g. root T ≤ 0.007 in `skM1_mineCraftGMStandAction_deepBreath_add.anm`.
- Mover values (flags 0x4080000, name 0xe469742866da9111) hold agent-space positions: tens to hundreds of units (e.g. (127.9, 0, −263.7)), or walk offsets such as z −1.1 → −2.9. Root values (flags 0x9080200) are normalised, e.g. (0, 0.981, −0.04), which × 0.769 gives a hip height of 0.754 (`anim_scale_kft.py`).

## Rules for the converter

Notation, per skeleton bone b:
- `P_b = Entry.mLocalPos`;
- `L_b = |P_b|` (Euclidean length, float);
- `A_b = Entry.mAnimTranslationScale`;
- `(Ts, Qs)` = the value after decoding and interpolation, already in the stored space.

**Precompute per bone, once per skeleton:**
1. `S_b = L_b` if `L_b > 1e-6`, else `S_b = 1` [EXE 0x68d5ed].
2. If `L_b > 1e-6`:
   - `n = P_b / L_b`;
   - `m = normalize(n / A_b)` (component-wise divide);
   - if `dot(n, m) < 1`: `R_b = quat(axis = normalize(m × n), angle = acos(dot(n, m)))`;
   - otherwise `R_b = identity` [EXE 0x692cc0].
3. If `L_b ≤ 1e-6`: `R_b = identity` [EXE 0x68d624].
4. `R_b` is the identity for every bone whose `A_b` is uniform, e.g. all of Jesse [LOCAL E4].

**For each sample of a homogeneous skeletal value** (flag 0x200 on the value, or on the SPV BoneEntry). That covers every S1 SPV, CSPK and root `KeyframedValue<Transform>` [LOCAL E8]:
- `local T_b = R_b · (S_b · Ts)`. With Jesse (R = 1): `T = |P|·Ts`. For the eyes: `T = Ts`, unscaled, never × 0 [EXE 0x68cf70; LOCAL E5–E7].
- `local Q_b = Qs`. This is the whole local rotation; it replaces `mLocalQuat`. Do not compose it with the rest rotation [EXE 0x68cff9, 0x68d39b; LOCAL E5].
- Bones that no value animates keep their rest local transform (`mLocalPos`, `mLocalQuat`).

**Non-homogeneous skeletal values** (0x200 clear; only the 18 kind-3 values in S1):
- `T_b = A_b ⊙ Ts`, per-axis with R = identity, and `Q_b = Qs` [EXE 0x68c88d–0x68c8cd, 0x68cf70].
- A bone keeps the mode of the first value it receives. A conflicting value is refused [EXE 0x68c91b–0x68c956].
- Converter: emit them as absolute local transforms and log the conflict when the same agent also plays pose values.

**Additive values** (flag 0x10000, `*_add.anm`). Keep them additive. Compose in stored space before scaling: `T' = T + Q·Ta`, `Q' = Q ⊗ Qa`, then `local T = R·(S·T')`, `local Q = Q'` [EXE 0x68c960]. The weight w enters as `Qa ← slerp(identity, Qa, w)` and `Ta ← w·Ta` [EXE 0x83c310, 0x843050].

**Weights and blending** (runtime harness, not the clip converter). Each node keeps a "current" transform in stored space, initialised to the rest pose mapped into that space (`conj(R)·(P/S)`, `mLocalQuat`). A value of weight w gives:
- `T = lerp(cur.T, Ts, w)`;
- `Q = Qs` if w > 0.999999, otherwise nlerp(cur.Q, Qs, w);
- the result is stored back as current;
- S and R are applied afterwards [EXE 0x68cf70].

Because S and R are linear, blending before or after the scale gives the same translation. At w = 1 the animation replaces the rest pose: animations are **absolute**.

**Mirroring** (playback-controller flag bit 27 at controller+0x2c). Swap each bone with `mMirrorBoneIndex`, and negate T.x, Q.y and Q.z of the stored values, before S and R [EXE 0x83c6de, 0x83c200, 0x83c310].

**Mover values** (kind 4). Use the translation as is, in agent space. `SkeletonInstance` rejects kind 4 [EXE 0x69100b]. The data holds world-unit positions [LOCAL E8].

**Glue for glTF clips.** A clip's translation channel for bone b is `R_b · (S_b · Ts)` per key. For CSPK, apply it after the delta accumulation (`T = T_prev + ΔT` happens in stored space, before scaling). The rotation channel is `Qs` unchanged. Since R and S are constant per bone, linear interpolation of the converted keys equals the engine's linear interpolation of stored keys.

## What is proven, what is inferred, open points

**Proven from code and confirmed on data:**
- the scale S = |mLocalPos| (scalar), with threshold > 1e-6 and fallback 1;
- the rotation adjust R from `mAnimTranslationScale`;
- application after evaluation and mixing, at the scene-node write;
- Q replaces the rest rotation;
- the same node functions serve the pose mixer (SPV and CSPK) and the root mixer (kind 9);
- additive composition order;
- the homogeneous (0x200) dispatch.

**Inferred:**
- **Where mover (kind 4) values are applied.** Only the skeleton's rejection of them was traced; the `Mover` class (`.?AVMover@@`) was not.
  - Experiment: find the Mover's add/apply methods and check for absence of any bone scale.
- **Whether the 18 non-homogeneous kind-3 values ever take effect.** This depends on the order values are added.
  - Experiment: trace the PlaybackController value-add order, or breakpoint 0x68c937 while playing `skM0_idle_witherstormStageA`.
- **What the Entry constructor writes at +0x34.** It is irrelevant to the result, see E2.

**Not characterised:**
- `AnimationMixer<SkeletonPose>` priority and layer weighting (0x9e72c0), beyond the fact that it never touches skeleton data;
- the meaning of node flag 0x10 and the bool argument of `SklNode::Update` (they gate whether "current" is stored).

These matter for the runtime harness's blending, not for clip conversion.

## Code map (GameApp.exe)

| Item | Address |
|---|---|
| `SkeletonPoseValue` vtable / ComputeValue / GetNonHomogeneousNames | 0xc43e5c / 0x83c6a0 / 0x83cea0 |
| `CompressedSkeletonPoseKeys` vtable / ComputeValue / pose output | 0xc436cc / 0x843910 / 0x843050 |
| SPV bone map / pose output | 0x83c200 / 0x83c310 |
| Base `GetNonHomogeneousNames` | 0x7dc520 |
| `AnimationMixer<SkeletonPose>` vtable / ComputeValue | 0xc5958c / 0x9e72c0 |
| `SkeletonPose` SoA set | 0x98d4d0 |
| Skeleton runtime data (mBoneLength, R) | 0x692cc0 |
| SkeletonInstance setup / build / node re-sync | 0x694780 / 0x691de0 / 0x694410 |
| `SklNode::Init` / `SetHomogeneous` / `Update` (additive) / `Update` | 0x68d4c0 / 0x68c790 / 0x68c960 / 0x68cf70 |
| `SkeletonInstance::AddAnimatedValue` / pose update / root update | 0x690db0 / 0x68e030 / 0x693a10 |
| Quaternion·Vector3 / Quaternion slerp | 0x675a00 / 0x675830 |
| `Skeleton::Entry` meta member registration | 0x4e1e80–0x4e21a0 |
| Constants: 1e-6 / 0.999999 / 1e-20 / 1.0 / −1.0 / −0.0 | 0xc33cb0 / 0xc43f98 / 0xc2d460 / 0xc2c674 / 0xc2d028 / 0xc33ba0 |

Off-repo excerpt files, in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/`:
- `full_text.asm` (the full `.text` listing);
- per-function excerpts: `spv_*`, `cspk_*`, `skel_runtimedata_692cc0`, `sklnode_*`, `skelinst_*`, `mixer_*`, `quat_rotate_675a00`, `nonhomog_names_slots`;
- check outputs: `check_jesse_30`, `check2_jesse_30`, `perbone_jesse_30`, `ats_check_{axel,petra,horse,cow}`;
- sweep outputs: `skl_sweep_s1`, `skl_ats_s1`, `flags_sweep_all_s1`.

Reference only, not used as evidence: LucasSaragosa Telltale-Editor `AnimationManager.cpp` (commit 347e5e6b) has a reimplementation (`BoneScaleAdjust`, `BoneRotationAdjust`) that agrees with the above. Every fact in this report was read from `GameApp.exe` and checked on data independently.

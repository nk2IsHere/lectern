# CompressedPathBlockingValue: research report (2026-10-14)

**Delivery.** The harness refused to write `/Volumes/external/mcsm-data/research/2026-10-14/cpbv/REPORT-compressed-path-blocking.md` ("Subagents should return findings as text"), so the full report is only in this message. Save it there, or at `research/2026-10-14/REPORT-compressed-path-blocking.md`.

**The patch** is at `/Volumes/external/mcsm-data/research/2026-10-14/cpbv/compressed-path.patch` (1,351 lines). It touches only `packages/mcsm_chore`.
- `git apply --check` passes from the repo root at HEAD `c69ae69`.
- Applied to a clean `git archive` of HEAD, it reproduces the scratch package byte for byte.
- In the scratch copy, all 242 `mcsm_chore` tests pass (224 before), slice data included. `dart analyze` and `dart format` are clean.
- No repo file was edited.

**Scratch** is in `/Volumes/external/mcsm-data/research/2026-10-14/cpbv/`:
- disassembly excerpts: `f84f9b0.asm`, `f84f6b0.asm`, `f84ee80.asm`, `f84af80.asm`, `f677d10.asm`, `f84b750.asm`, `f95fae0.asm`, `f9ed610.asm`, `r7e0700.asm`;
- helpers: `rtti.py` (RTTI to vtable), `strs.py`, `crc64.py`;
- data censuses: `survey.py` → `survey.json`, `survey2.py` → `survey2_ep101.txt`, `overlap.py`; `files.txt` lists the 86 S1 chore files;
- `ref.py`, an independent Python reference of the exe's evaluation; `expect.py` derives the test values from it;
- `pkg/mcsm_chore/`, the patched copy of the package.

**Tags.**
- [EXE addr]: read in machine code at that address.
- [EXE prior]: proven in an earlier report, which is cited.
- [LOCAL]: measured on S1 data.
- [INFERRED]: fits the evidence, but the last step wasn't traced.

### Answer in one paragraph

A `CompressedPathBlockingValue` (CPBV) is the chore editor's **walk path**.

**What it is.** It is a `KeyframedValue<Transform>` named `pathDistanceNode`:
- kind 4 (a mover), flags 0x4080100;
- the path is baked at 30 fps, every sample with tangent 2;
- it also carries a keyframed list of "info keys" (focus agent, focus bone, offset, damping) and `mAgentName`, the owning chore agent.

**Where it sits.** In S1 it appears on two kinds of resource:
- `<agent> path blocking` agent resources: `mbIsAgentResource`, `mFlags` 0x800, priority 90000;
- chore resources that embed an empty `<chore>_<agent>_Loco.chore`.

**How the exe evaluates it.** `ComputeValue` is 0x84f9b0 (vtable 0xc43cbc, slot 8). Each frame it:
1. evaluates the path at the **owning chore's time**;
2. replaces the rotation with a pure yaw/pitch **look rotation** along the path's forward (+Z), or toward a focus agent;
3. **damps** the turn: `Q = normalise(slerp(Mover.rotation_prev, Q', min(dt·12.5, 1)))`. This is frame-rate dependent and starts from the Mover's last rotation;
4. corrects the translation for a parented node.

**How it reaches the agent.** It goes through its **own per-name mixer**. In the agent's Mover that mixer joins the `absoluteNode` mixer in the same +0x70 mixer at the chore's priority, so where both have weight the result is a **weighted mean**. Targeted blocking never wraps it.

**In practice.** No S1 data uses focus agents. On S1 data the value comes down to the path position, plus the path heading with roll removed, plus an exponential turn lag of rate 12.5/s.

**Fix.** All 19 failing chores now load. The patch adds:
- `PathBlockingControl`, which parses and evaluates the value;
- `ResourceData.paths` and a new `ResourceKind.pathBlocking`;
- `_Layer.path`, a separate path mixer merged into the mover at the root;
- an optional `ChoreEngine.pathWorld` hook.

## 1. Format

### 1.1 Meta members [LOCAL `packages/telltale/lib/src/meta/types/s1_types.g.dart:666–684, 1226–1264`]

| Class | CRC | Members |
|---|---|---|
| `CompressedPathBlockingValue` | 0x9d998856 | `Baseclass_KeyframedValue<Transform>`; `mCompressedPathInfoKeys` `KeyframedValue<…::CompressedPathInfoKey>`; `mAgentName` Symbol |
| `…::CompressedPathInfoKey` | 0x2e1a78a9 | `mFocusAgentName` Symbol, `mFocusAgentBoneName` Symbol, `mFocusAgentOffset` Vector3, `mfDampingFactor` float |

`packages/telltale` already decodes it, and the SP2a mirror round-trips it. **No converter change is needed.**

### 1.2 JSON mirror (in `resources[i].mControlAnimation.$extra.values[]`)

```json
{"$type":"CompressedPathBlockingValue",
 "Baseclass_KeyframedValue<Transform>":{"$type":"KeyframedValue<Transform>",
   "Baseclass_AnimatedValueInterface<T>":{"Baseclass_AnimationValueInterfaceBase":{
      "mName":{"$sym":"d48a25925fe6f166","name":"pathDistanceNode"},"mFlags":67633408}},
   "mMinVal":{…},"mMaxVal":{…},"mSamples":[{"mTime":0.927,"mTangentMode":2,"mValue":{"$type":"Transform","mRot":[…],"mTrans":[…]}},…]},
 "mCompressedPathInfoKeys":{"mSamples":[{"mTime":-1.0,"mTangentMode":1,"mValue":{"mFocusAgentName":{"$sym":"0000000000000000"},
      "mFocusAgentBoneName":{"$sym":"0000000000000000"},"mFocusAgentOffset":[0,0,0],"mfDampingFactor":12.5}}]},
 "mAgentName":{"$sym":"…","name":"CoW"}}
```

`Control.fromKeyframed` throws only because the outer `$type` is not `KeyframedValue<…>`. The base map under `Baseclass_KeyframedValue<Transform>` is an ordinary `KeyframedValue<Transform>`, and `Control.fromKeyframed` parses it as is.

### 1.3 In memory [EXE]

The object is 0xf0 bytes (meta size at 0x5e5ae5).

| Offset | Content |
|---|---|
| +0 | vtable 0xc43d08 |
| +8 | vtable **0xc43cbc** |
| +0x6c | path key count (= `[this+8]+0x5c`, the "keyCount == 0" test 0x5bf4b0) |
| +0x70 | `mAgentName` |
| +0x78 | `KeyframedValue<InfoKey>`: count +0xdc, data +0xe4; samples are 0x30 bytes (time, recip, interp, tangent, value at +0x10, damping at +0x2c) |
| +0xe8 | a ref-counted `PlaybackController*` (the evaluation clock) |

- Vtable 0xc43cbc matches `KeyframedValue<Transform>`'s 0xc43af4 except for slot 0 (dtor) and **slot 8 = 0x84f9b0**, where `KeyframedValue<Transform>` has 0x5bdde0.
- RTTI type descriptor: 0xd9bfc0.

### 1.4 Census [LOCAL]

| Set | Chore files | CPBV values |
|---|---|---|
| All S1 (17,838 chores) | 86 | 140 |
| Ep101 trial slice / converted treehouse slice | 19 | 27 |

The Ep101 slice's 27 values are 13 on agent resources and 14 on Loco resources; one value is empty.

**Every one of the 140 S1 values has:**
- the name `pathDistanceNode` and value `mFlags` 0x4080100;
- an `mAgentName` equal to the owning ChoreAgent's name (CRC64);
- a top-level resource as host (none are nested).

**Hosts:**
- **101 agent resources** with `mFlags` 0x800 and a null handle. Priority is 90000 (one is 100000). The only other value is `contribution`.
  - 99 are named CRC64(`"<agent> path blocking"`). The string is 0xc4d4c0, built by 0x6f5160. Ordinary blocking resources are `"<agent> blocking"`: 3,608 of 3,608 checked.
- **39 chore resources** with `mFlags` 0, each embedding `<chore>_<agent>_Loco.chore` (36) or `_Loco1.chore` (3).
  - **All embedded chores have zero resources** and length 1.
  - Priority: 1 (31), 100 (4), 150 (3), 200 (1).
  - Their `Time` tracks: 26 empty, 13 with 2 keys.

**Path samples:**
- 125 values have samples and 15 are empty;
- all samples have tangent 2;
- spacing is 1/30 s;
- sample times are **chore times**. In `env_wilderness_cs_skeletonArrow_1` resource 62, the Time track maps chore 4.33–7.60 s to resource 0–0.87 s, and the 92 path samples run from 4.33 to 7.34 s.

**Info keys** (168): **no focus agent, no bone, offset 0, damping 12.5** on every one. Tangents: 1 ×134, 2 ×18, 3 ×12, 4 ×4. Per value: 0 keys ×16, 1 key ×110, more than one ×14.

**Overlap with blocking:** in 23 of the 125 active values, a same-agent `absoluteNode` blocking track also has weight > 0. Example: the End mansion, Olivia. Her blocking fades in at the path's end with keys continuing it, so the mean is benign.

## 2. How GameApp.exe applies it

### 2.1 Routing [EXE]

1. **Values offered to the chore agent.** The control-animation values go to `ChoreAgentInst::AddValue` 0x7df970 [EXE prior].
   - Kind 4 is dropped when the resource has `mFlags & 1` (0x569bc7) or the chore agent has `mFlags & 1` (0x7df9b1) [EXE prior].
2. **Kind-4 block in 0x7df970:**
   - The targeted-blocking wrap (0x7e07b2..0x7e087c) applies only to `absoluteNode`, so a CPBV is never wrapped.
   - At 0x7e088b: if the name is `pathDistanceNode` (Symbol 0xdf8ca0, built at 0xc0f5e0) **and the resource lacks `mFlags & 0x800`** (0x7e089b):
     - `__RTDynamicCast` to CPBV (0xb4ff34);
     - then 0x84edd0 stores **rc's parent controller (the owning chore's)** at +0xe8 (via 0x40aab0), and hooks 0x84ed10 on rc+0x90 to drop it.
   - The value then enters the per-name mixer keyed by (name, Transform, kind 4, flags & 0x180000) [EXE prior 0x7e0913]. So `pathDistanceNode` gets **its own mixer**, apart from `absoluteNode`.
3. **Agent level.** 0x95fae0 offers each ChoreAgentInst mixer under the chore controller [EXE prior]. Mover AddAnimatedValue 0x7da840 sends `absoluteNode` (when not under a relative controller) **or `pathDistanceNode`** to Mover mixer +0x70 (+0x74 if the value has flag 0x100000) (0x7da892..0x7da9e4).
   - Both mixers therefore sit in one `AnimationMixer<Transform>` at the **same (chore) priority**, which gives a **weighted mean** [EXE prior].
   - A path at resource priority 90000 is therefore not beaten by a 100000 blocking track in the same chore.
4. **Mover update.** 0x7daf10: `anchor = slerp/lerp(anchor, mix, w)`; Mover+0x30 = anchor; then `node.local` is written [EXE prior].
5. **Unwritten output.** The mixer pre-zeroes each entry's ComputedValue (weights 0) and calls `ComputeValue(out, rc, [rc+0x18], &w)` (0x9ed86d..0x9ed8e1). A CPBV that writes nothing therefore contributes nothing.

### 2.2 `ComputeValue` 0x84f9b0 [EXE]

```
if keyCount == 0: return                                          // 0x84f9df
scene = 0x4949e0; A = 0x498990(scene, mAgentName); if !A or !A.agent: return   (agent by Symbol)
t' = (ctrl2 = [+0xe8]) ? ctrl2.time(+0x18) : t
(Q, T) = KeyframedValue<Transform>::ComputeValue at t' (0x5bdde0)
fwd = rotate(Q, (0,0,1) @0xd893a4)       (0x675a00)
D = 12.5 (0xc42ee4); Q' = 0x84f6b0(t', T, fwd, &D)
node = A.agent.node (lazy world update); M.t = conj(Qw)·(Tl − Tw)    // 0x84fd77..0x84fede
T_out = T + Q'·M.t        (R.q = Q'·M.q is computed, then overwritten)
prev = Mover(+0x30) found on the node's object list (getter 0x5665b0, .?AVMover@@)   // 0x85006c..0x8500e3
f = [0xdd3cec frame dt]·D; if 1 − f < 0: f = 1                       // 0x8500eb..0x85010c
Q_out = normalise(slerp(prev, Q', f))   (0x675830 = qslerp semantics; |q|² < 1e-20 → identity)
out weights = *w                                                    // 0x8501dc
```

For an unparented node M is the identity, so T_out = T. In steady state (Q' ≈ Ql) the correction ≈ P⁻¹ applied to a world-space T, so the path keys are world space. All Ep101 attached CPBV agents hang from identity groups (`group_genericCharacters`, `group_Extras_*`) [LOCAL].

### 2.3 Facing: 0x84f6b0, 0x84ee80, 0x677d10 [EXE]

**No info keys:** `lookRotation(fwd)`, with fwd **not** normalised; D stays 12.5.

**Otherwise:**
1. `lo` = the last key with time ≤ t, else 0 (0x84af80).
2. If `lo` is the last key, or `keys[lo].time > t`: face that key.
3. Else, if the next key is within 1e-6 s, or both facings agree within 0.001 per component (0xc3087c): use q0.
4. Else build a temporary two-key `KeyframedValue<Quaternion>` (0x84c0d0; AddSample 0x850240, tangent 0 → 2; evaluated by 0x84b750 at weight 1).
5. D = `keys[lo].mfDampingFactor`.

S1 always takes the q0 path.

`face(key)` (0x84ee80):
1. `dir = normalise(fwd)`.
2. If a focus agent is named and found in the scene: P = its node world ∘ offset, or the bone's world ∘ offset when a bone is named and found (0x6916a0 / 0x6907d0). Then `dir = normalise(P − T)`.
3. Return `lookRotation(dir)`.

`lookRotation(d)` (0x677d10):
- **only if** 0.999999 ≤ |d| ≤ 1.00000095; otherwise the output is left unwritten;
- yaw = atan2(d.x, d.z), pitch = −asin(d.y), roll = 0;
- 0x675c90 then builds **qY(yaw)·qX(pitch)**, normalised.

So roll is always removed.

### 2.4 Effect

1. **Rotation lags the path heading.** At 30 fps, f ≈ 0.417 per frame; Reuben's `freeWalk02` lags about 3° at 2 s.
   - At dt = 0 the rotation holds.
   - A new path turns from the Mover's last rotation rather than snapping.
2. **Translation is the path exactly** for unparented agents.
3. **Ends hold** before the first key and after the last.

## 3. What the chores use it for [LOCAL]

| Use | Examples |
|---|---|
| Background walkers (agent resources) | Town fair `GenericMale/FemaleFair*` (`adv_townFair_genericCharactersStage2/3/3b`), `adv_newWorld_cowWander1`, `adv_skylandTownDestroyed_backgroundCrap`, Axel's Enderman loop, griefer chases |
| Cutscene and free-walk moves (`_Loco` resources) | Reuben's `bg_townFair_choreplay_freeWalk01..04`, temple hub cutscenes (Axel, Jesse, Olivia), `env_wilderness_cs_skeletonArrow_1` (Creeper09), `env_wilderness_move_tallGrass_1`, the End mansion group walks |

The `_Loco` chores are empty, and Reuben's path segment in `freeWalk01` has no walk-cycle clip. The legs are presumably driven by the WalkAnimator from the node's motion [INFERRED, not traced].

## 4. Implementation in the patch

1. **New `lib/src/path_blocking.dart`** (exported):
   - `PathBlockingControl.fromJson`: the base through `Control.fromKeyframed`; `keys: List<PathInfoKey>`; `agent`.
   - `evaluate(t, {node, previous, dt, focus})` follows §2.2.
   - `facing()` follows §2.3, including the two-key interpolator, which is INFERRED to follow the `KeyframedValue<Transform>` rotation rules.
   - `lookRotation()` follows 0x677d10. Where the exe's output is undefined (no keys and |fwd| outside the window), it normalises instead.
   - `PathWorld` interface (`node`, `moverRotation`, `focus`) and the `PathTransform` record.
2. **`quat.dart`:** adds `qrotate` (0x675a00).
3. **`model.dart`:**
   - `ResourceData.paths`;
   - `_resource` diverts the CPBV `$type`;
   - new `ResourceKind.pathBlocking` for agent resources with `mFlags & 0x800` (previously `agentProperties`). Every other package's switch on `ResourceKind` has a `default`.
4. **`engine.dart`:**
   - `ChoreEngine.pathWorld` (optional);
   - `_pathDt`: the last `advance` dt, or 0 on a paused step;
   - `_moverRotation`: the Mover+0x30 rotation the engine's own mover mix implies, slerped by coverage; cleared by `forgetAgent`.
   - `_gather` adds `layer.path` entries at the resource priority × contribution, skipping `mFlags & 1` on the resource or chore agent. Paths are never framed by targeted blocking.
   - `_path()`:
     - resolves `mAgentName` to the chore agent's own name, not the remap; no slice agent means a problem is reported and nothing is output;
     - time is `b.time` for 0x800 resources, else `b.choreTime`;
     - node comes from `pathWorld`, else identity/identity. Without a `pathWorld`, a problem is reported for an agent attached under a non-identity parent, or for a named focus agent;
     - previous rotation is `pathWorld` ?? the engine's tracked rotation ?? the scene rotation.
   - `_Layer.path` / `_Parts.path` keep the path mixer apart through nesting; `dropMover` applies to it.
   - The root `addParts(..., mergePath: true)` merges both mixers into the agent's mover at the chore priority.
5. **`testing/chore_json.dart`:** `pathBlocking(...)` builder; `control()` reads a CPBV's name.
6. **`model_data_test`:**
   - unmodelled becomes `{}`;
   - `pathBlocking` count is 13;
   - embedded chores go from 184 to 204 (the 19 path chores add 20, 14 of them Loco chores; verified).

## 5. Tests (all pass in scratch)

**`path_blocking_test.dart`** (9 tests; expected values from `ref.py`). The reference path runs from identity at the origin (t 0) to yaw 90° at (1, 0, 2) (t 1), linear.
- parsing; `ResourceKind.pathBlocking`; paths kept apart from `controls`;
- `lookRotation`: (1, 0, 0) gives (0, .707107, 0, .707107); (1, 1, 1)/√3 gives (−.279848, .364705, .115917, .880476); −Z gives (0, 1, 0, 0); an off-unit direction gives null;
- facing at 0.25: (0, .195090, 0, .980785);
- damped chain at dt 1/30 from identity: (0, .081721, 0, .996655), (0, .209779, 0, .977749), (0, .360425, 0, .932788);
- f > 1 snaps; dt 0 holds;
- no keys gives the same facing;
- parent correction: T (0, 0, −5);
- an empty path, or no node, gives null;
- a focus agent turns the walker to face it; an unresolved focus faces along the path.

**`path_blocking_engine_test.dart`** (5 tests, `SliceFixture`, Reuben):
- at 0.2 s the mover is (0, .121570, 0, .992583) at (.2, 0, .4);
- a 100000 mover and a 90000 path in the same chore **average** to (1, 0, 0);
- a Loco resource with an empty `Time` track runs at chore time;
- `mFlags` 0x801 drops the path;
- the `pathWorld` hook applies the parent correction and the supplied Mover rotation.

**`path_blocking_data_test.dart`** (`@Tags(['slicedata'])`, `$MCSM_EP101_SLICE`, defaulting to the pristine trial slice; tolerance 2e-5):
1. 19 files and 27 paths load, split 13 path-blocking / 14 Loco; one Loco resource has a Time track.
2. `skeletonArrow` resource 62's keys are in chore time.
3. `freeWalk02` Reuben at 2 s:
   - snap: (0, −.452684, 0, .891671), T (−9.479161, .000018, 16.763121);
   - one frame of damping: (0, −.442509, 0, .896764);
   - **played at 30 fps: (0, −.429768, 0, .902939)**.
4. `genericCharactersStage2` GenericMaleFair06 at 5 s: (0, .010535, 0, −.999945) at (−23.027962, 0, 8.216830).

## 6. Side findings and follow-ups

1. **Existing gap in `engine.dart`:** the control-animation kind-4 loop checks only `agentDrops`, not resource `mFlags & 1`. The exe skips these at 0x569bc7 for control animations too [EXE prior]. Ep101 has 3 blocking resources with 0x11 whose `absoluteNode` we play and the exe drops [LOCAL]. This is a one-line fix, not in the patch.
2. **Legs on paths:** the `_Loco` chores are empty. Trace the WalkAnimator's motion-driven path (`AgentSetWalkAnimatorPrevPos`, "Walk Animator - Max Walk Speed"); otherwise path walkers will glide.
3. **`docs/formats/narrative.md`** needs:
   - the kind-4 row extended with `pathDistanceNode` (its own mixer, meeting `absoluteNode` in Mover +0x70 at the chore priority as a mean);
   - agent resource `mFlags` 0x800 = `<agent> path blocking`;
   - the `_Loco` resources;
   - the §2.2–2.3 summary.
4. **`mcsm_runtime` wiring** of `pathWorld`:
   - `node` = (`local`, world from `worldOf`);
   - `moverRotation` = the **pre-additive** anchor rotation (`World.update` stores the post-additive one);
   - `focus` = `worldOf(agent, joint: bone)`.
   The engine's defaults are exact for unparented agents at mover weight 1, which covers all of Ep101.
5. **0x84b750** (the two-key quaternion interpolator) was read for structure only. S1 never reaches it.
6. **Not checked against footage:** the town fair and temple walks are outside the clips on the drive.
7. **INFERRED:** 0x4949e0 is "the first active scene"; 0xb5062b / 0xb50782 / 0xb56930 / 0xb56573 are CRT cos / sin / atan2 / asin.

## Addresses relied on

- **Read here:**
  - 0x84f9b0, 0x84f6b0, 0x84ee80, 0x84af80, 0x84edd0, 0x84ed10;
  - 0x677d10, 0x675c90, 0x675830, 0x675a00;
  - 0x7e07b2..0x7e08d5, 0x7da840..0x7daa77;
  - 0x5665b0, 0x4949e0, 0x498990, 0x5bf4b0;
  - 0x9ed86d..0x9ed8e1, 0x95fe10..;
  - 0x850240, 0x84b750 (structure only), 0x6f5160, 0xc0f5c0 / 0xc0f5d0 / 0xc0f5e0;
  - vtables 0xc43d08 / 0xc43cbc / 0xc43b40 / 0xc43af4 / 0xc43bc8 / 0xc43b7c; RTTI type descriptor 0xd9bfc0;
  - constants 0xd893a4, 0xc42ee4, 0xc3087c, 0xc33cb0, 0xc2d460, 0xc43f98, 0xc46db0, 0xdd3cec.
- **From earlier reports:** 0x7df970, 0x569bc7, 0x7df9b1, 0x7e0913, 0x9e5110, 0x95fae0, 0x9ed610, 0x7daf10, 0x40aab0, 0x6b3710, 0x675b10, 0x677420, 0x5bdde0.

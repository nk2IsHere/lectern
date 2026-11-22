# Animation: the .anm class, bone transforms and the compressed pose codecs

This file covers the `Animation` class of both seasons, how S1's exe turns skeletal values into bone transforms, and the two compressed pose codecs (S1 and S2).
The skeleton class, with its translation scales and mirror bones, is in [meshes](meshes.md) "Skeleton".

## Animation (S1 04892c21 v4; S2 195c41f6 v5) [LOCAL 600 + 600 files]

```
i32 version; u32 flags; u64 name; f32 length (s); f32 additiveMask; bool toolProps;
[block] { u32 nValues; u32 bufferSize (hint); u32 nTypes; nTypes × {u64 typeCrc; u16 count; u16 0};
          values grouped by type (each in its own format); u32 flags × nValues; u16 namesOmitted (0); u64 name × nValues }
```

- `mName` is the crc64 of the file name with `.anm`.
- An empty animation still has the buffer size, nTypes = 0 and the u16.
- The top byte of a value's flags is its kind: 8 skeleton pose, 4 mover, 9 root, 5 property.
- The compressed pose types never appear in the MetaStream class table.

### Value types

Files containing each type, out of 600 sampled per season:

| Type | S1 | S2 |
|---|---|---|
| SkeletonPoseValue | 317 | 2 |
| CompressedSkeletonPoseKeys | 245 | 0 |
| CompressedSkeletonPoseKeys2 | 0 | 548 |
| KeyframedValue<Transform> (mover/root) | 145 | 242 |
| KeyframedValue<String> | 438 | 351 |
| KeyframedValue<LocationInfo> | 25 | 68 |
| KeyframedValue<bool> | 20 | 55 |
| KeyframedValue<Vector3> | 13 | 5 |

### KeyframedValue<T>

`[b]{[b]{u64 name; i32 flags}}; T min; T max; [b]{u32 n; n × {f32 time; bool interpolate; i32 tangentMode; T value}}`.

### SkeletonPoseValue (uncompressed, S1)

```
[b]{u64 name; i32 flags}
[b]{u32 n; n × {u64 bone; u32 flags}}
[b]{u32 m; m × {f32 time; f32 reciprocal; [b]DCArray<Transform> (n × 7 f32, unblocked); [b]DCArray<int>}}
```

- Every sample is a full pose, at 30 fps steps.

## Animation → bone transforms [EXE 0x692cc0, 0x68d4c0, 0x68cf70, 0x68c960] [LOCAL]

- Skeletal values (SkeletonPoseValue, CompressedSkeletonPoseKeys, and root `KeyframedValue<Transform>` of kind 9) store each bone's local transform in a bone-normalised space.
- The engine applies the per-bone scale after evaluating and mixing every animation, when it writes the bone's local transform.
- Per bone b, with `P = mLocalPos`, `L = |P|` and `A = mAnimTranslationScale`, the rules below hold.

### Scale

- `S = L` if `L > 1e-6`, else 1.
- S is a scalar, not per axis.
- Zero-length bones (Jesse's eyes) take the stored translation unscaled, not × 0.

### Rotation adjust

- If `L > 1e-6`: `n = P/L` and `m = normalize(n / A)` (per-axis divide).
  If `n·m < 1`, R rotates m onto n (axis `normalize(m × n)`, angle `acos(n·m)`); otherwise R is the identity.
- If `L ≤ 1e-6`, R is the identity.
- R is the identity whenever A is uniform (284 of 314 S1 skeletons). [LOCAL all 314]

### Homogeneous values [EXE 0x83cea0, 0x7dc520, 0x68cf70]

- Homogeneous values have flag 0x200; every S1 SkeletonPoseValue, CompressedSkeletonPoseKeys and kind-9 value is homogeneous.
- Where the engine reads the flag differs by value type.
  SkeletonPoseValue reads it per `BoneEntry` (0x83cea0); the value-level flag is not used.
  CompressedSkeletonPoseKeys and `KeyframedValue` read it on the value, and it applies to the bone named after the value (0x7dc520).
- local T = R · (S · Ts).
- local Q = Qs: the full local rotation, replacing `mLocalQuat` (absolute, not a delta).
- A bone no value animates is not written: it holds its current transform (the rest pose until something first poses it) and does not return to rest (0x68cf70).

### Non-homogeneous values

- Non-homogeneous values (0x200 clear) are only 18 kind-3 values in S1. [LOCAL]
- For them T = A ⊙ Ts and R is the identity.
- A bone keeps the mode of its first value, and a conflicting value is refused.
- A non-homogeneous chore bone value is T = A ⊙ Ts (the homogeneous flag false); no S1 chore bone uses it (337 of 337 carry 0x200). [EXE 0x68c790] [LOCAL]

### Additive values

- Additive values (flag 0x10000, `*_add.anm`) compose in the stored space before scaling: `T' = T + Q·Ta`, `Q' = Q ⊗ Qa`, then the scale.
- With weight w: `Qa ← slerp(identity, Qa, w)` and `Ta ← w·Ta`.

### Blending [EXE 0x68cd07]

- Blending with weight w happens in stored space: `T = lerp(cur, Ts, w)`, and `Q = Qs` if w > 0.999999, else nlerp.
- S and R are linear, so they apply after the blend.
- `cur` is the node's value from the previous frame, stored before the additive layer (0x68cd07).
- A layer that ends therefore drops at once, and bones under a total weight of 1 blend from where they were.

### Mirroring [EXE 0x6ed34e, 0x83c6a0, 0x843910, 0x7e4750, 0x5bdde0, 0x83c200, 0x843600, 0xc2d028, 0x83c310, 0xc5a910, 0x844425, 0x690db0, 0x83c385, 0x83c538]

- A chore resource with `mFlags & 0x10000` sets controller bit 0x8000000 (0x6ed34e), which mirrors its animation.
- Only the skeletal pose values read the bit: SkeletonPoseValue (0x83c6a0), CompressedSkeletonPoseKeys (0x843910) and `SkeletonPoseCompoundValue` (0x7e4750; built at run time, not a serialized S1 type).
- `KeyframedValue<Transform>` (kind 3 bone, kind 4 mover, kind 9 root; 0x5bdde0) and properties ignore the bit.
  Minecraft2.exe mirrors the absolute mover too ([s2/chores](../../s2/chores.md) "Mirrored movers").
- Each bone's value goes to its skeleton entry's `mMirrorBoneIndex` (0x83c200, 0x843600); −1 drops it.
- T.x, Q.y and Q.z are negated in stored space after evaluation and normalisation; additive deltas likewise.
  SkeletonPoseValue uses the sign −1.0 at 0xc2d028 in 0x83c310.
  CompressedSkeletonPoseKeys uses the sign vector 0xc5a910 at 0x844425.
- The bone written then applies its own S and R: `localT = R_m·(S_m·T')`.
- Its homogeneous mode comes from the value's per-name list (0x690db0), so it is taken to be the written bone's. [INF]
  The list is by name and not remapped, and every mirrored S1 bone is homogeneous.
- The per-bone weights (resource-group mask, contribution) are the written bone's: 0x843600 tests `w[mirror index] > 0`, and 0x83c385 and 0x83c538 read `w[mirror index]`.

### Value kinds

- Kind 4 (mover) never reaches the skeleton; its translations are agent-space world units.
- Kind 9 (root) drives skeleton node 0 through the same rule.

### Data checks [LOCAL]

- With the rule, Jesse's lowest heel sits at y −0.001 and his head 1.455 above it; unscaled, the figure would be 11.1 tall.
- The R correction reproduces rest offsets to about 1e-6 on Axel, Petra, horse and cow; without R the error reaches 12.5 cm.

## CompressedSkeletonPoseKeys (S1) [EXE 0x843510, 0x843910] [LOCAL 132/132 exact]

The deserialiser is 0x843510 and the evaluator 0x843910.

| Offset | Content |
|---|---|
| 0x00–0x5f | Vector4 MinDeltaV, RangeDeltaV, MinDeltaQ, RangeDeltaQ, MinVector, RangeVector |
| 0x60 | i32 B (bones, a multiple of 4), i32 S (samples), i32 V (absolute samples), i32 K (runs) |
| 0x70 | 16 zero bytes |
| 0x80 | B × u64 bone symbols (bone b = group b/4, lane b%4) |
| A = 0x80+8B | V × B × 16 bytes absolute samples |
| A+16BV | (S−V) × B × 8 bytes delta samples |
| T | S × f32 sample times (ascending) |
| T+4S | K × u32 run lengths |

### Padding lanes [LOCAL all S1 values]

- B is rounded up to a multiple of 4 with trailing lanes of symbol 0, which hold garbage T and Q.
- Symbol 0 maps to no bone, so those lanes are ignored.
- 10,654 of 10,783 S1 values are padded (3 lanes: 9,325; 2: 1,189; 1: 140).

### Sample order

- For j in 0..K−1, emit `runs[j]` delta samples, then absolute sample j if j < V.
- Runs + V = S.

### Absolute group

- An absolute group (4 bones, 64 bytes) is four 4-lane u32 words W0..W3.
- Translation: x = (W0 & 0x3ff) | (W1 & 0x3ff) << 10 (20 bits); y = (W0 >> 10 & 0x7ff) | (W1 >> 10 & 0x7ff) << 11 (22 bits); z likewise from bit 21 (22 bits).
- Rotation x, y, z: the same three fields from W2 and W3.
- Dequantise:
  - t = raw · RangeVector / (2^20−1, 2^22−1, 2^22−1) + MinVector;
  - q.xyz = raw · 2/(2^n−1) − 1;
  - w = +√max(0, 1−x²−y²−z²).

### Delta group

- A delta group (32 bytes) is a 4-lane word X0 for translation and X1 for rotation, each with 10/11/11-bit fields (bits 0–9, 10–20, 21–31).
- ΔT = field · RangeDeltaV/(1023, 2047, 2047) + MinDeltaV.
- ΔQ likewise with MinDeltaQ and RangeDeltaQ, and w = √(…).

### Combine and playback

- T = T_prev + ΔT, and Q = Q_prev ⊗ ΔQ (Hamilton product).
- The initial state is T = 0, Q = identity.
- Playback binary-searches the times, lerps translation and uses a hemisphere-corrected nlerp for rotation.
- glTF LINEAR sampling is close to this.

## CompressedSkeletonPoseKeys2 (S2) [EXE2 0x14068acc0] [LOCAL cspk2_sweep]

The evaluator is 0x14068acc0 in `Minecraft2.exe`; it decodes the stream into a per-instance state and evaluates it in the same call.
TelltaleToolLib's header struct is wrong for this type.
In an `.anm` the value is a u32 size and that many bytes, as S1's keys.

| Offset | Content |
|---|---|
| 0x00–0x47 | Vector3 MinDeltaV, RangeDeltaV, MinDeltaQ, RangeDeltaQ, MinVector, RangeVector |
| 0x48 | f32 time scale |
| 0x4c | u16 B |
| 0x4e | u16 0 |
| 0x50 | u32 value-stream size (sds) |
| 0x60 | value stream (sds bytes) |
| 0x60+sds | B × u64 bone symbols |
| then to end | u32 key headers |

### Key header word w

- time = (w & 0xffff) · 1.5259022e-05 (1/65535) · time scale, each product rounded to float32.
- bone = (w >> 16) & 0xfff.
- bit 30: rotation (1) or translation (0).
- bit 31: delta from the previous key on that channel (1) or absolute (0).
- bits 28–29: component order `sel` (absolute rotation only).
- The time scale is not the clip's length (skM1_nurm_swim.anm: 273 against a length of 1.8), so key times are quantised to scale/65535. [LOCAL]

### Values [EXE2 0x14068ae2c–0x14068af2a, 0x14068b2e0–0x14068b9af]

- Values come from the stream in packs of 4, through four separate queues: absolute T, delta T, absolute R, delta R.
- When a queue is empty, the next pack is read at the current stream position: 32 bytes for an absolute pack (4 low words, then 4 high words), 16 bytes for a delta pack.
- Before any key the ranges are scaled once: RangeVector by (9.536752e-07, 2.3841864e-07, 2.3841864e-07), that is 1/(2^20−1) and 1/(2^22−1); RangeDeltaV and RangeDeltaQ by (0.0009775171, 0.0004885198, 0.0004885198), 1/1023 and 1/2047.
- Every component is then `raw · scaledRange + min` in float32 (a multiply, then an add; no fused operation).
- Absolute T: the 20/22/22-bit fields with RangeVector and MinVector.
- Delta T: the 10/11/11-bit fields with RangeDeltaV and MinDeltaV, added to the channel's previous key.
- Absolute R:
  - a = A · 1.3487004e-06 − 0.70710677, b = B · 3.3717487e-07 − 0.70710677, c = C · 3.3717487e-07 − 0.70710677 (the scales are √2/(2^20−1) and √2/(2^22−1));
  - d = √max(0, ((1 − a²) − b²) − c²);
  - with arr = (a,b,c,d): q.x = arr[sel], q.y = arr[sel^1], q.z = arr[sel^2], q.w = arr[sel^3].
- Delta R: the 10/11/11-bit fields with RangeDeltaQ and MinDeltaQ, w = √max(0, ((1 − x²) − y²) − z²), then Q = Q_prev ⊗ dQ with each component summed in this order:
  - x = ((pw·dx + px·dw) + py·dz) − pz·dy;
  - y = ((py·dw + pw·dy) + pz·dx) − px·dz;
  - z = ((pz·dw + pw·dz) + px·dy) − py·dx;
  - w = ((pw·dw − px·dx) − py·dy) − pz·dz.
- Delta products are not renormalised; over every S2 clip |q| stays within 6.9e-6 of 1. [LOCAL]
- Before a channel's first key its state is T = 0, Q = identity, so a track may start with a delta.

### Playback [EXE2 0x14068b0dc–0x14068b1e0, 0x14068b230–0x14068b9ea, 0x14068ba90–0x14068bc36]

- Each bone keeps, per channel, a previous and a next key (time and value); at a reset both are time −1 with T = 0 and Q = identity (0x14101f5f0, 0x14101f600).
- A time earlier than the last evaluated one resets the state and decodes from the start.
- Headers are read in stream order while the header's channel's next key is due (next time ≤ t); reading one moves next to previous and decodes the new next key.
- When the replaced key is the reset key (time −1), the previous value becomes the new key's value too, so a channel holds its first key's value before that key's time.
- The encoder writes each header no earlier than the key it replaces falls due (a first key counting as due at time 0), so per-channel evaluation equals the stream's in 27,290 of the 27,291 S2 values. [LOCAL]
- The exception is `rec_env_prisonMaze_return_cs_failJesseJackTrunk_1_polish_Jesse_3.anm`, whose first keys sit at 0.0333 s: bone 0's second header blocks the other bones' first keys until then, so before 0.0333 s those bones keep the reset state, not their first key. [LOCAL] [INF]
- Translation: f = (t − tp) · (1/(tn − tp)), T = p + f·(n − p).
- Rotation: the same f; s = 1 if n·p ≥ 0, else −1 (0x140ca5b10); q = p·(1 − f) + n·(s·f), normalised by 1/√|q|²; the dot product and |q|² are summed x, y, z, w in order.
- The fraction is never clamped: past a channel's last key the exe extrapolates along its last segment.
- The value's mirror bit (controller flag 0x8000000, read at 0x14068ad37) multiplies T.x, Q.y and Q.z by −1 after evaluation, as S1's keys; bones map through the skeleton's mirror index, and a bone the skeleton lacks is skipped (0xffff); the skeleton is the agent's run-time one, which lacks the joints no mesh of the agent names, the wrists of most characters among them ([s2/frame](../../s2/frame.md) "Skeletons keep their meshes' joints").
- An additive value (flag 0x10000) scales T by the bone's weight and slerps Q from identity by it (0x14038e6f0), as S1's.
- The translation scaling rule of "Animation → bone transforms" applies to the result.

### Checked against the exe [ORACLE2 ep201 Treasure Room Intro, Jesse]

- Jesse played `skM1_action_jesseSpinAttackKillsZombieWithSword.anm` (body, bones 0–41) and `jesse_face_moodAngryA.anm` (face, nine bones) alone at priority 20000, paused at four times each, plain and mirrored.
- His bones' world positions, read through a helper agent attached to each bone, equal the decoder's keys under the playback, translation-scaling, mirroring and skeleton rules above to within 6.1e-6 m in 7 of the 8 samples, and his bones' rotations to within 0.07°.
- In the eighth (plain, 1.3 s) joint 0's rotation differs by 0.028°, moving the bones below it by up to 3.2e-4 m; taking joint 0 from the clip's root value (kind 9) instead removes that difference there but not in the mirrored samples, so which layer drives joint 0 between keys is open. [INF]
- Three bones (pelvis, knee_R, ankle_R) differ by 0.025–0.065° in rotation alone, with their children's positions equal, a twist about the bone; the cause is not traced. [INF]
- The exe updates a skeleton's bone nodes only while the agent is in view: off screen a bone's node keeps the pose of the last frame it was seen, and Jesse's walk animator poses his limbs over a clip while he is not moved. [ORACLE2 ep201 Treasure Room Intro, Jesse]

### Counts [LOCAL cspk2_sweep]

- Every copy of every S2 archive: 29,804 `.anm` files hold 27,291 CSPK2 values with 476,439 bones, 952,878 channels and 34,387,056 keys; every one decodes, and every value stream is used exactly.
- Every bone has keys on both channels; no channel has two keys at one time or times that go down.
- 106 channels start after time 0, by at most 0.0333 s.
- 227,009 channels end before their clip's length (by up to 21 s), and in 1,575 of them the last segment moves, so the exe extrapolates until the clip ends; most gaps are under one quantisation step of the time scale.

## Interpolation of skeletal samples [EXE 0x83c6a0] [LOCAL]

- S1 skeletal data uses only tangent modes 2 and 1: uncompressed SkeletonPoseValue bone samples have mode 2 ×10,032,023 and mode 1 ×7,362 (6,087 of them on the last key); kind-9 and kind-3 keys have mode 2 ×289,381 and mode 1 ×187. [LOCAL]
- The spline modes 3 and 4 don't occur in `.anm` clips; chore `SkeletonPoseValue`s use all four (see [chore-values](../chore-values.md)). [LOCAL]
- Mode 1 appears mid-clip on 1,275 SkeletonPoseValue samples and 27 keys. [LOCAL]
- A mode-1 lower sample holds until the next sample. [EXE 0x83c6a0]
- A segment with mode 2 below and mode 1 above (the 6,087 last-key cases) is a reflected-end spline: T is the same as linear, Q slightly off the slerp. [EXE 0x83c6a0]
- At 30 fps the holds show as single-frame holds. [INF]

## Joint 0 comes from the pose layer [EXE 0x692470, 0x68e030, 0x693a10, 0x6939c0]

- The full skeleton update (`SkeletonInstance` 0x692470) calls only the pose mixer (0x68e030). [EXE 0x692470, 0x68e030]
- The root mixer (0x693a10) runs only on a root-only path (0x6939c0, when +0x54 is 0). [EXE 0x693a10, 0x6939c0]
- On 223 character clips the root channel and the pose's joint 0 are identical at their keys, so joint 0 is evaluated from the pose layer. [LOCAL]

## Open

- Whether S1's 18 non-homogeneous kind-3 values ever take effect; it depends on the order values are added. [INF]

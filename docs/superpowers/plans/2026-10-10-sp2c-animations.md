# SP2c — S1 Animations → glTF Clips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert S1 `.anm` files (Animation v4) to glTF clips (`.glb`) that animate a given skeleton's joint nodes, following the engine's own bone-transform rules, plus a JSON sidecar for the non-skeletal values. Every source `.anm` must also round-trip byte-exactly through the 2a reader.

**Architecture:**
- **Reader (`telltale`):**
  - A `CompressedSkeletonPoseKeys` codec keeps the compressed blob verbatim. Today 10,783 of 26,083 S1 `.anm` files fail with `unknown type "CompressedSkeletonPoseKeys"`.
  - A typed view `AnimationS1` decodes:
    - both skeletal formats into one `SkeletalSamples` shape (bones × samples × stored T and Q);
    - `KeyframedValue<Transform>` into `TransformKeys`.
- **Converter (`mcsm_convert`):** `convertAnimationS1` applies the engine's per-bone rule against a `SkeletonInfo`:
  - local T = R·(S·Ts), local Q = Qs;
  - additive layers are kept in stored space;
  - root values form their own layer.

  It writes the skeleton's joint hierarchy as nodes, using the same naming as the mesh GLBs, with one glTF animation per layer.
- **CLI:** `mcsm convert --skeleton <name.skl>` converts the matched `.anm` files against that skeleton. Without `--skeleton`, `.anm` files are skipped and counted, because an animation doesn't name its skeleton. Per-character binding comes from props in plan 2d.

**Tech Stack:** Dart 3.13; no new dependencies. Khronos glTF-Validator (`research/2026-10-10/gltfval`, uncapped) for dev-time checks only.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md` (plan 2c, "Animations → `.glb` clip files"). Formats: `docs/formats/visual.md`, sections "Animation", "Animation → bone transforms" and "CompressedSkeletonPoseKeys (S1)". Evidence: `research/2026-10-10/REPORT-anim-translation.md`.

## Global Constraints

- `telltale` stays free of Flutter and FFI. `mcsm_convert` has no Flutter dependency.
- **Byte-exactness:** an `.anm` that converts must also re-serialize byte-for-byte through `MetaFile.toBytes()`. The compressed blob is kept verbatim as a `Uint8List`.
- **Value kinds:** the top byte of a value's flags is its kind:

  | Kind | Meaning | Where it goes |
  |---|---|---|
  | 8 | skeleton pose (`SkeletonPoseValue`, `CompressedSkeletonPoseKeys`) | clip |
  | 9 | root `KeyframedValue<Transform>`; drives skeleton node 0 | clip |
  | 3 | single bone `KeyframedValue<Transform>`, named by the bone | clip |
  | 4 | mover (agent space) | sidecar |
  | 5 | property | sidecar |
  | other | | sidecar |

  Flag 0x200 means homogeneous. Flag 0x10000 means additive.
- **Bone transform rule.** For joint b: `P = localPos`, `L = |P|`, `A = animTranslationScale`.
  - `S = L > 1e-6 ? L : 1`.
  - `R`: if L > 1e-6, `n = P/L` and `m = normalize(n / A)` (per-axis divide). If `n·m < 1` and `|m × n| > 1e-12`, R = quat(axis `normalize(m × n)`, angle `acos(min(n·m, 1))`). Otherwise R = identity.
  - **Homogeneous, non-additive:** local T = R·(S·Ts), local Q = normalize(Qs).
  - **Non-homogeneous** (0x200 clear on the value, or on the SPV bone entry): local T = A ⊙ Ts, Q = normalize(Qs).
  - **Additive** (0x10000): keep Ts and normalize(Qs) as stored (stored space). The clip carries S and R per joint in its extras, so the harness can compose `T' = T + Q·Ta`, `Q' = Q ⊗ Qa`, then `R·(S·T')`.
  - Quaternion·vector is `v + w·t + u×t` with `t = 2·(u×v)` (GameApp 0x675a00).
- **Layers:** one glTF animation per (layer, additive) pair that has at least one channel:

  | glTF animation | Holds |
  |---|---|
  | `<stem>` | kinds 8 and 3, non-additive |
  | `<stem>#additive` | kinds 8 and 3, additive |
  | `<stem>#root` | kind 9, non-additive |
  | `<stem>#root+additive` | kind 9, additive |

  The root value and the pose's own joint-0 track are kept apart because the engine's root-mixer order isn't traced. The animation's extras say `{layer, additive, space: 'local' | 'stored'}`.
- **Joint naming:** clip nodes are named exactly as mesh GLB joints: `names?.nameOf(sym) ?? hex64(sym)`, via one shared helper.
- **glTF rules for clips:**
  - Sampler input times are strictly increasing; equal consecutive times collapse to the last key. Decreasing times are a `TelltaleFormatError`.
  - The input accessor carries min/max.
  - Rotation keys are unit length and hemisphere-continuous (negate a key whose dot with the previous key is < 0).
  - Animation buffer views have no `target`.
  - Interpolation is LINEAR. A `KeyframedValue` whose keys all have `mbInterpolateToNextKey == false` is STEP.
- **Nothing is dropped silently:**
  - animated bones not in the skeleton go in the clip's `extras.unboundBones`;
  - two values driving the same joint in the same layer go in `extras.conflicts` (the first is kept);
  - kind 4/5/other values go in the sidecar.

## Review Focus

1. **Compressed sample order:** for j in 0..K−1, emit `runs[j]` delta samples, then absolute sample j if j < V. A file whose first run is non-zero starts with deltas from identity. Test: `CSPK: deltas before the first absolute start from identity` (Task 2).
2. **Zero-length bones** (Jesse's eyes): translation × 1, never × 0. Test: `zero-length bone keeps stored translation; others scale by |P|` (Task 3).
3. **Non-uniform `mAnimTranslationScale`:** R must rotate m onto n. Test: `BoneAdjust: non-uniform anim scale rotates m onto n` (Task 3).
4. **Duplicate sample times and sign-flipped quaternions:** glTF needs strictly increasing input and slerp needs hemisphere-continuous keys. Tests: `duplicate times collapse to the last key`, `rotation keys are hemisphere-continuous` (Task 3).
5. **Bones missing from the skeleton:** listed in `extras.unboundBones`, and the other bones still animate. Test: `unbound bones are listed, others animate` (Task 3).

---

## File Structure

```
packages/telltale/lib/src/meta/codecs.dart              + CompressedSkeletonPoseKeys custom codec
packages/telltale/lib/src/assets/cspk_s1.dart           decodeCspkS1(Uint8List) → SkeletalSamples
packages/telltale/lib/src/assets/animation_s1.dart      AnimationS1, AnimValueS1, AnimValueKind, SkeletalSamples, TransformKeys
packages/telltale/lib/src/assets/skeleton_info.dart     + Joint.animTranslationScale
packages/telltale/lib/telltale.dart                     + exports
packages/telltale/test/meta/codecs_chore_test.dart      + CSPK value round-trip (animation() builder widened)
packages/telltale/test/meta/meta_gamedata_test.dart     + ('anm', 10, 0)
packages/telltale/test/support/cspk_encoder.dart        test-only CSPK S1 encoder
packages/telltale/test/assets/animation_test.dart       CSPK, SPV and KeyframedValue<Transform> decoding (synthetic)
packages/telltale/test/assets/assets_gamedata_test.dart + Jesse animations decode
packages/mcsm_convert/lib/src/skeleton_nodes.dart       addSkeletonNodes (shared by mesh + anim), jointName
packages/mcsm_convert/lib/src/anim/bone_adjust.dart     BoneAdjust.of(Joint): S, R, apply()
packages/mcsm_convert/lib/src/anim/anim_convert.dart    convertAnimationS1 → ConvertedAnimation{glb, sidecar}
packages/mcsm_convert/lib/src/gltf/gltf_builder.dart    + addAnimation
packages/mcsm_convert/lib/src/gltf/gltf_validate.dart   + animation checks
packages/mcsm_convert/lib/mcsm_convert.dart             + exports
packages/mcsm_convert/test/support/meta_fixtures.dart   skeletonFile(+ localPos, animScale)
packages/mcsm_convert/test/anim_test.dart
packages/mcsm_convert/test/anim_gamedata_test.dart      Jesse clips: valid; feet on floor, sane height
tools/mcsm/lib/src/convert_job.dart                     + .anm with a skeleton
tools/mcsm/lib/src/commands/convert_command.dart        + --skeleton
tools/mcsm/test/convert_command_test.dart               + anm cases
tools/mcsm/test/support/asset_bytes.dart                + skeletonBytes, animationBytes
docs/reports/2026-10-10-sp2c-anim-sweep.md
```

---

### Task 1: `CompressedSkeletonPoseKeys` codec; `.anm` byte-exact sweep

**Files:**
- Modify: `packages/telltale/lib/src/meta/codecs.dart` (next to the other `customCodecs[...]` entries)
- Modify: `packages/telltale/test/meta/codecs_chore_test.dart`
- Modify: `packages/telltale/test/meta/meta_gamedata_test.dart`

**Interfaces:**
- Produces: in `Animation.extra['values']`, a `CompressedSkeletonPoseKeys` value is a `Uint8List`: the blob after its `u32` size. The writer emits `u32 length` + bytes.

- [ ] **Step 1: Failing test.** In `codecs_chore_test.dart`:
  - Widen the `animation()` builder to accept any value: `List<(String, List<Object?>)> values`.
  - Add `import 'dart:typed_data';` at the top.
  - Add:

```dart
  test('Animation with a CompressedSkeletonPoseKeys value keeps the blob verbatim', () {
    final blob = Uint8List.fromList(List.generate(40, (i) => i * 7 & 0xff));
    final a = rt('Animation', animation(values: [('CompressedSkeletonPoseKeys', [blob])])) as MetaObject;
    expect((a.extra['values'] as List).single, blob);
  });
```

- [ ] **Step 2: Run, expect FAIL.** `cd packages/telltale && dart test test/meta/codecs_chore_test.dart`. Expected: fails with `unknown type "CompressedSkeletonPoseKeys"`.
- [ ] **Step 3: Implement.** In `codecs.dart`, beside `customCodecs['JiraRecordManager']`:

```dart
  // S1 compressed skeletal keys: u32 size + opaque blob (decoded by assets/cspk_s1.dart).
  customCodecs['CompressedSkeletonPoseKeys'] = CustomCodec(
    (r, _) => r.rawBytes(r.u32()),
    (w, _, v) {
      final b = v as Uint8List;
      w
        ..u32(b.length)
        ..bytes(b);
    },
  );
```

- [ ] **Step 4: Run, expect PASS.** Same command. Expected: all pass.
- [ ] **Step 5: Gamedata sweep.**
  - Add `('anm', 10, 0),` to the list in `meta_gamedata_test.dart`, then run `cd packages/telltale && dart test test/meta/meta_gamedata_test.dart`. Expected: `anm: 2609 parsed, 0 failures`.
  - Run the full check with the AOT tool: `dart compile exe tools/mcsm/bin/mcsm.dart -o $SCRATCH/mcsm && $SCRATCH/mcsm json s1 --glob '*.anm' --check`. Expected: `26083 files, 0 failed`.
  - Any failure is a new finding: diagnose it with systematic-debugging, and don't widen the codec blindly.
- [ ] **Step 6: Commit.** `git commit -m "Read S1 CompressedSkeletonPoseKeys verbatim; .anm round-trips byte-exactly"`

### Task 2: `AnimationS1` typed view; S1 compressed-key decoder

**Files:**
- Create: `packages/telltale/lib/src/assets/cspk_s1.dart`, `packages/telltale/lib/src/assets/animation_s1.dart`
- Create: `packages/telltale/test/support/cspk_encoder.dart`, `packages/telltale/test/assets/animation_test.dart`
- Modify: `packages/telltale/lib/telltale.dart` (export both), `packages/telltale/test/assets/assets_gamedata_test.dart`

**Interfaces:**
- Consumes: Task 1's `Uint8List` value.
- Produces (public constructors, so converter tests can build values without MetaStream):

```dart
/// Bones × samples of stored (not yet bone-adjusted) local transforms.
class SkeletalSamples {
  SkeletalSamples(this.bones, this.boneFlags, this.times, this.translations, this.rotations);
  final List<int> bones;              // bone symbols (CRC-64 of name)
  final List<int> boneFlags;          // SPV BoneEntry.mFlags; for CSPK, the value's flags repeated
  final Float32List times;            // S, seconds, non-decreasing
  final Float32List translations;     // S × B × 3
  final Float32List rotations;        // S × B × 4 (x, y, z, w)
  int get boneCount => bones.length;
  int get sampleCount => times.length;
}
/// Keys of a KeyframedValue<Transform> (root, single bone or mover).
class TransformKeys {
  TransformKeys(this.times, this.interpolate, this.translations, this.rotations);
  final Float32List times; final List<bool> interpolate;
  final Float32List translations;     // n × 3
  final Float32List rotations;        // n × 4
}
SkeletalSamples decodeCspkS1(Uint8List blob, {int flags = 0});  // throws TelltaleFormatError
enum AnimValueKind { skeleton, root, bone, mover, property, other } // 8, 9, 3, 4, 5, else
class AnimValueS1 {
  AnimValueS1({required this.type, required this.flags, required this.name, this.raw, this.skeletal, this.transformKeys});
  final String type; final int flags;
  final int name;                     // valueNames[i]; if names are omitted, the value's own mName
  final Object? raw;                  // MetaObject / Uint8List as read (null when built directly)
  final SkeletalSamples? skeletal;    // SkeletonPoseValue / CompressedSkeletonPoseKeys
  final TransformKeys? transformKeys; // KeyframedValue<Transform>
  AnimValueKind get kind;             // from flags >> 24
  bool get additive => flags & 0x10000 != 0;
  bool get homogeneous => flags & 0x200 != 0;
}
class AnimationS1 {
  AnimationS1({required this.name, required this.length, required this.additiveMask, required this.flags, required this.values});
  factory AnimationS1.fromMeta(MetaFile f);          // throws if root isn't Animation
  final int name; final double length; final double additiveMask; final int flags;
  final List<AnimValueS1> values;
}
```

- [ ] **Step 1: Test-only encoder.** `test/support/cspk_encoder.dart` writes the S1 layout from `docs/formats/visual.md` ("CompressedSkeletonPoseKeys (S1)"). It takes raw quantised fields, so the tests control every bit:

```dart
import 'dart:typed_data';

/// One bone's raw quantised absolute fields: translation (20/22/22 bits) and rotation xyz (same widths).
typedef AbsRaw = ({int tx, int ty, int tz, int qx, int qy, int qz});
/// One bone's raw delta fields: 10/11/11 bits each for translation and rotation.
typedef DeltaRaw = ({int tx, int ty, int tz, int qx, int qy, int qz});

Uint8List encodeCspkS1({
  required List<int> bones,                  // length B, multiple of 4
  required List<double> times,               // S
  required List<List<AbsRaw>> absolutes,     // V × B
  required List<List<DeltaRaw>> deltas,      // (S − V) × B
  required List<int> runs,                   // K, sum(runs) + V == S (not enforced, so tests can break it)
  List<double> minDV = const [0, 0, 0, 0], List<double> rngDV = const [1023, 2047, 2047, 0],
  List<double> minDQ = const [0, 0, 0, 0], List<double> rngDQ = const [1023, 2047, 2047, 0],
  List<double> minV = const [0, 0, 0, 0], List<double> rngV = const [1048575, 4194303, 4194303, 0],
  int extraBytes = 0,                        // appended garbage, for the size-mismatch test
}) {
  final b = bones.length, s = times.length, v = absolutes.length, k = runs.length;
  final size = 0x80 + 8 * b + 16 * b * v + 8 * b * (s - v) + 4 * s + 4 * k + extraBytes;
  final d = ByteData(size);
  var o = 0;
  for (final vec in [minDV, rngDV, minDQ, rngDQ, minV, rngV]) {
    for (final c in vec) { d.setFloat32(o, c, Endian.little); o += 4; }
  }
  for (final x in [b, s, v, k]) { d.setInt32(o, x, Endian.little); o += 4; }
  o = 0x80;
  for (final bone in bones) { d.setUint64(o, bone, Endian.little); o += 8; }
  int lo(int x, int bits) => x & ((1 << bits) - 1);
  int hi(int x, int bits) => (x >> bits) & ((1 << bits) - 1);
  for (final sample in absolutes) {
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        final f = sample[4 * g + lane];
        final w0 = lo(f.tx, 10) | lo(f.ty, 11) << 10 | lo(f.tz, 11) << 21;
        final w1 = hi(f.tx, 10) | hi(f.ty, 11) << 10 | hi(f.tz, 11) << 21;
        final w2 = lo(f.qx, 10) | lo(f.qy, 11) << 10 | lo(f.qz, 11) << 21;
        final w3 = hi(f.qx, 10) | hi(f.qy, 11) << 10 | hi(f.qz, 11) << 21;
        for (final (i, w) in [(0, w0), (1, w1), (2, w2), (3, w3)]) {
          d.setUint32(o + 16 * i + 4 * lane, w, Endian.little);
        }
      }
      o += 64;
    }
  }
  for (final sample in deltas) {
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        final f = sample[4 * g + lane];
        d.setUint32(o + 4 * lane, f.tx | f.ty << 10 | f.tz << 21, Endian.little);
        d.setUint32(o + 16 + 4 * lane, f.qx | f.qy << 10 | f.qz << 21, Endian.little);
      }
      o += 32;
    }
  }
  for (final t in times) { d.setFloat32(o, t, Endian.little); o += 4; }
  for (final r in runs) { d.setUint32(o, r, Endian.little); o += 4; }
  return d.buffer.asUint8List();
}
```

- [ ] **Step 2: Failing tests.** `test/assets/animation_test.dart`:

```dart
import 'dart:math';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/cspk_encoder.dart';

const half20 = 524288, half22 = 2097152; // raw values that dequantise to ≈ 0 rotation xyz
AbsRaw abs(int tx, int ty, int tz) => (tx: tx, ty: ty, tz: tz, qx: half20, qy: half22, qz: half22);
const DeltaRaw zeroDelta = (tx: 0, ty: 0, tz: 0, qx: 0, qy: 0, qz: 0);

void main() {
  final bones = [11, 12, 13, 14];

  test('CSPK: absolute then delta; T adds, Q composes (Hamilton, prev ⊗ delta)', () {
    final blob = encodeCspkS1(
      bones: bones, times: [0, 1 / 30],
      absolutes: [[abs(5, 7, 9), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)]],
      deltas: [[(tx: 1, ty: 2, tz: 3, qx: 0, qy: 0, qz: 2047), zeroDelta, zeroDelta, zeroDelta]],
      runs: [0, 1],
      rngDQ: [1, 1, 0.5, 0], // delta q.z = 2047 * 0.5 / 2047 = 0.5 → 60° about Z
    );
    final s = decodeCspkS1(blob, flags: 0x08000200);
    expect(s.bones, bones);
    expect(s.boneFlags, List.filled(4, 0x08000200));
    expect(s.sampleCount, 2);
    expect(s.translations.sublist(0, 3), [5, 7, 9]);
    expect(s.translations.sublist(12, 15), [6, 9, 12]);
    final q1 = s.rotations.sublist(16, 20); // sample 1, bone 0
    expect(q1[0], closeTo(0, 1e-5));
    expect(q1[1], closeTo(0, 1e-5));
    expect(q1[2], closeTo(0.5, 1e-5));
    expect(q1[3], closeTo(sqrt(0.75), 1e-5));
  });

  test('CSPK: deltas before the first absolute start from identity', () {
    final blob = encodeCspkS1(
      bones: bones, times: [0, 1 / 30],
      absolutes: [[abs(5, 7, 9), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)]],
      deltas: [[(tx: 1, ty: 2, tz: 3, qx: 0, qy: 0, qz: 0), zeroDelta, zeroDelta, zeroDelta]],
      runs: [1],
    );
    final s = decodeCspkS1(blob);
    expect(s.translations.sublist(0, 3), [1, 2, 3]); // identity + delta
    expect(s.rotations.sublist(0, 4), [0, 0, 0, 1]);
    expect(s.translations.sublist(12, 15), [5, 7, 9]); // then the absolute sample
  });

  test('CSPK: size mismatch throws', () {
    final blob = encodeCspkS1(
      bones: bones, times: [0], absolutes: [[abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)]],
      deltas: [], runs: [0], extraBytes: 4,
    );
    expect(() => decodeCspkS1(blob), throwsA(isA<TelltaleFormatError>()));
  });

  test('CSPK: runs + V != S throws', () {
    final blob = encodeCspkS1(
      bones: bones, times: [0, 1], absolutes: [[abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)]],
      deltas: [[zeroDelta, zeroDelta, zeroDelta, zeroDelta]], runs: [0],
    );
    expect(() => decodeCspkS1(blob), throwsA(isA<TelltaleFormatError>()));
  });

  test('AnimationS1 exposes kinds and decodes SPV and KeyframedValue<Transform>', () {
    final a = AnimationS1.fromMeta(animFile(values: [
      ('SkeletonPoseValue', [spv(bones: [21, 22], frames: [
        [([0, 0, 0, 1], [0, 1, 0]), ([0, 0, 0, 1], [1, 0, 0])],
        [([0, 0, 0.6, 0.8], [0, 1, 0]), ([0, 0, 0, 1], [2, 0, 0])],
      ])], 0x08000200),
      ('KeyframedValue<Transform>', [kvTransform(keys: [(0.0, true, [0, 0, 0, 1], [0, 0.98, 0]), (0.5, false, [0, 0, 0, 1], [0, 1, 0])])], 0x09080200),
    ]));
    expect(a.values.map((v) => v.kind), [AnimValueKind.skeleton, AnimValueKind.root]);
    expect(a.values.first.homogeneous, isTrue);
    final s = a.values.first.skeletal!;
    expect(s.bones, [21, 22]);
    expect(s.boneFlags, [0x200, 0x200]); // from BoneEntry.mFlags
    expect(s.times[0], 0);
    expect(s.times[1], closeTo(1 / 30, 1e-7)); // stored as f32
    expect(s.translations.sublist(9, 12), [2, 0, 0]);
    expect(s.rotations.sublist(8, 12), [0, 0, closeTo(0.6, 1e-6), closeTo(0.8, 1e-6)]);
    final k = a.values.last.transformKeys!;
    expect(k.times, [0, 0.5]);
    expect(k.interpolate, [true, false]);
    expect(k.translations[1], closeTo(0.98, 1e-6));
    expect(a.values.last.skeletal, isNull);
  });
}
```

  Add the builders `animFile`, `spv` and `kvTransform` at the bottom of the test file:
  - `animFile` wraps an `Animation` in an MSV5 file the same way `metaFileOf` does in `packages/mcsm_convert/test/support/meta_fixtures.dart`. It takes `(type, values, flags)` triples, setting `valueFlags` from the triple and `valueNames` to `MetaSymbol(0)`.
  - `spv` builds `SkeletonPoseValue`:
    - `mBones`: `SkeletonPoseValue::BoneEntry {mName: MetaSymbol(b), mFlags: 0x200}`;
    - `mSamples`: `SkeletonPoseValue::Sample {mTime: i/30, mRecipTimeToNextSample: 30.0, mValues: [Transform{mRot, mTrans}], mTangents: [0 per bone]}`.
  - `kvTransform` builds `KeyframedValue<Transform>` shaped like `kvFloat()` in `codecs_chore_test.dart`. Its samples are `KeyframedValue<Transform>::Sample {mTime, mbInterpolateToNextKey, mTangentMode: 0, mValue: Transform}`, and `mRecipTimeToNextSample` is omitted (member flag 0x1, not serialised). `mMinVal`/`mMaxVal` are identity Transforms.
- [ ] **Step 3: Run, expect FAIL.** `cd packages/telltale && dart test test/assets/animation_test.dart`. Expected: compile errors: `decodeCspkS1`/`AnimationS1` aren't defined.
- [ ] **Step 4: Implement** `cspk_s1.dart`. Follow the layout, dequantisation and sample order in `docs/formats/visual.md` exactly. The Python reference is `research/2026-10-10/visual/cspk1.py`; port the logic, not the code style.
  - **Size check:** `end = 0x80 + 8B + 16BV + 8B(S−V) + 4S + 4K` must equal `blob.length`, and `sum(runs) + V == S`. Otherwise throw `TelltaleFormatError('CompressedSkeletonPoseKeys: …')` with the numbers.
  - **Sanity checks:** `B % 4 == 0`, and B, S, V, K ≥ 0.
  - **Accumulation:** do the delta accumulation in double precision, and store into the `Float32List` outputs per sample.
  - **Hamilton product** `prev ⊗ delta`:
    - x = pw·dx + px·dw + py·dz − pz·dy
    - y = pw·dy + py·dw + pz·dx − px·dz
    - z = pw·dz + pz·dw + px·dy − py·dx
    - w = pw·dw − px·dx − py·dy − pz·dz
  - `boneFlags` = `flags` repeated B times.

  Then implement `animation_s1.dart`:
  - `AnimationS1.fromMeta` reads `mName`, `mLength`, `mAdditiveMask`, `mFlags`, and `extra['values' | 'valueFlags' | 'valueNames']`.
  - **Value name:** `valueNames[i].crc`. When `valueNames` is null, use the value's own `AnimationValueInterfaceBase.mName`; it sits under `Baseclass_AnimatedValueInterface<T>` → `Baseclass_AnimationValueInterfaceBase` for `KeyframedValue`, and directly under `Baseclass_AnimationValueInterfaceBase` for SPV; 0 for CSPK.
  - **`skeletal`:**
    - for `SkeletonPoseValue`: bones from `mBones[*].mName.crc`, boneFlags from `mBones[*].mFlags`, times from `mSamples[*].mTime`, T and Q from `mValues[b].mTrans` / `.mRot`. Each sample must have `mValues.length == bones.length`, else throw `TelltaleFormatError`.
    - for `CompressedSkeletonPoseKeys`: `decodeCspkS1(raw, flags: valueFlags[i])`.
  - **`transformKeys`** for `KeyframedValue<Transform>`: from `mSamples[*]`.
  - **NaN floats:** floats may arrive as `MetaF32Bits` (NaN bits). A NaN in a pose or key is a `TelltaleFormatError` naming the value. If `value.dart` has a numeric accessor, use it; otherwise check `is MetaF32Bits`.
- [ ] **Step 5: Run, expect PASS.** Same command. Expected: 5/5.
- [ ] **Step 6: Gamedata test.** In `assets_gamedata_test.dart`, add:

```dart
  test('Jesse animations decode; |q| ≈ 1; bones resolve in skM1_jesse.skl', () {
    final skl = SkeletonInfo.fromMeta(load('skM1_jesse.skl'));
    var compressed = 0, uncompressed = 0;
    final anims = [for (final c in vfs.allCopies()) c.first.name]
        .where((n) => n.toLowerCase().contains('jesse') && n.endsWith('.anm')).toList()..sort();
    for (final n in anims.take(150)) {
      for (final v in AnimationS1.fromMeta(load(n)).values) {
        final s = v.skeletal;
        if (s == null) continue;
        v.type == 'CompressedSkeletonPoseKeys' ? compressed++ : uncompressed++;
        final q = s.rotations;
        for (var i = 0; i < q.length; i += 4) {
          expect(sqrt(q[i] * q[i] + q[i + 1] * q[i + 1] + q[i + 2] * q[i + 2] + q[i + 3] * q[i + 3]), closeTo(1, 1e-3), reason: n);
        }
      }
    }
    expect(compressed, greaterThan(0));
    expect(uncompressed, greaterThan(0));
  });
```

  Use the file's existing `load`/`vfs` helpers, and add `import 'dart:math';`. Run `cd packages/telltale && dart test test/assets/assets_gamedata_test.dart`. Expected: pass. If either count is 0, widen the name filter; don't weaken the assertions.
- [ ] **Step 7: Commit.** `git commit -m "Add AnimationS1 view and S1 compressed skeletal key decoder"`

### Task 3: Bone adjust, shared skeleton nodes, `convertAnimationS1`, validator animation checks

**Files:**
- Modify: `packages/telltale/lib/src/assets/skeleton_info.dart` (`Joint.animTranslationScale` from `mAnimTranslationScale`)
- Create: `packages/mcsm_convert/lib/src/skeleton_nodes.dart`, `lib/src/anim/bone_adjust.dart`, `lib/src/anim/anim_convert.dart`
- Modify: `lib/src/mesh/mesh_convert.dart` (use `addSkeletonNodes`), `lib/src/gltf/gltf_builder.dart`, `lib/src/gltf/gltf_validate.dart`, `lib/mcsm_convert.dart`
- Modify: `test/support/meta_fixtures.dart` (`skeletonFile` gains `localPos` and `animScale`)
- Create: `test/anim_test.dart`; modify `test/gltf_test.dart`

**Interfaces:**
- Consumes: Task 2's `AnimationS1`, `AnimValueS1`, `SkeletalSamples`, `TransformKeys`; `SkeletonInfo`, `Joint`.
- Produces:

```dart
// telltale
class Joint { …; final List<double> animTranslationScale; }   // positional, after localQuat
// mcsm_convert
String jointName(int symbol, SymbolNames? names);              // names?.nameOf(symbol) ?? hex64(symbol)
List<int> addSkeletonNodes(GltfBuilder b, SkeletonInfo s, SymbolNames? names); // node index per joint
class BoneAdjust {
  const BoneAdjust(this.scale, this.rotation);
  factory BoneAdjust.of(Joint j);
  final double scale; final List<double> rotation;             // x, y, z, w
  List<double> apply(double x, double y, double z);            // R·(S·v)
}
List<double> quatRotate(List<double> q, double x, double y, double z); // GameApp 0x675a00
class ConvertedAnimation { ConvertedAnimation(this.glb, this.sidecar); final Uint8List glb; final Map<String, Object?> sidecar; }
ConvertedAnimation convertAnimationS1(AnimationS1 anim, {required SkeletonInfo skeleton, required String name, String? skeletonName, SymbolNames? names});
// GltfBuilder
int addAnimation(Map<String, Object?> a);
```

- [ ] **Step 1: Fixture.** `skeletonFile(List<(String, int)> joints, {List<List<double>>? localPos, List<List<double>>? animScale})`. The defaults stay (0,1,0) and (1,1,1) per joint. Write `mAnimTranslationScale` from `animScale`, and `mGlobalTranslationScale` with the same value (`mLocalTranslationScale` (1,1,1)), so the file stays self-consistent.
- [ ] **Step 2: Failing tests.** `test/anim_test.dart`:

```dart
import 'dart:math';
import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/meta_fixtures.dart';

final root = crc64OfName('root'), arm = crc64OfName('arm'), eye = crc64OfName('eye');

SkeletonInfo skel({List<double> armScale = const [1, 1, 1]}) => SkeletonInfo.fromMeta(skeletonFile(
      [('root', -1), ('arm', 0), ('eye', 0)],
      localPos: [[0, 0.77, 0], [0, 2, 0], [0, 0, 0]],
      animScale: [[1, 1, 1], armScale, [1, 1, 1]],
    ));

AnimValueS1 pose(List<int> bones, List<double> times, List<List<(List<double> q, List<double> t)>> frames,
        {int flags = 0x08000200}) =>
    AnimValueS1(
      type: 'SkeletonPoseValue', flags: flags, name: 0,
      skeletal: SkeletalSamples(bones, List.filled(bones.length, flags & 0x200), Float32List.fromList(times),
          Float32List.fromList([for (final f in frames) for (final (_, t) in f) ...t]),
          Float32List.fromList([for (final f in frames) for (final (q, _) in f) ...q])),
    );

AnimationS1 anim(List<AnimValueS1> values) =>
    AnimationS1(name: 0, length: 1, additiveMask: 0, flags: 0, values: values);

/// Output floats of channel (node, path) in glTF animation [animName].
List<double> channel(({Map<String, Object?> json, Uint8List bin}) p, String animName, int node, String path) {
  final a = (p.json['animations'] as List).cast<Map>().firstWhere((a) => a['name'] == animName);
  final ch = (a['channels'] as List).cast<Map>().firstWhere((c) => (c['target'] as Map)['node'] == node && (c['target'] as Map)['path'] == path);
  final acc = (p.json['accessors'] as List)[((a['samplers'] as List)[ch['sampler'] as int] as Map)['output'] as int] as Map;
  final view = (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
  final off = (view['byteOffset'] as int?) ?? 0;
  final n = (acc['count'] as int) * (acc['type'] == 'VEC3' ? 3 : 4);
  return Float32List.sublistView(p.bin, off, off + 4 * n).toList();
}

void main() {
  const id = [0.0, 0.0, 0.0, 1.0];

  test('BoneAdjust: S = |P| (1 for zero length); R identity for uniform scale', () {
    final s = skel();
    expect(BoneAdjust.of(s.joints[1]).scale, closeTo(2, 1e-6));
    expect(BoneAdjust.of(s.joints[2]).scale, 1);
    expect(BoneAdjust.of(s.joints[1]).rotation, id);
  });

  test('BoneAdjust: non-uniform anim scale rotates m onto n', () {
    final j = SkeletonInfo.fromMeta(skeletonFile([('root', -1), ('b', 0)],
        localPos: [[0, 1, 0], [1, 1, 0]], animScale: [[1, 1, 1], [2, 1, 1]])).joints[1];
    final adj = BoneAdjust.of(j);
    final n = [1 / sqrt2, 1 / sqrt2, 0.0];
    final m = [0.5 / sqrt(1.25), 1 / sqrt(1.25), 0.0]; // normalize(n / A)
    final r = quatRotate(adj.rotation, m[0], m[1], m[2]);
    for (var k = 0; k < 3; k++) {
      expect(r[k], closeTo(n[k], 1e-6));
    }
    // A stored unit vector along m lands on the real offset P.
    final t = adj.apply(m[0], m[1], m[2]);
    expect(t[0], closeTo(1, 1e-6));
    expect(t[1], closeTo(1, 1e-6));
  });

  test('zero-length bone keeps stored translation; others scale by |P|; Q replaces rest', () {
    final p = readGlb(convertAnimationS1(
      anim([pose([arm, eye], [0, 1 / 30], [
        [([0, 0, 0.6, 0.8], [0, 1, 0]), (id, [0.075, 0, 0])],
        [([0, 0, 0.6, 0.8], [0, 1, 0]), (id, [-0.075, 0, 0])],
      ])]),
      skeleton: skel(), name: 'clip',
    ).glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(channel(p, 'clip', 1, 'translation').sublist(0, 3), [0, 2, 0]);
    expect(channel(p, 'clip', 2, 'translation'), [closeTo(0.075, 1e-7), 0, 0, closeTo(-0.075, 1e-7), 0, 0]);
    expect(channel(p, 'clip', 1, 'rotation').sublist(0, 4), [0, 0, closeTo(0.6, 1e-7), closeTo(0.8, 1e-7)]);
  });

  test('additive values stay in stored space in <name>#additive; S and R travel in extras', () {
    final p = readGlb(convertAnimationS1(
      anim([pose([arm], [0, 0.5], [[(id, [0, 0.01, 0])], [(id, [0, 0.02, 0])]], flags: 0x08010200)]),
      skeleton: skel(), name: 'clip',
    ).glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    final a = (p.json['animations'] as List).cast<Map>().single;
    expect(a['name'], 'clip#additive');
    expect(a['extras'], containsPair('space', 'stored'));
    expect(channel(p, 'clip#additive', 1, 'translation'), [0, closeTo(0.01, 1e-7), 0, 0, closeTo(0.02, 1e-7), 0]);
    final ex = p.json['extras'] as Map;
    expect((ex['boneScale'] as List)[1], closeTo(2, 1e-6));
    expect((ex['boneRotationAdjust'] as List)[1], id);
  });

  test('root values (kind 9) drive joint 0 in <name>#root, bone-adjusted', () {
    final keys = TransformKeys(Float32List.fromList([0, 1]), [true, true],
        Float32List.fromList([0, 1, 0, 0, 1, 0]), Float32List.fromList([...id, ...id]));
    final p = readGlb(convertAnimationS1(
      anim([AnimValueS1(type: 'KeyframedValue<Transform>', flags: 0x09080200, name: root, transformKeys: keys)]),
      skeleton: skel(), name: 'clip',
    ).glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(channel(p, 'clip#root', 0, 'translation').sublist(0, 3), [0, closeTo(0.77, 1e-6), 0]);
  });

  test('duplicate times collapse to the last key', () {
    final p = readGlb(convertAnimationS1(
      anim([pose([arm], [0, 0.5, 0.5, 1], [
        [(id, [0, 1, 0])], [(id, [1, 0, 0])], [(id, [0, 0, 1])], [(id, [0, 1, 0])],
      ])]),
      skeleton: skel(), name: 'clip',
    ).glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0, 0, 0, 2, 0, 2, 0]);
  });

  test('rotation keys are hemisphere-continuous', () {
    final p = readGlb(convertAnimationS1(
      anim([pose([arm], [0, 1], [[(id, [0, 1, 0])], [([0, 0, 0, -1], [0, 1, 0])]])]),
      skeleton: skel(), name: 'clip',
    ).glb);
    expect(channel(p, 'clip', 1, 'rotation'), [0, 0, 0, 1, 0, 0, 0, 1]);
  });

  test('unbound bones are listed, others animate; mover values go to the sidecar', () {
    final stray = crc64OfName('stray');
    final c = convertAnimationS1(
      anim([
        pose([arm, stray], [0], [[(id, [0, 1, 0]), (id, [1, 0, 0])]]),
        AnimValueS1(type: 'KeyframedValue<Transform>', flags: 0x04080000, name: 7,
            raw: null, transformKeys: TransformKeys(Float32List.fromList([0]), [true],
                Float32List.fromList([1, 2, 3]), Float32List.fromList(id))),
      ]),
      skeleton: skel(), name: 'clip',
    );
    final p = readGlb(c.glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect((p.json['extras'] as Map)['unboundBones'], [hex64(stray)]);
    expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0]);
    expect((c.sidecar['values'] as List).single, containsPair('kind', 'mover'));
  });
}
```

  In `test/gltf_test.dart`, add validator tests:
  - `validator flags non-increasing animation input`: input `[0, 1, 1]`, expect a problem containing `not strictly increasing`;
  - `validator flags animation input without min/max`: expect `input accessor N lacks min/max`;
  - `validator flags non-unit rotation output`: expect `rotation key 1 not unit length`.

  Build each with `GltfBuilder` + `addAnimation`, in the style of the existing validator tests.
- [ ] **Step 3: Run, expect FAIL.** `cd packages/mcsm_convert && dart test test/anim_test.dart test/gltf_test.dart`. Expected: compile errors (`BoneAdjust`, `convertAnimationS1`, `addAnimation` undefined).
- [ ] **Step 4: Implement.**
  - **`Joint.animTranslationScale`** in `telltale`, read from `mAnimTranslationScale`. Update the `Joint(...)` call sites.
  - **`skeleton_nodes.dart`:** move the joint-node loop out of `mesh_convert.dart` (nodes with name, translation `localPos`, rotation `localQuat`, `children` only when non-empty) into `addSkeletonNodes`, and call it from `convertMeshS1`. The mesh tests must stay green.
  - **`bone_adjust.dart`:** exactly the Global Constraints rule. `quatRotate(q, v) = v + w·t + u×t` with `t = 2·(u×v)`.
  - **`GltfBuilder.addAnimation(a)`:** `_add('animations', a)`. Animation inputs use `addFloatAccessor(times, 'SCALAR', minMax: true, target: null)`, and outputs use `target: null`.
  - **`anim_convert.dart`:**
    1. Compute `adj = [for (j in skeleton.joints) BoneAdjust.of(j)]` and `nodes = addSkeletonNodes(b, skeleton, names)`.
    2. Tracks are keyed by layer (`pose`/`root` × additive) → joint index. A track is `{Float32List times, Float32List t (n×3), Float32List q (n×4), String interpolation}`.
    3. Kind `skeleton`: for each bone, `j = skeleton.indexOf(sym)`. If null, add `jointName(sym, names)` to `unboundBones` (a set, emitted sorted) and continue. Map each sample:
       - additive: `t = Ts`;
       - homogeneous (`boneFlags[b] & 0x200`): `t = adj[j].apply(Ts)`;
       - otherwise: `t = A ⊙ Ts`.

       Then q = normalize(Qs).
    4. Kind `root`: joint 0, layer `root`, same mapping, using `v.homogeneous`. Kind `bone`: `j = skeleton.indexOf(v.name)` (unbound if null), layer `pose`. Add the joint name to that animation's `nonHomogeneous` list when not homogeneous.
    5. Interpolation for keyframed values: STEP if every `interpolate` is false, else LINEAR.
    6. If a track for (layer, joint) already exists, append the joint name to `conflicts` and keep the first.
    7. Kinds `mover`, `property`, `other` go to the sidecar list as `{name: jointName(v.name, names), kind: v.kind.name, type, flags, value: metaToJson(v.raw, names: names)}`.
    8. Per track: collapse equal consecutive times (keep the last key); throw `TelltaleFormatError('<name>: sample times decrease at k')` on a decrease; make rotations hemisphere-continuous.
    9. Per layer with tracks, emit `addAnimation({'name': layerName, 'channels': [...], 'samplers': [...], 'extras': {'layer', 'additive', 'space', if any: 'nonHomogeneous', 'conflicts'}})`. Use one sampler per (track, path): translation VEC3 and rotation VEC4, sharing the track's input accessor.
    10. Top-level `b.json['extras'] = {'source': name, 'skeleton': ?skeletonName, 'length': anim.length, 'additiveMask': anim.additiveMask, 'flags': anim.flags, if non-empty: 'unboundBones', 'boneScale': [...], 'boneRotationAdjust': [...]}`.
    11. `b.setScene([nodes.first])`.
    12. Sidecar: `{'source': name, 'length', 'values': [...]}`.
  - **`gltf_validate.dart`:** for each animation, check that:
    - each channel's sampler index exists and its target node exists;
    - the path is translation, rotation, scale or weights;
    - the input accessor has `min` and `max`, and is strictly increasing;
    - for LINEAR/STEP, the output count equals the input count;
    - rotation outputs are unit length (±1e-3).
  - **Exports:** add the new files to `lib/mcsm_convert.dart`.
- [ ] **Step 5: Run, expect PASS.** `cd packages/mcsm_convert && dart test -x gamedata`. Expected: all pass, the earlier mesh tests included.
- [ ] **Step 6: Commit.** `git commit -m "Convert S1 animations to glTF clips with the engine's bone transform rule"`

### Task 4: `mcsm convert --skeleton`

**Files:**
- Modify: `tools/mcsm/lib/src/commands/convert_command.dart`, `tools/mcsm/lib/src/convert_job.dart`
- Modify: `tools/mcsm/test/support/asset_bytes.dart` (add `skeletonBytes(List<(String, int)>)` and `animationBytes()`: one SPV value on bone `root`, two samples), `tools/mcsm/test/convert_command_test.dart`

**Interfaces:**
- Consumes: `convertAnimationS1`, `ConvertedAnimation`, `validateGltf`, `readGlb`.
- Produces: `runConvertJob(..., String? skeletonName, String? skeletonArchive)`. Output goes to `animations/<stem>.glb` + `animations/<stem>.json`.

- [ ] **Step 1: Failing tests.** In `convert_command_test.dart`, build a fake install with `rig.skl` (`skeletonBytes([('root', -1)])`) and `wave.anm` (`animationBytes()`), then check:
  - `convert … --glob '*.anm'` without `--skeleton` exits 0 and prints `0 converted, 0 failed, 1 skipped`;
  - `convert … --glob '*.anm' --skeleton rig.skl` exits 0 and prints `1 converted`. `o/animations/wave.glb` validates, with one animation named `wave`. `o/animations/wave.json` exists;
  - `--skeleton missing.skl` exits 64 with a usage error naming `missing.skl`.
- [ ] **Step 2: Run, expect FAIL.** `cd tools/mcsm && dart test test/convert_command_test.dart`. Expected: the option is unknown, or the `.anm` file is skipped.
- [ ] **Step 3: Implement.**
  - **Command:**
    - Add `..addOption('skeleton', help: 'Skeleton (.skl) to bind .anm files to; without it .anm files are skipped.')`.
    - Resolve it through the mounted VFS winner (`vfs.resolve(name)`) to its archive path, as `textureArchives` does. If it doesn't resolve, throw `UsageException`.
    - Pass `skeletonName` and `skeletonArchive` to every job.
  - **Job:**
    - Add `'anm'` to the handled extensions.
    - Load `SkeletonInfo` once per job when `skeletonName != null`. If it's null, `.anm` files count as skipped.
    - Convert with `convertAnimationS1(AnimationS1.fromMeta(f), skeleton: skl, name: _stem(n), skeletonName: skeletonName, names: syms)`.
    - Validate before writing, as meshes do: failures become `invalid glTF: …`.
    - Write `animations/<stem>.glb` and `animations/<stem>.json` (`JsonEncoder.withIndent(' ')`).
- [ ] **Step 4: Run, expect PASS.** `cd tools/mcsm && dart test`. Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "mcsm convert --skeleton: S1 animations to glTF clips"`

### Task 5: Real sweep, pose sanity, report

**Files:**
- Create: `packages/mcsm_convert/test/anim_gamedata_test.dart`, `docs/reports/2026-10-10-sp2c-anim-sweep.md`
- Modify: `docs/formats/visual.md` (anything new), `docs/memory/status-sp2c.md` (new) + `CLAUDE.md` index line

- [ ] **Step 1: Pose sanity test** (gamedata). For 10 animations whose names contain `skM1_jesse_`, convert against `skM1_jesse.skl` and evaluate every key time of animation `<stem>`:
  - local transforms come from the channels (rest for joints with no channel);
  - globals are built with `mat4Compose` / `mat4Mul` down the hierarchy.

  Assert, over all frames:
  - the median of the lowest joint y is within [−0.08, 0.08] (feet on the floor);
  - the median of (highest − lowest joint y) is within [1.3, 2.0]. Unscaled translations would give ≈ 11, so this pins S.

  Also run the same clips with `S` forced to 1 inside the test, by building the expected unscaled value from `extras.boneScale`, and expect the height check to fail. This proves the test can see the rule.
- [ ] **Step 2: Run** `cd packages/mcsm_convert && dart test test/anim_gamedata_test.dart`. Expected: pass.
- [ ] **Step 3: Full sweeps** (AOT tool):
  1. `mcsm json s1 --glob '*.anm' --check`. Expected: 26,083, 0 failed.
  2. `mcsm convert s1 --glob '*.anm' --skeleton skM1_jesse.skl --out /Volumes/external/mcsm-data/scratch/anm-sweep`. This decodes and validates every S1 animation against one skeleton; bones from other rigs land in `unboundBones`. Expected: 26,083 converted, 0 failed. Record the time and the counts of clips with additive/root/conflicts/nonHomogeneous. Delete the scratch directory afterwards.
  3. `mcsm convert s1 --glob '*jesse*.anm' --skeleton skM1_jesse.skl --out /Volumes/external/mcsm-data/converted/s1` (Jesse's clips, kept).
  4. Khronos, uncapped: `research/2026-10-10/gltfval/validate-all.sh /Volumes/external/mcsm-data/converted/s1/animations 10`. Expected: 0 errors, 0 warnings.
- [ ] **Step 4: Report and docs.**
  - Write `docs/reports/2026-10-10-sp2c-anim-sweep.md`: counts, times, Khronos result, the pose-sanity numbers, and the rulings.
  - Update `visual.md` with anything new.
  - Add `docs/memory/status-sp2c.md` (frontmatter `name`, `description`, `type: project`) and its line in the `CLAUDE.md` index.
  - Commit: `git commit -m "Record S1 animation conversion sweep"`.

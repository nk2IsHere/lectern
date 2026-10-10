# SP2b — Textures, Meshes, Skeletons → PNG / glTF Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert S1 T3Texture (v5) to PNG plus a JSON sidecar, and S1 D3DMesh (v18), optionally skinned with a Skeleton, to binary glTF (`.glb`). Every source file must parse byte-exactly through the 2a reader, and every output must pass structural validation.

**Architecture:**
- **Reader (`telltale`).** Two tail codecs (D3DMesh index/vertex buffers, T3Texture region header) plug into the 2a generic reader. Typed views (`TextureInfo`, `MeshS1`, `SkeletonInfo`) decode those trees into convenient arrays.
- **Converters (`packages/mcsm_convert`, new).** Our own PNG encoder, BC1/BC3 decoder, glTF builder, GLB writer and glTF validator, plus the texture and mesh converters on top.
- **CLI.** `mcsm convert` fans out per archive in isolates, like `mcsm json`.

**Tech Stack:** Dart 3.13; `dart:io` zlib (in `mcsm_convert` only); no third-party runtime dependencies. During development only, the Khronos glTF-Validator (npm) checks sample outputs from the scratchpad. It is never a project dependency.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md` (plan 2b). Formats: `docs/formats/visual.md`.

## Global Constraints

- `telltale` stays free of Flutter and FFI. `mcsm_convert` may use `dart:io` (it's desktop tooling) and has no Flutter dependency.
- Byte-exactness: a converted source must also re-serialize byte-for-byte through `MetaFile.toBytes()`. Tail codecs keep raw buffers verbatim.
- **S1 D3DMesh vertex slots** (index into the 13 components):

  | Slot | Content |
  |---|---|
  | 0 | Position |
  | 1 | UV0 |
  | 2 | Normal |
  | 3 | Blend weights |
  | 4 | Blend indices (value = 3 × palette index) |
  | 5 | Colour |
  | 7 | Tangent |
  | 8 | Toon smooth normal |
  | 9 | Lightmap UV |
  | 10 | Detail UV |

  Component type codes: 1 F32, 3 U8N, 4 S16N, 8 U8, 11 F16. Any other type is a `TelltaleFormatError`.
- **S1 texture slots:** 0 diffuse, 1 lightmap, 2 normal map, 3 environment, 4 detail, 11 emissive.
- **Texture formats:** 0x00 ARGB8 stored B,G,R,A; 0x0A RGBA8; 0x40 BC1; 0x42 BC3. Others are unsupported (tolerant error). Regions are stored smallest mip first; we export mip 0, face 0.
- **Recompute bounds** from vertices: the S1 stored max is clamped to ≥ 0. Use UVs as stored, with **no V flip**.
- **glTF output:**
  - PNG textures are referenced by relative URI, not embedded.
  - Sampler NEAREST when sampler-state bit 8 is clear (point sampling, as on characters and blocks); LINEAR otherwise. Wrap: 0 clamp, 1 repeat, 2 border → clamp.
  - Telltale material values go in `extras` (lossless). The toon outline normal goes in the custom attribute `_TOON_NORMAL`.

## Review Focus

1. **Mesh vertices shared across triangle sets that use different bone palettes**: each vertex's joint must come from the set that references it. Test: `joints follow each set's palette` (Task 5).
2. **Texture dimensions not a multiple of 4** with BC formats: decode the covering blocks and crop. Test: `BC1 6x5 crops partial blocks` (Task 3).
3. **Textures whose mip 0 region is missing, or whose size doesn't match format × dimensions**: raise `TelltaleFormatError`, never produce a wrong image. Test: `region size mismatch throws` (Task 2).
4. **glTF accessors must lie within their buffer views, indices must be < vertex count, and joints < skin joint count**: the validator must flag each case. Test: `validator flags out-of-range index` (Task 4).
5. **Skinned mesh whose palette bone isn't in the given skeleton**: report it with the bone symbol, don't emit a broken skin. Test: `unknown palette bone throws with symbol` (Task 5).

---

## File Structure

```
packages/telltale/lib/src/meta/codecs.dart          + D3DMesh, T3Texture post codecs; MetaReader.rawBytes
packages/telltale/lib/src/meta/meta_json.dart        + Uint8List → {"$bytes": n}
packages/telltale/lib/src/assets/texture_info.dart   TextureInfo, TextureRegion
packages/telltale/lib/src/assets/mesh_s1.dart        MeshS1, TriangleSetS1, TextureRefS1, VertexComponentS1
packages/telltale/lib/src/assets/skeleton_info.dart  SkeletonInfo, Joint
packages/telltale/lib/src/assets/half.dart           halfToDouble
packages/mcsm_convert/
  lib/mcsm_convert.dart
  lib/src/image/png.dart          encodePng(width, height, rgba)
  lib/src/image/bc.dart           decodeBc1, decodeBc3 → RGBA8
  lib/src/image/texture_convert.dart  ConvertedTexture convertTexture(TextureInfo)
  lib/src/gltf/gltf_builder.dart  GltfBuilder (+ toGlb)
  lib/src/gltf/gltf_validate.dart validateGltf(json, bin) → problems
  lib/src/gltf/mat4.dart          minimal 4×4 math (compose TRS, multiply, invert)
  lib/src/mesh/mesh_convert.dart  convertMeshS1(...)
tools/mcsm/lib/src/convert_job.dart, commands/convert_command.dart
```

---

### Task 1: D3DMesh and T3Texture tail codecs; raw bytes in values

**Files:**
- Modify: `packages/telltale/lib/src/meta/meta_reader.dart` (add `rawBytes`), `codecs.dart` (post codecs), `meta_json.dart` (`Uint8List` case)
- Test: `packages/telltale/test/meta/codecs_visual_test.dart`, `test/meta/meta_gamedata_test.dart` (extend with d3dmesh/d3dtx/skl)

**Interfaces:**
- Produces:
  - `Uint8List MetaReader.rawBytes(int n)`, a copy
  - `postCodecs['D3DMesh']`, which requires `mVersion == 18`. It stores:
    - `extra['indexBuffer']`: a MetaObject T3IndexBuffer
    - `extra['indexData']`: a Uint8List, present iff `mFlags & 1`, length 2 × count
    - `extra['vertexBuffers']`: a `List<(MetaObject, Uint8List)>` of exactly 2 entries
  - `postCodecs['T3Texture']`, which requires `mVersion == 5`. It stores `extra['auxCount']`, `extra['totalDataSize']` and `extra['regions']` (a `List<List<int>>` of [face, mip, mipCount, dataSize, pitch]).

- [ ] **Step 1: Failing tests** `test/meta/codecs_visual_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Object? rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg);
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
  return back;
}

List<double> v3() => [0.0, 0.0, 0.0];
MetaObject bbox() => MetaObject('BoundingBox', fields: {'mMin': v3(), 'mMax': v3()});
MetaObject sphere() => MetaObject('Sphere', fields: {'mCenter': v3(), 'mRadius': 1.0});
MetaObject comp(int offset, int count, int type) =>
    MetaObject('T3VertexComponent', fields: {'mOffset': offset, 'mCount': count, 'mType': type});

MetaObject mesh({required int flags, required Uint8List idx, required Uint8List v0}) => MetaObject('D3DMesh', fields: {
      'mName': 'm', 'mVersion': 18, 'mFlags': flags, 'mBoundingBox': bbox(), 'mBoundingSphere': sphere(),
      'mTriangleSets': <Object?>[], 'mVertexAnimations': <Object?>[], 'mBonePalettes': <Object?>[],
      'mSkinningData': <Object?>[], 'mBoneData': <Object?>[], 'mLocalTransformPalettes': <Object?>[],
      'mTriangleStripState': 1, 'mAnimatedVertexCount': 0,
      'mTextures': [for (var i = 0; i < 14; i++) <Object?>[]],
      'mDiffuseScale': [1.0, 1.0], 'mLightMapScale': [1.0, 1.0], 'mShadowMapScale': [1.0, 1.0],
      'mDetailScale': [1.0, 1.0], 'mScaledUVScale': [1.0, 1.0],
      'mToolAnimatedVertexEntries': <Object?>[], 'mToolAnimatedVertexGroupEntries': MetaMap([]), 'mToolProps': null,
    }, extra: {
      'indexBuffer': MetaObject('T3IndexBuffer',
          fields: {'mFormat': 101, 'mNumIndicies': idx.length ~/ 2, 'mFlags': 0, 'mUsage': 0}),
      'indexData': idx,
      'vertexBuffers': [
        (MetaObject('T3VertexBuffer', fields: {
          'mNumVerts': v0.length ~/ 12, 'mVertSize': 12, 'mFlags': 0, 'mUsage': 0,
          'mVertexComponents': [comp(0, 3, 1), for (var i = 1; i < 13; i++) comp(0, 0, 0)],
        }), v0),
        (MetaObject('T3VertexBuffer', fields: {
          'mNumVerts': 0, 'mVertSize': 0, 'mFlags': 0, 'mUsage': 0,
          'mVertexComponents': [for (var i = 0; i < 13; i++) comp(0, 0, 0)],
        }), Uint8List(0)),
      ],
    });

void main() {
  test('D3DMesh v18 tail: index data and two vertex buffers survive', () {
    final idx = Uint8List.fromList([0, 0, 1, 0, 2, 0]);
    final v0 = Uint8List(36);
    final back = rt('D3DMesh', mesh(flags: 1, idx: idx, v0: v0)) as MetaObject;
    expect(back.extra['indexData'], idx);
    expect((back.extra['vertexBuffers'] as List).length, 2);
  });

  test('D3DMesh without index flag stores no index bytes', () {
    final back = rt('D3DMesh', mesh(flags: 0, idx: Uint8List(0), v0: Uint8List(12))) as MetaObject;
    expect(back.extra['indexData'], isEmpty);
  });

  test('T3Texture v5 region header survives', () {
    final t = MetaObject('T3Texture', fields: {
      'mVersion': 5,
      'mSamplerState': MetaObject('T3SamplerStateBlock', fields: {'mData': 0x11}),
      'mPlatform': MetaObject('EnumPlatformType', fields: {'mVal': 2, 'Baseclass_EnumBase': null}),
      'mName': 't.d3dtx', 'mImportName': '', 'mImportScale': 1.0, 'mImportSpecularPower': 0.0, 'mToolProps': null,
      'mNumMipLevels': 1, 'mWidth': 4, 'mHeight': 4, 'mSurfaceFormat': 0x40, 'mTextureLayout': 0, 'mSurfaceGamma': 1,
      'mResourceUsage': 0, 'mType': 15, 'mNormalMapFormat': 0, 'mSpecularGlossExponent': 0.0,
      'mHDRLightmapScale': 1.0, 'mToonGradientCutoff': 0.0, 'mAlphaMode': 0, 'mColorMode': 0,
      'mUVOffset': [0.0, 0.0], 'mUVScale': [1.0, 1.0], 'mToonRegions': <Object?>[],
    }, extra: {
      'auxCount': 0, 'totalDataSize': 8, 'regions': [[0, 0, 1, 8, 8]],
    });
    final back = rt('T3Texture', t) as MetaObject;
    expect(back.extra['regions'], [[0, 0, 1, 8, 8]]);
  });

  test('raw bytes render as a length in JSON', () {
    expect(metaToJson(Uint8List(5)), {r'$bytes': 5});
  });
}
```
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**

In `MetaReader`:
```dart
  /// A copy of the next [n] bytes.
  Uint8List rawBytes(int n) {
    need(n);
    final v = Uint8List.fromList(Uint8List.sublistView(bytes, pos, pos + n));
    pos += n;
    return v;
  }
```
In `registerCoreCodecs()`:
```dart
  postCodecs['D3DMesh'] = PostCodec((r, o) {
    if (o['mVersion'] != 18) r.fail('D3DMesh version ${o['mVersion']} not supported (S1 v18 only)');
    final ib = r.readClass('T3IndexBuffer');
    o.extra['indexBuffer'] = ib;
    o.extra['indexData'] =
        (o['mFlags'] as int) & 1 != 0 ? r.rawBytes(2 * (ib['mNumIndicies'] as int)) : Uint8List(0);
    o.extra['vertexBuffers'] = [
      for (var i = 0; i < 2; i++)
        () {
          final vb = r.readClass('T3VertexBuffer');
          return (vb, r.rawBytes((vb['mNumVerts'] as int) * (vb['mVertSize'] as int)));
        }()
    ];
  }, (w, o) {
    w
      ..writeClass(o.extra['indexBuffer'] as MetaObject)
      ..bytes(o.extra['indexData'] as Uint8List);
    for (final (vb, data) in (o.extra['vertexBuffers'] as List).cast<(MetaObject, Uint8List)>()) {
      w
        ..writeClass(vb)
        ..bytes(data);
    }
  });
  postCodecs['T3Texture'] = PostCodec((r, o) {
    if (o['mVersion'] != 5) r.fail('T3Texture version ${o['mVersion']} not supported (S1 v5 only)');
    final n = r.i32();
    o.extra['auxCount'] = r.i32();
    o.extra['totalDataSize'] = r.i32();
    if (n < 0 || n > 4096) r.fail('T3Texture: bad region count $n');
    o.extra['regions'] = [
      for (var i = 0; i < n; i++) [for (var j = 0; j < 5; j++) r.i32()]
    ];
  }, (w, o) {
    final regions = (o.extra['regions'] as List).cast<List>();
    w
      ..i32(regions.length)
      ..i32(o.extra['auxCount'] as int)
      ..i32(o.extra['totalDataSize'] as int);
    for (final reg in regions) {
      for (final x in reg.cast<int>()) {
        w.i32(x);
      }
    }
  });
```
(`codecs.dart` needs `import 'dart:typed_data';`.)

In `metaToJson`, add before `case List l`:
```dart
      case Uint8List b:
        return {r'$bytes': b.length};
```
(with `import 'dart:typed_data';`).

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Extend the gamedata sweep.** Add these rows to the class list in `test/meta/meta_gamedata_test.dart`:
```dart
    ('skl', 1, 0),
    ('d3dtx', 20, 0),
    ('d3dmesh', 20, 0),
```
Run it. Expect 0 failures. If something fails, debug it with superpowers:systematic-debugging and record any new fact in `docs/formats/visual.md`.
- [ ] **Step 6: Gates and commit:** `git commit -m "Add D3DMesh v18 and T3Texture v5 tail codecs"`

---

### Task 2: Typed views: TextureInfo, MeshS1, SkeletonInfo

**Files:**
- Create: `packages/telltale/lib/src/assets/{half.dart,texture_info.dart,mesh_s1.dart,skeleton_info.dart}`
- Test: `test/assets/assets_test.dart`, `test/assets/assets_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Produces:
  - `double halfToDouble(int h)`
  - `class TextureRegion { int face, mip, mipCount, dataSize, pitch, offset; }`
  - `class TextureInfo`, built with `TextureInfo.fromMeta(MetaFile f)`:
    - `String name`; `int width, height, mipCount, format, type, gamma, alphaMode, sampler`
    - `double hdrLightmapScale`; `List<TextureRegion> regions`
    - `Uint8List topMip()` (face 0, mip 0; size-checked)
    - `bool get pointSampled`; `int get wrapU`; `int get wrapV`
  - `class VertexComponentS1 { int slot, buffer, offset, count, type; }`
  - `class TextureRefS1 { int texture; int flags; int nameSymbol; }`
  - `class TriangleSetS1 { int flags, bonePalette, minVert, maxVert, startIndex, numPrimitives; List<int> txIndex; MetaObject raw; }`
  - `class MeshS1`, built with `MeshS1.fromMeta(MetaFile f)`:
    - `String name`; `int flags`
    - `List<TriangleSetS1> sets`; `List<List<TextureRefS1>> textures` (14 slots); `List<List<int>> bonePalettes` (bone symbols)
    - `Uint16List indices`; `int vertexCount`; `VertexComponentS1? component(int slot)`
    - `Float32List attribute(int slot)` (decoded, `count` components per vertex; normalized types become [0,1] or [-1,1])
    - `Uint8List attributeBytes(int slot)` (raw U8 components, for blend indices)
  - `class Joint { int name, parentName, parentIndex; List<double> localPos; List<double> localQuat; }`
  - `class SkeletonInfo`, built with `SkeletonInfo.fromMeta(MetaFile f)`: `List<Joint> joints`; `int? indexOf(int symbol)`

- [ ] **Step 1: Failing tests** `test/assets/assets_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

MetaFile metaFileOf(MetaObject root, {Uint8List? async}) {
  final reg = MetaTypeRegistry.s1;
  final body = (MetaWriter(reg)..write(root.type, root)).takeBytes();
  final a = async ?? Uint8List(0);
  final w = MetaWriter(reg)
    ..bytes(Uint8List.fromList('5VSM'.codeUnits))
    ..u32(body.length)
    ..u32(0)
    ..u32(a.length)
    ..u32(1)
    ..u64(crc64OfName(root.type))
    ..u32(reg.versionOf(root.type)!)
    ..bytes(body)
    ..bytes(a);
  final bytes = w.takeBytes();
  return MetaFile.parse(MemoryByteSource(bytes, name: 'x'), reg);
}

MetaObject texture({required int w, required int h, required int format, required List<List<int>> regions}) =>
    MetaObject('T3Texture', fields: {
      'mVersion': 5,
      'mSamplerState': MetaObject('T3SamplerStateBlock', fields: {'mData': 0x11}),
      'mPlatform': MetaObject('EnumPlatformType', fields: {'mVal': 2, 'Baseclass_EnumBase': null}),
      'mName': 't.d3dtx', 'mImportName': '', 'mImportScale': 1.0, 'mImportSpecularPower': 0.0, 'mToolProps': null,
      'mNumMipLevels': regions.length, 'mWidth': w, 'mHeight': h, 'mSurfaceFormat': format, 'mTextureLayout': 0,
      'mSurfaceGamma': 1, 'mResourceUsage': 0, 'mType': 15, 'mNormalMapFormat': 0, 'mSpecularGlossExponent': 0.0,
      'mHDRLightmapScale': 1.6, 'mToonGradientCutoff': 0.0, 'mAlphaMode': 0, 'mColorMode': 0,
      'mUVOffset': [0.0, 0.0], 'mUVScale': [1.0, 1.0], 'mToonRegions': <Object?>[],
    }, extra: {
      'auxCount': 0,
      'totalDataSize': regions.fold<int>(0, (n, r) => n + r[3]),
      'regions': regions,
    });

void main() {
  test('halfToDouble', () {
    expect(halfToDouble(0x3c00), 1.0);
    expect(halfToDouble(0xc000), -2.0);
    expect(halfToDouble(0x3555), closeTo(0.33325, 1e-5));
    expect(halfToDouble(0x0001), closeTo(5.96e-8, 1e-9));
  });

  test('TextureInfo picks mip 0 (stored smallest first) and decodes sampler bits', () {
    // 8x8 BC1: mip1 (4x4, 8 bytes) stored first, then mip0 (8x8, 32 bytes)
    final async = Uint8List.fromList([...List.filled(8, 1), ...List.filled(32, 2)]);
    final f = metaFileOf(texture(w: 8, h: 8, format: 0x40, regions: [[0, 1, 1, 8, 8], [0, 0, 1, 32, 16]]), async: async);
    final t = TextureInfo.fromMeta(f);
    expect((t.width, t.height, t.format), (8, 8, 0x40));
    expect(t.topMip(), List.filled(32, 2));
    expect(t.pointSampled, isTrue);
    expect((t.wrapU, t.wrapV), (1, 1));
    expect(t.hdrLightmapScale, closeTo(1.6, 1e-6));
  });

  test('region size mismatch throws', () {
    final f = metaFileOf(texture(w: 8, h: 8, format: 0x40, regions: [[0, 0, 1, 16, 16]]), async: Uint8List(16));
    expect(() => TextureInfo.fromMeta(f).topMip(), throwsA(isA<TelltaleFormatError>()));
  });

  test('SkeletonInfo indexes joints by symbol', () {
    MetaObject entry(String name, String parent, int pi) => MetaObject('Skeleton::Entry', fields: {
          'mJointName': MetaSymbol(crc64OfName(name)), 'mParentName': MetaSymbol(crc64OfName(parent)),
          'mParentIndex': pi, 'mMirrorBoneName': const MetaSymbol(0), 'mMirrorBoneIndex': -1,
          'mLocalPos': [0.0, 1.0, 0.0], 'mLocalQuat': [0.0, 0.0, 0.0, 1.0],
          'mRestXform': MetaObject('Transform', fields: {'mRot': [0.0, 0.0, 0.0, 1.0], 'mTrans': [0.0, 0.0, 0.0]}),
          'mGlobalTranslationScale': [1.0, 1.0, 1.0], 'mLocalTranslationScale': [1.0, 1.0, 1.0],
          'mAnimTranslationScale': [1.0, 1.0, 1.0], 'mResourceGroupMembership': MetaMap([]),
          'mConstraints': MetaObject('BoneContraints', fields: {
            'mBoneType': 1, 'mHingeAxis': [0.0, 0.0, 0.0],
            'mAxisRange': [for (var i = 0; i < 3; i++) MetaObject('TRange<float>', fields: {'min': 0.0, 'max': 0.0})],
          }),
          'mFlags': 0,
        });
    final f = metaFileOf(MetaObject('Skeleton', fields: {'mEntries': [entry('root', '', -1), entry('head', 'root', 0)]}));
    final s = SkeletonInfo.fromMeta(f);
    expect(s.joints, hasLength(2));
    expect(s.indexOf(crc64OfName('HEAD')), 1);
    expect(s.joints[1].localPos, [0.0, 1.0, 0.0]);
  });
}
```
Before running, check the `TRange<float>` member names in `s1_types.g.dart` (expected `min` and `max`) and adjust the fixture if they differ. The test exercises structure, not names.

`test/assets/assets_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'dart:math';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
  late GameVfs vfs;
  setUpAll(() => vfs = GameVfs.mount(GameInstall.open(dir!)));
  tearDownAll(() => vfs.close());
  MetaFile load(String n) => MetaFile.parse(vfs.resolve(n)!.open(), reg);

  test('Jesse skeleton and head mesh decode sensibly', () {
    final skl = SkeletonInfo.fromMeta(load('skM1_jesse.skl'));
    expect(skl.joints.length, 53);
    final m = MeshS1.fromMeta(load('skM1_jesseMale_head.d3dmesh'));
    final pos = m.attribute(0);
    expect(pos.length, m.vertexCount * 3);
    var minY = double.infinity, maxY = -double.infinity;
    for (var i = 1; i < pos.length; i += 3) {
      minY = min(minY, pos[i]);
      maxY = max(maxY, pos[i]);
    }
    expect(minY, closeTo(1.506, 0.01)); // head bind pose (docs/formats/visual.md)
    expect(maxY, closeTo(2.008, 0.01));
    final n = m.attribute(2);
    for (var v = 0; v < m.vertexCount; v++) {
      final l = sqrt(n[3 * v] * n[3 * v] + n[3 * v + 1] * n[3 * v + 1] + n[3 * v + 2] * n[3 * v + 2]);
      expect(l, closeTo(1.0, 1e-3));
    }
    for (final i in m.indices) {
      expect(i, lessThan(m.vertexCount));
    }
    final blend = m.attributeBytes(4);
    expect(blend.length, m.vertexCount * m.component(4)!.count);
    for (var v = 0; v < m.vertexCount; v++) {
      expect(blend[v * m.component(4)!.count] % 3, 0);
    }
    for (final b in m.bonePalettes.expand((p) => p)) {
      expect(skl.indexOf(b), isNotNull, reason: 'palette bone ${hex64(b)} in skeleton');
    }
  }, skip: dir == null ? 'no s1 install' : false);

  test('treehouse lightmap texture header and mip 0 size', () {
    final t = TextureInfo.fromMeta(load('adv_forestTreehouse_meshesA_000.d3dtx'));
    expect((t.width, t.height, t.format, t.type), (684, 1084, 0x40, 17));
    expect(t.topMip().length, ((684 + 3) ~/ 4) * ((1084 + 3) ~/ 4) * 8);
    expect(t.pointSampled, isFalse);
  }, skip: dir == null ? 'no s1 install' : false);
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`half.dart`:
```dart
import 'dart:math';

/// IEEE 754 binary16 → double.
double halfToDouble(int h) {
  final s = (h >> 15) & 1, e = (h >> 10) & 0x1f, m = h & 0x3ff;
  final double v;
  if (e == 0) {
    v = m * pow(2, -24).toDouble();
  } else if (e == 31) {
    v = m == 0 ? double.infinity : double.nan;
  } else {
    v = (1 + m / 1024) * pow(2, e - 15).toDouble();
  }
  return s == 1 ? -v : v;
}
```
`texture_info.dart`:
```dart
import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

class TextureRegion {
  TextureRegion(this.face, this.mip, this.mipCount, this.dataSize, this.pitch, this.offset);
  final int face, mip, mipCount, dataSize, pitch, offset;
}

/// S1 T3Texture (v5) — header fields plus region table into the async section.
class TextureInfo {
  TextureInfo._(this.name, this.width, this.height, this.mipCount, this.format, this.type, this.gamma,
      this.alphaMode, this.sampler, this.hdrLightmapScale, this.regions, this._data, this._source);

  factory TextureInfo.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'T3Texture') throw TelltaleFormatError('not a T3Texture (${o.type})');
    final regions = <TextureRegion>[];
    var off = 0;
    for (final r in (o.extra['regions'] as List).cast<List>()) {
      final x = r.cast<int>();
      regions.add(TextureRegion(x[0], x[1], x[2], x[3], x[4], off));
      off += x[3];
    }
    if (off != f.async.length) {
      throw TelltaleFormatError('texture regions total $off bytes, async section ${f.async.length}');
    }
    return TextureInfo._(
      o['mName'] as String,
      o['mWidth'] as int,
      o['mHeight'] as int,
      o['mNumMipLevels'] as int,
      o['mSurfaceFormat'] as int,
      o['mType'] as int,
      o['mSurfaceGamma'] as int,
      o['mAlphaMode'] as int,
      (o['mSamplerState'] as MetaObject)['mData'] as int,
      o['mHDRLightmapScale'] as double,
      regions,
      f.async,
      o['mName'] as String,
    );
  }

  final String name;
  final int width, height, mipCount, format, type, gamma, alphaMode, sampler;
  final double hdrLightmapScale;
  final List<TextureRegion> regions;
  final Uint8List _data;
  final String _source;

  bool get pointSampled => sampler & 0x100 == 0;
  int get wrapU => sampler & 0xf;
  int get wrapV => (sampler >> 4) & 0xf;

  /// Bytes of mip 0 for this format at [width]×[height].
  int get topMipSize => switch (format) {
        0x00 || 0x0a => width * height * 4,
        0x40 => ((width + 3) ~/ 4) * ((height + 3) ~/ 4) * 8,
        0x42 => ((width + 3) ~/ 4) * ((height + 3) ~/ 4) * 16,
        _ => throw TelltaleFormatError('unsupported texture format 0x${format.toRadixString(16)}', source: _source),
      };

  /// Face 0, mip 0 — size-checked against the format.
  Uint8List topMip() {
    final r = regions.where((r) => r.face == 0 && r.mip == 0).firstOrNull ??
        (throw TelltaleFormatError('texture has no mip 0 region', source: _source));
    if (r.dataSize != topMipSize) {
      throw TelltaleFormatError('mip 0 is ${r.dataSize} bytes, expected $topMipSize', source: _source);
    }
    return Uint8List.sublistView(_data, r.offset, r.offset + r.dataSize);
  }
}
```
`mesh_s1.dart`:
```dart
import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';
import 'half.dart';

class VertexComponentS1 {
  VertexComponentS1(this.slot, this.buffer, this.offset, this.count, this.type);
  final int slot, buffer, offset, count, type;
}

class TextureRefS1 {
  TextureRefS1(this.texture, this.flags, this.nameSymbol);
  final int texture, flags, nameSymbol;
}

class TriangleSetS1 {
  TriangleSetS1(this.raw)
      : flags = raw['mFlags'] as int,
        bonePalette = raw['mBonePaletteIndex'] as int,
        minVert = raw['mMinVertIndex'] as int,
        maxVert = raw['mMaxVertIndex'] as int,
        startIndex = raw['mStartIndex'] as int,
        numPrimitives = raw['mNumPrimitives'] as int,
        txIndex = (raw['mTxIndex'] as List).cast<int>();
  final MetaObject raw;
  final int flags, bonePalette, minVert, maxVert, startIndex, numPrimitives;
  final List<int> txIndex;
}

/// S1 D3DMesh (v18) — docs/formats/visual.md.
class MeshS1 {
  MeshS1._(this.name, this.flags, this.sets, this.textures, this.bonePalettes, this.indices, this.vertexCount,
      this._buffers, this._components, this.raw);

  factory MeshS1.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'D3DMesh') throw TelltaleFormatError('not a D3DMesh (${o.type})');
    final idx = o.extra['indexData'] as Uint8List;
    final indices = Uint16List.fromList([
      for (var i = 0; i < idx.length; i += 2) idx[i] | (idx[i + 1] << 8),
    ]);
    final vbs = (o.extra['vertexBuffers'] as List).cast<(MetaObject, Uint8List)>();
    final components = <int, VertexComponentS1>{};
    var vertexCount = 0;
    final buffers = <(int stride, Uint8List data)>[];
    for (var b = 0; b < vbs.length; b++) {
      final (vb, data) = vbs[b];
      final n = vb['mNumVerts'] as int;
      if (n > 0) {
        if (vertexCount != 0 && n != vertexCount) {
          throw TelltaleFormatError('vertex buffers disagree on vertex count ($vertexCount vs $n)');
        }
        vertexCount = n;
      }
      buffers.add((vb['mVertSize'] as int, data));
      final comps = (vb['mVertexComponents'] as List).cast<MetaObject>();
      for (var slot = 0; slot < comps.length; slot++) {
        final c = comps[slot];
        if ((c['mCount'] as int) > 0 && n > 0) {
          components[slot] = VertexComponentS1(slot, b, c['mOffset'] as int, c['mCount'] as int, c['mType'] as int);
        }
      }
    }
    return MeshS1._(
      o['mName'] as String,
      o['mFlags'] as int,
      [for (final s in (o['mTriangleSets'] as List).cast<MetaObject>()) TriangleSetS1(s)],
      [
        for (final slot in (o['mTextures'] as List).cast<List>())
          [
            for (final t in slot.cast<MetaObject>())
              TextureRefS1((t['mName'] as MetaHandle).crc, t['mFlags'] as int, (t['mNameSymbol'] as MetaSymbol).crc)
          ]
      ],
      [
        for (final p in (o['mBonePalettes'] as List).cast<List>())
          [for (final e in p.cast<MetaObject>()) (e['mBoneName'] as MetaSymbol).crc]
      ],
      indices,
      vertexCount,
      buffers,
      components,
      o,
    );
  }

  final String name;
  final int flags;
  final List<TriangleSetS1> sets;
  final List<List<TextureRefS1>> textures;
  final List<List<int>> bonePalettes;
  final Uint16List indices;
  final int vertexCount;
  final List<(int, Uint8List)> _buffers;
  final Map<int, VertexComponentS1> _components;
  final MetaObject raw;

  VertexComponentS1? component(int slot) => _components[slot];

  /// Decoded floats, `count` per vertex (U8N → [0,1], S16N → [-1,1], F16/F32 as is).
  Float32List attribute(int slot) {
    final c = _components[slot] ?? (throw TelltaleFormatError('mesh $name has no vertex slot $slot'));
    final (stride, data) = _buffers[c.buffer];
    final bd = ByteData.sublistView(data);
    final out = Float32List(vertexCount * c.count);
    for (var v = 0; v < vertexCount; v++) {
      final base = v * stride + c.offset;
      for (var k = 0; k < c.count; k++) {
        out[v * c.count + k] = switch (c.type) {
          1 => bd.getFloat32(base + 4 * k, Endian.little),
          3 => data[base + k] / 255.0,
          4 => (bd.getInt16(base + 2 * k, Endian.little) / 32767.0).clamp(-1.0, 1.0),
          8 => data[base + k].toDouble(),
          11 => halfToDouble(bd.getUint16(base + 2 * k, Endian.little)),
          _ => throw TelltaleFormatError('mesh $name: unknown vertex component type ${c.type} (slot $slot)'),
        };
      }
    }
    return out;
  }

  /// Raw unsigned bytes of a U8/U8N slot (blend indices), `count` per vertex.
  Uint8List attributeBytes(int slot) {
    final c = _components[slot] ?? (throw TelltaleFormatError('mesh $name has no vertex slot $slot'));
    if (c.type != 3 && c.type != 8) throw TelltaleFormatError('slot $slot is not a byte component');
    final (stride, data) = _buffers[c.buffer];
    final out = Uint8List(vertexCount * c.count);
    for (var v = 0; v < vertexCount; v++) {
      out.setRange(v * c.count, (v + 1) * c.count, data, v * stride + c.offset);
    }
    return out;
  }
}
```
`skeleton_info.dart`:
```dart
import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

class Joint {
  Joint(this.name, this.parentName, this.parentIndex, this.localPos, this.localQuat);
  final int name, parentName, parentIndex;
  final List<double> localPos, localQuat;
}

/// Skeleton (S1 faa1dab0 / S2 5d2bab5b) — rest pose local T·R per joint.
class SkeletonInfo {
  SkeletonInfo._(this.joints) {
    for (var i = 0; i < joints.length; i++) {
      _index[joints[i].name] = i;
    }
  }

  factory SkeletonInfo.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'Skeleton') throw TelltaleFormatError('not a Skeleton (${o.type})');
    return SkeletonInfo._([
      for (final e in (o['mEntries'] as List).cast<MetaObject>())
        Joint(
          (e['mJointName'] as MetaSymbol).crc,
          (e['mParentName'] as MetaSymbol).crc,
          e['mParentIndex'] as int,
          (e['mLocalPos'] as List).cast<double>(),
          (e['mLocalQuat'] as List).cast<double>(),
        )
    ]);
  }

  final List<Joint> joints;
  final _index = <int, int>{};
  int? indexOf(int symbol) => _index[symbol];
}
```
Export the four asset files.

- [ ] **Step 4: Run the unit and gamedata tests, expect PASS.** If the Jesse head bounds differ from the documented 1.506–2.008, investigate before changing the numbers: those values are research evidence.
- [ ] **Step 5: Gates and commit:** `git commit -m "Add typed views: TextureInfo, MeshS1, SkeletonInfo"`

---

### Task 3: `mcsm_convert` package: PNG encoder, BC1/BC3 decoder, texture conversion

**Files:**
- Create: `packages/mcsm_convert/{pubspec.yaml,analysis_options.yaml,lib/mcsm_convert.dart,lib/src/image/png.dart,lib/src/image/bc.dart,lib/src/image/texture_convert.dart}`
- Test: `packages/mcsm_convert/test/image_test.dart`, `test/texture_gamedata_test.dart`
- Modify: root `pubspec.yaml` (workspace member)

**Interfaces:**
- Produces:
  - `Uint8List encodePng(int width, int height, Uint8List rgba)`
  - `Uint8List decodeBc1(Uint8List blocks, int width, int height)` → RGBA8
  - `Uint8List decodeBc3(Uint8List blocks, int width, int height)` → RGBA8
  - `class ConvertedTexture { Uint8List png; Map<String,Object?> sidecar; }`
  - `ConvertedTexture convertTexture(TextureInfo t)`

- [ ] **Step 1: Scaffold.** `packages/mcsm_convert/pubspec.yaml`:
```yaml
name: mcsm_convert
description: Converts Telltale assets (via package:telltale) into our engine's formats (PNG, glTF, JSON).
publish_to: none
environment:
  sdk: ^3.10.0
resolution: workspace
dependencies:
  telltale:
    path: ../telltale
```
Add `- packages/mcsm_convert` to the root workspace. Run `dart pub add --dev test lints`, copy `analysis_options.yaml`, and add `dart_test.yaml` with the `gamedata` tag (timeout 30m). Create `test/support/gamedata.dart`: the same `gameDir` helper as telltale's, with the default path `../../s1`.

- [ ] **Step 2: Failing tests** `test/image_test.dart`

```dart
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

Uint8List bc1Block(int c0, int c1, int indices) {
  final b = ByteData(8)
    ..setUint16(0, c0, Endian.little)
    ..setUint16(2, c1, Endian.little)
    ..setUint32(4, indices, Endian.little);
  return b.buffer.asUint8List();
}

List<int> px(Uint8List rgba, int w, int x, int y) => rgba.sublist((y * w + x) * 4, (y * w + x) * 4 + 4);

void main() {
  group('BC1', () {
    test('4-colour block: endpoints and interpolants (c0 > c1)', () {
      // c0 = pure red (0xF800), c1 = pure blue (0x001F); pixel i uses index i % 4 → row-major, LSB first
      final rgba = decodeBc1(bc1Block(0xF800, 0x001F, 0xE4E4E4E4), 4, 4); // indices 0,1,2,3 per row
      expect(px(rgba, 4, 0, 0), [255, 0, 0, 255]);
      expect(px(rgba, 4, 1, 0), [0, 0, 255, 255]);
      expect(px(rgba, 4, 2, 0), [170, 0, 85, 255]);
      expect(px(rgba, 4, 3, 0), [85, 0, 170, 255]);
    });
    test('3-colour block with transparent black (c0 <= c1)', () {
      final rgba = decodeBc1(bc1Block(0x001F, 0xF800, 0xFFFFFFFF), 4, 4); // all index 3
      expect(px(rgba, 4, 2, 2), [0, 0, 0, 0]);
    });
    test('BC1 6x5 crops partial blocks', () {
      final blocks = Uint8List.fromList([for (var i = 0; i < 4; i++) ...bc1Block(0xF800, 0xF800, 0)]);
      final rgba = decodeBc1(blocks, 6, 5);
      expect(rgba.length, 6 * 5 * 4);
      expect(px(rgba, 6, 5, 4), [255, 0, 0, 255]);
    });
  });

  test('BC3 alpha: 8-alpha mode endpoints and interpolation', () {
    // alpha0=255, alpha1=0; index bits: pixel0=0 (255), pixel1=1 (0), pixel2=2 ((6*255+1*0)/7=219)
    final alpha = ByteData(8)
      ..setUint8(0, 255)
      ..setUint8(1, 0);
    final bits = 0 | (1 << 3) | (2 << 6);
    for (var i = 0; i < 6; i++) {
      alpha.setUint8(2 + i, (bits >> (8 * i)) & 0xff);
    }
    final block = Uint8List.fromList([...alpha.buffer.asUint8List(), ...bc1Block(0xFFFF, 0x0000, 0)]);
    final rgba = decodeBc3(block, 4, 4);
    expect(px(rgba, 4, 0, 0)[3], 255);
    expect(px(rgba, 4, 1, 0)[3], 0);
    expect(px(rgba, 4, 2, 0)[3], 219);
    expect(px(rgba, 4, 0, 0).sublist(0, 3), [255, 255, 255]);
  });

  test('PNG: signature, IHDR, IDAT inflates to filtered rows, CRCs valid', () {
    final rgba = Uint8List.fromList([255, 0, 0, 255, 0, 255, 0, 128]); // 2x1
    final png = encodePng(2, 1, rgba);
    expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final bd = ByteData.sublistView(png);
    var p = 8;
    final chunks = <String, Uint8List>{};
    while (p < png.length) {
      final len = bd.getUint32(p);
      final type = String.fromCharCodes(png.sublist(p + 4, p + 8));
      chunks[type] = png.sublist(p + 8, p + 8 + len);
      expect(bd.getUint32(p + 8 + len), crc32(png.sublist(p + 4, p + 8 + len)), reason: '$type CRC');
      p += 12 + len;
    }
    expect(chunks.keys, ['IHDR', 'IDAT', 'IEND']);
    expect(ByteData.sublistView(chunks['IHDR']!).getUint32(0), 2);
    expect(chunks['IHDR']![8], 8); // bit depth
    expect(chunks['IHDR']![9], 6); // RGBA
    expect(ZLibDecoder().convert(chunks['IDAT']!), [0, ...rgba]);
  });
}
```
`test/texture_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'dart:io';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  test('every 25th S1 texture converts; sizes and sidecars sane', () {
    final vfs = GameVfs.mount(GameInstall.open(dir!));
    final reg = MetaTypeRegistry.s1;
    final winners = [for (final c in vfs.allCopies()) if (c.first.name.toLowerCase().endsWith('.d3dtx')) c.first]
      ..sort((a, b) => a.name.compareTo(b.name));
    final failures = <String>[];
    var n = 0;
    final outDir = Directory.systemTemp.createTempSync('tex');
    for (var i = 0; i < winners.length; i += 25) {
      n++;
      try {
        final t = TextureInfo.fromMeta(MetaFile.parse(winners[i].open(), reg));
        final c = convertTexture(t);
        expect(c.sidecar['width'], t.width);
        if (n <= 5) File('${outDir.path}/${winners[i].name}.png').writeAsBytesSync(c.png);
      } on TelltaleFormatError catch (e) {
        failures.add('${winners[i].name}: ${e.message}');
      }
    }
    print('textures: $n converted, ${failures.length} failed; samples in ${outDir.path}\n  ${failures.take(10).join('\n  ')}');
    expect(failures, isEmpty);
    vfs.close();
  }, skip: dir == null ? 'no s1 install' : false);
}
```
- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement**

`lib/src/image/png.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
}, growable: false);

/// CRC-32 (ISO-HDLC), as used by PNG chunks.
int crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// RGBA8 → PNG (filter 0 rows, zlib level 9). Our own minimal encoder.
Uint8List encodePng(int width, int height, Uint8List rgba) {
  if (rgba.length != width * height * 4) throw ArgumentError('rgba length ${rgba.length} != $width x $height x 4');
  final raw = Uint8List(height * (width * 4 + 1));
  for (var y = 0; y < height; y++) {
    raw[y * (width * 4 + 1)] = 0;
    raw.setRange(y * (width * 4 + 1) + 1, (y + 1) * (width * 4 + 1), rgba, y * width * 4);
  }
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final head = Uint8List(4)..buffer.asByteData().setUint32(0, data.length);
    final body = [...type.codeUnits, ...data];
    out
      ..add(head)
      ..add(body)
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, crc32(body)));
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', ZLibEncoder(level: 9).convert(raw));
  chunk('IEND', const []);
  return out.toBytes();
}
```
`lib/src/image/bc.dart`:
```dart
import 'dart:typed_data';

int _expand5(int v) => (v << 3) | (v >> 2);
int _expand6(int v) => (v << 2) | (v >> 4);

List<List<int>> _palette(int c0, int c1, {required bool forceFour}) {
  List<int> rgb(int c) => [_expand5((c >> 11) & 0x1f), _expand6((c >> 5) & 0x3f), _expand5(c & 0x1f)];
  final a = rgb(c0), b = rgb(c1);
  if (forceFour || c0 > c1) {
    return [
      [...a, 255],
      [...b, 255],
      [for (var i = 0; i < 3; i++) (2 * a[i] + b[i] + 1) ~/ 3, 255],
      [for (var i = 0; i < 3; i++) (a[i] + 2 * b[i] + 1) ~/ 3, 255],
    ];
  }
  return [
    [...a, 255],
    [...b, 255],
    [for (var i = 0; i < 3; i++) (a[i] + b[i] + 1) ~/ 2, 255],
    [0, 0, 0, 0],
  ];
}

void _colorBlock(ByteData bd, int at, Uint8List out, int w, int h, int bx, int by, {required bool bc3}) {
  final c0 = bd.getUint16(at, Endian.little), c1 = bd.getUint16(at + 2, Endian.little);
  final idx = bd.getUint32(at + 4, Endian.little);
  final pal = _palette(c0, c1, forceFour: bc3);
  for (var p = 0; p < 16; p++) {
    final x = bx * 4 + (p & 3), y = by * 4 + (p >> 2);
    if (x >= w || y >= h) continue;
    final c = pal[(idx >> (2 * p)) & 3];
    final o = (y * w + x) * 4;
    out[o] = c[0];
    out[o + 1] = c[1];
    out[o + 2] = c[2];
    if (!bc3) out[o + 3] = c[3];
  }
}

/// BC1 (DXT1) blocks → RGBA8, cropping partial blocks.
Uint8List decodeBc1(Uint8List blocks, int width, int height) {
  final bw = (width + 3) ~/ 4, bh = (height + 3) ~/ 4;
  if (blocks.length < bw * bh * 8) throw ArgumentError('BC1 data too short');
  final out = Uint8List(width * height * 4);
  final bd = ByteData.sublistView(blocks);
  for (var by = 0; by < bh; by++) {
    for (var bx = 0; bx < bw; bx++) {
      _colorBlock(bd, (by * bw + bx) * 8, out, width, height, bx, by, bc3: false);
    }
  }
  return out;
}

/// BC3 (DXT5) blocks → RGBA8.
Uint8List decodeBc3(Uint8List blocks, int width, int height) {
  final bw = (width + 3) ~/ 4, bh = (height + 3) ~/ 4;
  if (blocks.length < bw * bh * 16) throw ArgumentError('BC3 data too short');
  final out = Uint8List(width * height * 4);
  final bd = ByteData.sublistView(blocks);
  for (var by = 0; by < bh; by++) {
    for (var bx = 0; bx < bw; bx++) {
      final at = (by * bw + bx) * 16;
      final a0 = blocks[at], a1 = blocks[at + 1];
      var bits = 0;
      for (var i = 0; i < 6; i++) {
        bits |= blocks[at + 2 + i] << (8 * i);
      }
      final alphas = a0 > a1
          ? [a0, a1, for (var i = 1; i < 7; i++) ((7 - i) * a0 + i * a1 + 3) ~/ 7]
          : [a0, a1, for (var i = 1; i < 5; i++) ((5 - i) * a0 + i * a1 + 2) ~/ 5, 0, 255];
      _colorBlock(bd, at + 8, out, width, height, bx, by, bc3: true);
      for (var p = 0; p < 16; p++) {
        final x = bx * 4 + (p & 3), y = by * 4 + (p >> 2);
        if (x >= width || y >= height) continue;
        out[(y * width + x) * 4 + 3] = alphas[(bits >> (3 * p)) & 7];
      }
    }
  }
  return out;
}
```
Check the BC3 test expectation against this formula: `((7-1)*255 + 1*0 + 3) ~/ 7` = `1533 ~/ 7` = 219. Matches.

`lib/src/image/texture_convert.dart`:
```dart
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'bc.dart';
import 'png.dart';

class ConvertedTexture {
  ConvertedTexture(this.png, this.sidecar);
  final Uint8List png;
  final Map<String, Object?> sidecar;
}

String _wrap(int w) => switch (w) { 1 => 'repeat', _ => 'clamp' };

/// T3Texture (S1 v5) → PNG (mip 0) + sidecar describing what PNG can't hold.
ConvertedTexture convertTexture(TextureInfo t) {
  final top = t.topMip();
  final rgba = switch (t.format) {
    0x40 => decodeBc1(top, t.width, t.height),
    0x42 => decodeBc3(top, t.width, t.height),
    0x0a => Uint8List.fromList(top),
    0x00 => () {
        final o = Uint8List(top.length);
        for (var i = 0; i < top.length; i += 4) {
          o[i] = top[i + 2];
          o[i + 1] = top[i + 1];
          o[i + 2] = top[i];
          o[i + 3] = top[i + 3];
        }
        return o;
      }(),
    _ => throw TelltaleFormatError('unsupported texture format 0x${t.format.toRadixString(16)}', source: t.name),
  };
  return ConvertedTexture(encodePng(t.width, t.height, rgba), {
    'name': t.name,
    'width': t.width,
    'height': t.height,
    'sourceFormat': t.format,
    'type': t.type,
    'colorSpace': t.gamma == 1 ? 'srgb' : 'linear',
    'filter': t.pointSampled ? 'nearest' : 'linear',
    'wrapU': _wrap(t.wrapU),
    'wrapV': _wrap(t.wrapV),
    'alphaMode': t.alphaMode,
    'hdrLightmapScale': t.hdrLightmapScale,
    'mipCount': t.mipCount,
  });
}
```
`lib/mcsm_convert.dart` exports `src/image/png.dart`, `src/image/bc.dart` and `src/image/texture_convert.dart`.

- [ ] **Step 5: Run the tests, expect PASS.** Then **look** at the sample PNGs written by the gamedata test, with the Read tool. A block texture should be recognisable pixel art, and a lightmap should be a smooth gradient atlas. Record what you saw in the ledger.
- [ ] **Step 6: Gates and commit:** `git commit -m "Add mcsm_convert: PNG encoder, BC1/BC3 decoder, texture conversion"`

---

### Task 4: glTF builder, GLB writer, structural validator

**Files:**
- Create: `packages/mcsm_convert/lib/src/gltf/{gltf_builder.dart,gltf_validate.dart,mat4.dart}`
- Test: `packages/mcsm_convert/test/gltf_test.dart`

**Interfaces:**
- Produces:
  - `class GltfBuilder`:
    - `int addFloatAccessor(Float32List data, String type, {bool minMax = false, int? target})`
    - `int addIndexAccessor(Uint16List data)`
    - `int addUByte4Accessor(Uint8List data, {bool normalized = false})`
    - `int addUShort4Accessor(Uint16List data)`
    - `int addMatrixAccessor(Float32List data)` (MAT4)
    - `int addImage(String uri)`
    - `int addSampler({required bool nearest, required String wrapS, required String wrapT})`
    - `int addTexture(int image, int sampler)`
    - `int addMaterial(Map<String,Object?> m)`
    - `int addMesh(String name, List<Map<String,Object?>> primitives)`
    - `int addNode(Map<String,Object?> n)`
    - `int addSkin(Map<String,Object?> s)`
    - `void setScene(List<int> nodes)`
    - `Map<String,Object?> get json`
    - `Uint8List toGlb()`
  - `List<String> validateGltf(Map<String,Object?> json, Uint8List bin)`
  - `({Map<String,Object?> json, Uint8List bin}) readGlb(Uint8List glb)`
  - `mat4.dart`:
    - `Float64List mat4Compose(List<double> t, List<double> q)` (column-major T·R)
    - `Float64List mat4Mul(Float64List a, Float64List b)`
    - `Float64List mat4InvertAffine(Float64List m)`

- [ ] **Step 1: Failing tests** `test/gltf_test.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

void main() {
  GltfBuilder triangle({List<int> idx = const [0, 1, 2]}) {
    final b = GltfBuilder();
    final pos = b.addFloatAccessor(Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]), 'VEC3', minMax: true);
    final ind = b.addIndexAccessor(Uint16List.fromList(idx));
    final mesh = b.addMesh('tri', [
      {'attributes': {'POSITION': pos}, 'indices': ind},
    ]);
    b.setScene([b.addNode({'mesh': mesh})]);
    return b;
  }

  test('GLB: header, JSON chunk (space-padded), BIN chunk (zero-padded), 4-byte alignment', () {
    final glb = triangle().toGlb();
    final bd = ByteData.sublistView(glb);
    expect(bd.getUint32(0, Endian.little), 0x46546C67); // 'glTF'
    expect(bd.getUint32(4, Endian.little), 2);
    expect(bd.getUint32(8, Endian.little), glb.length);
    expect(bd.getUint32(16, Endian.little), 0x4E4F534A); // 'JSON'
    final jsonLen = bd.getUint32(12, Endian.little);
    expect(jsonLen % 4, 0);
    expect(bd.getUint32(20 + jsonLen + 4, Endian.little), 0x004E4942); // 'BIN\0'
    final parsed = readGlb(glb);
    expect((parsed.json['asset'] as Map)['version'], '2.0');
    expect(validateGltf(parsed.json, parsed.bin), isEmpty);
  });

  test('POSITION accessor carries min/max', () {
    final acc = (triangle().json['accessors'] as List).first as Map;
    expect(acc['min'], [0, 0, 0]);
    expect(acc['max'], [1, 1, 0]);
  });

  test('validator flags out-of-range index', () {
    final b = triangle(idx: [0, 1, 7]);
    final p = readGlb(b.toGlb());
    expect(validateGltf(p.json, p.bin), [contains('index 7')]);
  });

  test('validator flags accessor past its buffer view', () {
    final b = triangle();
    final json = jsonDecode(jsonEncode(b.json)) as Map<String, Object?>;
    ((json['accessors'] as List).first as Map)['count'] = 99;
    expect(validateGltf(json, readGlb(b.toGlb()).bin), contains(contains('exceeds bufferView')));
  });

  test('mat4: compose then invert gives identity', () {
    final m = mat4Compose([1, 2, 3], [0, 0.7071067811865476, 0, 0.7071067811865476]);
    final i = mat4Mul(m, mat4InvertAffine(m));
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        expect(i[c * 4 + r], closeTo(r == c ? 1 : 0, 1e-9));
      }
    }
  });
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`mat4.dart` (column-major, as glTF):
```dart
import 'dart:typed_data';

Float64List mat4Compose(List<double> t, List<double> q) {
  final x = q[0], y = q[1], z = q[2], w = q[3];
  return Float64List.fromList([
    1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0,
    2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0,
    2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0,
    t[0], t[1], t[2], 1,
  ]);
}

Float64List mat4Mul(Float64List a, Float64List b) {
  final o = Float64List(16);
  for (var c = 0; c < 4; c++) {
    for (var r = 0; r < 4; r++) {
      var s = 0.0;
      for (var k = 0; k < 4; k++) {
        s += a[k * 4 + r] * b[c * 4 + k];
      }
      o[c * 4 + r] = s;
    }
  }
  return o;
}

/// Inverse of an affine matrix (rotation/scale + translation).
Float64List mat4InvertAffine(Float64List m) {
  final a = m[0], b = m[4], c = m[8], d = m[1], e = m[5], f = m[9], g = m[2], h = m[6], i = m[10];
  final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
  final inv = [
    (e * i - f * h) / det, -(b * i - c * h) / det, (b * f - c * e) / det,
    -(d * i - f * g) / det, (a * i - c * g) / det, -(a * f - c * d) / det,
    (d * h - e * g) / det, -(a * h - b * g) / det, (a * e - b * d) / det,
  ];
  final tx = m[12], ty = m[13], tz = m[14];
  return Float64List.fromList([
    inv[0], inv[3], inv[6], 0,
    inv[1], inv[4], inv[7], 0,
    inv[2], inv[5], inv[8], 0,
    -(inv[0] * tx + inv[1] * ty + inv[2] * tz),
    -(inv[3] * tx + inv[4] * ty + inv[5] * tz),
    -(inv[6] * tx + inv[7] * ty + inv[8] * tz),
    1,
  ]);
}
```
`gltf_builder.dart`:
```dart
import 'dart:convert';
import 'dart:typed_data';

/// Minimal glTF 2.0 builder with one binary buffer, written as GLB.
class GltfBuilder {
  final _bin = BytesBuilder();
  final Map<String, Object?> json = {
    'asset': {'version': '2.0', 'generator': 'mcsm_convert'},
    'buffers': <Object?>[],
    'bufferViews': <Object?>[],
    'accessors': <Object?>[],
  };

  List<Object?> _list(String k) => (json[k] ??= <Object?>[]) as List<Object?>;

  int _view(Uint8List bytes, {int? target}) {
    while (_bin.length % 4 != 0) {
      _bin.addByte(0);
    }
    final views = _list('bufferViews');
    views.add({'buffer': 0, 'byteOffset': _bin.length, 'byteLength': bytes.length, if (target != null) 'target': target});
    _bin.add(bytes);
    return views.length - 1;
  }

  int _accessor(Map<String, Object?> a) {
    final l = _list('accessors')..add(a);
    return l.length - 1;
  }

  static const _sizes = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16};

  int addFloatAccessor(Float32List data, String type, {bool minMax = false, int? target = 34962}) {
    final n = _sizes[type]!;
    final view = _view(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), target: target);
    List<num>? mn, mx;
    if (minMax && data.isNotEmpty) {
      mn = List<num>.filled(n, double.infinity);
      mx = List<num>.filled(n, -double.infinity);
      for (var i = 0; i < data.length; i++) {
        final k = i % n;
        if (data[i] < mn[k]) mn[k] = data[i];
        if (data[i] > mx[k]) mx[k] = data[i];
      }
    }
    return _accessor({
      'bufferView': view, 'componentType': 5126, 'count': data.length ~/ n, 'type': type,
      if (mn != null) 'min': mn, if (mx != null) 'max': mx,
    });
  }

  int addIndexAccessor(Uint16List data) {
    final view = _view(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), target: 34963);
    return _accessor({'bufferView': view, 'componentType': 5123, 'count': data.length, 'type': 'SCALAR'});
  }

  int addUByte4Accessor(Uint8List data, {bool normalized = false}) {
    final view = _view(data, target: 34962);
    return _accessor({
      'bufferView': view, 'componentType': 5121, 'count': data.length ~/ 4, 'type': 'VEC4',
      if (normalized) 'normalized': true,
    });
  }

  int addUShort4Accessor(Uint16List data) {
    final view = _view(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), target: 34962);
    return _accessor({'bufferView': view, 'componentType': 5123, 'count': data.length ~/ 4, 'type': 'VEC4'});
  }

  int addMatrixAccessor(Float32List data) => addFloatAccessor(data, 'MAT4', target: null);

  int _add(String key, Map<String, Object?> v) {
    final l = _list(key)..add(v);
    return l.length - 1;
  }

  int addImage(String uri) => _add('images', {'uri': uri});
  int addSampler({required bool nearest, required String wrapS, required String wrapT}) {
    int wrap(String w) => w == 'repeat' ? 10497 : 33071;
    return _add('samplers', {
      'magFilter': nearest ? 9728 : 9729,
      'minFilter': nearest ? 9728 : 9987,
      'wrapS': wrap(wrapS),
      'wrapT': wrap(wrapT),
    });
  }

  int addTexture(int image, int sampler) => _add('textures', {'source': image, 'sampler': sampler});
  int addMaterial(Map<String, Object?> m) => _add('materials', m);
  int addMesh(String name, List<Map<String, Object?>> primitives) =>
      _add('meshes', {'name': name, 'primitives': primitives});
  int addNode(Map<String, Object?> n) => _add('nodes', n);
  int addSkin(Map<String, Object?> s) => _add('skins', s);

  void setScene(List<int> nodes) {
    json['scenes'] = [
      {'nodes': nodes}
    ];
    json['scene'] = 0;
  }

  Uint8List toGlb() {
    while (_bin.length % 4 != 0) {
      _bin.addByte(0);
    }
    final bin = _bin.toBytes();
    json['buffers'] = [
      {'byteLength': bin.length}
    ];
    final js = utf8.encode(jsonEncode(json));
    final jsonPad = (4 - js.length % 4) % 4;
    final total = 12 + 8 + js.length + jsonPad + 8 + bin.length;
    final out = BytesBuilder();
    void u32(int v) => out.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
    u32(0x46546C67);
    u32(2);
    u32(total);
    u32(js.length + jsonPad);
    u32(0x4E4F534A);
    out
      ..add(js)
      ..add(List.filled(jsonPad, 0x20));
    u32(bin.length);
    u32(0x004E4942);
    out.add(bin);
    return out.toBytes();
  }
}

({Map<String, Object?> json, Uint8List bin}) readGlb(Uint8List glb) {
  final bd = ByteData.sublistView(glb);
  final jl = bd.getUint32(12, Endian.little);
  final json = jsonDecode(utf8.decode(glb.sublist(20, 20 + jl))) as Map<String, Object?>;
  final bl = bd.getUint32(20 + jl, Endian.little);
  return (json: json, bin: Uint8List.sublistView(glb, 28 + jl, 28 + jl + bl));
}
```
`gltf_validate.dart`:
```dart
import 'dart:typed_data';

const _compSize = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4};
const _typeSize = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16};

/// Structural checks we rely on (not a full Khronos validator).
List<String> validateGltf(Map<String, Object?> json, Uint8List bin) {
  final p = <String>[];
  final views = (json['bufferViews'] as List? ?? const []).cast<Map>();
  final accs = (json['accessors'] as List? ?? const []).cast<Map>();
  for (var i = 0; i < views.length; i++) {
    final v = views[i];
    final off = (v['byteOffset'] as int?) ?? 0, len = v['byteLength'] as int;
    if (off + len > bin.length) p.add('bufferView $i exceeds buffer');
  }
  for (var i = 0; i < accs.length; i++) {
    final a = accs[i];
    final v = views[a['bufferView'] as int];
    final need = (a['count'] as int) * _compSize[a['componentType']]! * _typeSize[a['type']]!;
    if (need > (v['byteLength'] as int)) p.add('accessor $i exceeds bufferView ${a['bufferView']}');
  }
  int count(int acc) => accs[acc]['count'] as int;
  List<int> ushorts(int acc) {
    final v = views[accs[acc]['bufferView'] as int];
    final off = (v['byteOffset'] as int?) ?? 0;
    final bd = ByteData.sublistView(bin, off);
    return [for (var k = 0; k < count(acc); k++) bd.getUint16(k * 2, Endian.little)];
  }

  final skins = (json['skins'] as List? ?? const []).cast<Map>();
  for (final m in (json['meshes'] as List? ?? const []).cast<Map>()) {
    for (final prim in (m['primitives'] as List).cast<Map>()) {
      final attrs = (prim['attributes'] as Map).cast<String, int>();
      final vcount = count(attrs['POSITION']!);
      for (final e in attrs.entries) {
        if (count(e.value) != vcount) p.add('${m['name']}: ${e.key} count ${count(e.value)} != $vcount');
      }
      if (prim['indices'] != null) {
        for (final ix in ushorts(prim['indices'] as int)) {
          if (ix >= vcount) {
            p.add('${m['name']}: index $ix >= vertex count $vcount');
            break;
          }
        }
      }
      if (attrs['JOINTS_0'] != null && skins.isNotEmpty) {
        final nj = (skins.first['joints'] as List).length;
        for (final j in ushorts(attrs['JOINTS_0']!)) {
          if (j >= nj) {
            p.add('${m['name']}: joint $j >= skin joints $nj');
            break;
          }
        }
      }
    }
  }
  return p;
}
```
Export the three files.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add glTF builder, GLB writer and structural validator"`

---

### Task 5: Mesh (S1) → glb, with optional skin

**Files:**
- Create: `packages/mcsm_convert/lib/src/mesh/mesh_convert.dart`
- Test: `packages/mcsm_convert/test/mesh_test.dart`, `test/mesh_gamedata_test.dart`

**Interfaces:**
- Consumes: `MeshS1`, `SkeletonInfo`, `GltfBuilder`, `validateGltf`, `mat4*`.
- Produces:
  - `class TextureBinding { final String uri; final bool nearest; final String wrapS, wrapT; }`
  - `Uint8List convertMeshS1(MeshS1 mesh, {SkeletonInfo? skeleton, TextureBinding? Function(int textureCrc)? textures, SymbolNames? names})`
- Rules:
  - One primitive per triangle set, using indices `[start, start + 3·numPrimitives)`.
  - Shared attribute accessors: POSITION (slot 0, with min/max), NORMAL (slot 2), TANGENT (slot 7, VEC4, only if present with 4 components), TEXCOORD_0 (slot 1), TEXCOORD_1 (slot 9), TEXCOORD_2 (slot 10), COLOR_0 (slot 5, normalized ubyte), `_TOON_NORMAL` (slot 8).
  - Materials: base colour from slot 0 (diffuse). `alphaMode` 0 → OPAQUE; 2 or 3 → MASK (cutoff 0.5); 4 → MASK; others → BLEND. `doubleSided` = set flags & 0x10. `extras` = every triangle-set member value, plus `textures: {slotName: uri}` for slots 1, 2, 3, 4 and 11.
  - **Skin** (if `skeleton` is given and the mesh has palettes):
    - Joint nodes follow skeleton order (`children` from `parentIndex`), with TRS from localPos/localQuat.
    - `inverseBindMatrices` = inverse(global rest).
    - JOINTS_0 = (jointIndex, 0, 0, 0) and WEIGHTS_0 = (1, 0, 0, 0) when there is no slot 3. Otherwise use the four indices with slot-3 weights, renormalised.
    - Joint index = `skeleton.indexOf(palettes[set.bonePalette][blend/3])`, assigned per set over that set's index range.
    - A missing bone throws `TelltaleFormatError` naming the symbol.

- [ ] **Step 1: Failing tests** `test/mesh_test.dart`

Build synthetic `MeshS1` objects through `MetaFile` with the `metaFileOf` helper. Copy it from `packages/telltale/test/assets/assets_test.dart` into `test/support/meta_fixtures.dart`, together with a builder `meshFile(positions, indices, sets: [(start, count, palette)], palettes, blend)`. That builder emits buffer 0 = POSITION F32×3 + blend U8×4 (slot 4) and buffer 1 = UV F32×2 (slot 1).
```dart
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/meta_fixtures.dart';

void main() {
  test('static mesh: one primitive per set, shared attributes, valid', () {
    final m = MeshS1.fromMeta(meshFile(
      positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0],
      indices: [0, 1, 2, 1, 3, 2],
      sets: [(0, 1, -1), (3, 1, -1)],
    ));
    final p = readGlb(convertMeshS1(m));
    expect(validateGltf(p.json, p.bin), isEmpty);
    final prims = ((p.json['meshes'] as List).single as Map)['primitives'] as List;
    expect(prims, hasLength(2));
    expect((prims[0] as Map)['attributes'], (prims[1] as Map)['attributes']);
  });

  test('joints follow each set\'s palette', () {
    final root = crc64OfName('root'), a = crc64OfName('a'), b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(skeletonFile([('root', -1), ('a', 0), ('b', 0)]));
    final m = MeshS1.fromMeta(meshFile(
      positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0, 2, 2, 0, 3, 3, 0],
      indices: [0, 1, 2, 3, 4, 5],
      sets: [(0, 1, 0), (3, 1, 1)],
      palettes: [[a], [b, root]],
      blend: [0, 0, 0, 0, 0, 3],
    ));
    final p = readGlb(convertMeshS1(m, skeleton: skl));
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(jointsOf(p), [1, 1, 1, 2, 2, 0]); // a=1, b=2, root=0 via second palette
  });

  test('unknown palette bone throws with symbol', () {
    final skl = SkeletonInfo.fromMeta(skeletonFile([('root', -1)]));
    final m = MeshS1.fromMeta(meshFile(
      positions: [0, 0, 0, 1, 0, 0, 0, 1, 0], indices: [0, 1, 2], sets: [(0, 1, 0)],
      palettes: [[crc64OfName('nobody')]], blend: [0, 0, 0],
    ));
    expect(() => convertMeshS1(m, skeleton: skl),
        throwsA(isA<TelltaleFormatError>().having((e) => e.message, 'm', contains(hex64(crc64OfName('nobody'))))));
  });
}
```
`skeletonFile` and `jointsOf` are helpers in `meta_fixtures.dart`. `jointsOf` reads the first JOINTS_0 accessor's first component per vertex from the GLB.

`test/mesh_gamedata_test.dart`:
- Convert Jesse's male head, torso, legs and arms with `skM1_jesse.skl`, plus `adv_forestTreehouse_meshesA.d3dmesh` (static) and every 50th S1 mesh (static).
- Validate each with `validateGltf`. Expect no problems and no exceptions, except meshes whose vertex-component types are unknown (list them).
- Write the Jesse and treehouse `.glb` files to a temp dir and print the path, for the Khronos validator step.

- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement** `mesh_convert.dart`

```dart
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import '../gltf/gltf_builder.dart';
import '../gltf/mat4.dart';

class TextureBinding {
  const TextureBinding(this.uri, {required this.nearest, required this.wrapS, required this.wrapT});
  final String uri;
  final bool nearest;
  final String wrapS, wrapT;
}

const _slotNames = {1: 'lightmap', 2: 'normal', 3: 'environment', 4: 'detail', 11: 'emissive'};

Object? _plain(Object? v) => switch (v) {
      MetaSymbol s => hex64(s.crc),
      MetaHandle h => hex64(h.crc),
      MetaObject o => {for (final e in o.fields.entries) e.key: _plain(e.value)},
      List l => [for (final e in l) _plain(e)],
      MetaF32Bits b => 'f32:${b.bits.toRadixString(16)}',
      _ => v,
    };

/// S1 D3DMesh → GLB (docs/formats/visual.md; spec plan 2b rules).
Uint8List convertMeshS1(MeshS1 mesh,
    {SkeletonInfo? skeleton, TextureBinding? Function(int textureCrc)? textures, SymbolNames? names}) {
  final b = GltfBuilder();
  final attrs = <String, int>{};
  attrs['POSITION'] = b.addFloatAccessor(mesh.attribute(0), 'VEC3', minMax: true);
  if (mesh.component(2) != null) {
    final n = mesh.attribute(2);
    final c = mesh.component(2)!.count;
    final out = Float32List(mesh.vertexCount * 3);
    for (var v = 0; v < mesh.vertexCount; v++) {
      final x = n[v * c], y = n[v * c + 1], z = n[v * c + 2];
      final l = (x * x + y * y + z * z);
      final inv = l > 0 ? 1 / sqrtD(l) : 0.0;
      out[v * 3] = x * inv;
      out[v * 3 + 1] = y * inv;
      out[v * 3 + 2] = z * inv;
    }
    attrs['NORMAL'] = b.addFloatAccessor(out, 'VEC3');
  }
  if (mesh.component(7)?.count == 4) {
    final t = mesh.attribute(7);
    for (var v = 0; v < mesh.vertexCount; v++) {
      t[v * 4 + 3] = t[v * 4 + 3] < 0 ? -1 : 1;
    }
    attrs['TANGENT'] = b.addFloatAccessor(t, 'VEC4');
  }
  for (final (slot, name) in const [(1, 'TEXCOORD_0'), (9, 'TEXCOORD_1'), (10, 'TEXCOORD_2')]) {
    if (mesh.component(slot)?.count == 2) attrs[name] = b.addFloatAccessor(mesh.attribute(slot), 'VEC2');
  }
  if (mesh.component(5)?.count == 4) {
    attrs['COLOR_0'] = b.addUByte4Accessor(mesh.attributeBytes(5), normalized: true);
  }
  if (mesh.component(8)?.count == 3) attrs['_TOON_NORMAL'] = b.addFloatAccessor(mesh.attribute(8), 'VEC3');

  int? skin;
  final jointNodes = <int>[];
  if (skeleton != null && mesh.bonePalettes.isNotEmpty && mesh.component(4) != null) {
    final blend = mesh.attributeBytes(4);
    final bc = mesh.component(4)!.count;
    final joints = Uint16List(mesh.vertexCount * 4);
    final weights = Float32List(mesh.vertexCount * 4);
    final w = mesh.component(3) != null ? mesh.attribute(3) : null;
    final wc = mesh.component(3)?.count ?? 0;
    for (final set in mesh.sets) {
      if (set.bonePalette < 0) continue;
      final pal = mesh.bonePalettes[set.bonePalette];
      for (var v = set.minVert; v <= set.maxVert; v++) {
        var sum = 0.0;
        for (var k = 0; k < (w == null ? 1 : 4); k++) {
          final local = blend[v * bc + k] ~/ 3;
          if (local >= pal.length) {
            throw TelltaleFormatError('${mesh.name}: blend index ${blend[v * bc + k]} beyond palette ${set.bonePalette}');
          }
          final sym = pal[local];
          final j = skeleton.indexOf(sym) ??
              (throw TelltaleFormatError('${mesh.name}: palette bone ${hex64(sym)} not in skeleton'));
          joints[v * 4 + k] = j;
          final wt = w == null ? 1.0 : w[v * wc + k].abs();
          weights[v * 4 + k] = wt;
          sum += wt;
        }
        if (sum > 0) {
          for (var k = 0; k < 4; k++) {
            weights[v * 4 + k] /= sum;
          }
        }
      }
    }
    attrs['JOINTS_0'] = b.addUShort4Accessor(joints);
    attrs['WEIGHTS_0'] = b.addFloatAccessor(weights, 'VEC4');

    final globals = <Float64List>[];
    for (var i = 0; i < skeleton.joints.length; i++) {
      final j = skeleton.joints[i];
      final local = mat4Compose(j.localPos, j.localQuat);
      globals.add(j.parentIndex < 0 ? local : mat4Mul(globals[j.parentIndex], local));
    }
    final ibm = Float32List(16 * skeleton.joints.length);
    for (var i = 0; i < globals.length; i++) {
      ibm.setRange(i * 16, i * 16 + 16, mat4InvertAffine(globals[i]));
    }
    final firstJoint = (b.json['nodes'] as List?)?.length ?? 0;
    for (var i = 0; i < skeleton.joints.length; i++) {
      final j = skeleton.joints[i];
      jointNodes.add(b.addNode({
        'name': names?.nameOf(j.name) ?? hex64(j.name),
        'translation': j.localPos,
        'rotation': j.localQuat,
        'children': [
          for (var c = 0; c < skeleton.joints.length; c++)
            if (skeleton.joints[c].parentIndex == i) firstJoint + c
        ],
      }));
    }
    skin = b.addSkin({'joints': jointNodes, 'inverseBindMatrices': b.addMatrixAccessor(ibm), 'skeleton': jointNodes.first});
  }

  final texCache = <int, int?>{};
  int? textureIndex(int crc) => texCache.putIfAbsent(crc, () {
        final tb = textures?.call(crc);
        if (tb == null) return null;
        return b.addTexture(b.addImage(tb.uri), b.addSampler(nearest: tb.nearest, wrapS: tb.wrapS, wrapT: tb.wrapT));
      });

  final prims = <Map<String, Object?>>[];
  for (var s = 0; s < mesh.sets.length; s++) {
    final set = mesh.sets[s];
    final idx = Uint16List.sublistView(mesh.indices, set.startIndex, set.startIndex + 3 * set.numPrimitives);
    TextureRefS1? ref(int slot) {
      final i = set.txIndex[slot];
      return i >= 0 && i < mesh.textures[slot].length ? mesh.textures[slot][i] : null;
    }

    final diffuse = ref(0);
    final alpha = set.raw['mAlphaMode'] as int;
    final mat = b.addMaterial({
      'name': '${mesh.name}#$s',
      'pbrMetallicRoughness': {
        'metallicFactor': 0.0,
        'roughnessFactor': 1.0,
        if (diffuse != null && textureIndex(diffuse.texture) != null)
          'baseColorTexture': {'index': textureIndex(diffuse.texture)},
      },
      'alphaMode': switch (alpha) { 0 => 'OPAQUE', 2 || 3 || 4 => 'MASK', _ => 'BLEND' },
      if (alpha >= 2 && alpha <= 4) 'alphaCutoff': 0.5,
      'doubleSided': set.flags & 0x10 != 0,
      'extras': {
        'telltale': _plain(set.raw),
        'textures': {
          for (final e in _slotNames.entries)
            if (ref(e.key) != null)
              e.value: textures?.call(ref(e.key)!.texture)?.uri ?? hex64(ref(e.key)!.texture),
        },
      },
    });
    prims.add({'attributes': attrs, 'indices': b.addIndexAccessor(Uint16List.fromList(idx)), 'material': mat});
  }
  final meshIndex = b.addMesh(mesh.name, prims);
  final meshNode = b.addNode({'name': mesh.name, 'mesh': meshIndex, if (skin != null) 'skin': skin});
  b.setScene([meshNode, if (jointNodes.isNotEmpty) jointNodes.first]);
  return b.toGlb();
}

double sqrtD(double x) => x <= 0 ? 0 : _sqrt(x);
double _sqrt(double x) {
  var r = x;
  for (var i = 0; i < 30; i++) {
    r = 0.5 * (r + x / r);
  }
  return r;
}
```
(Replace the hand-rolled `sqrtD` with `dart:math`'s `sqrt` when implementing. It's only spelled out here so the snippet stays self-contained.) Export `mesh_convert.dart`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Khronos validation (dev-only, scratchpad).** In the scratchpad, `npm init -y && npm i gltf-validator@2`. Run a 10-line node script that calls `validateBytes` on the Jesse and treehouse `.glb` files written by the gamedata test, then print error and warning counts. Fix every **error**. Record warnings, such as unused data or the custom `_TOON_NORMAL` attribute, in the ledger.
- [ ] **Step 6: Gates and commit:** `git commit -m "Add S1 mesh → glb conversion with skins and materials"`

---

### Task 6: `mcsm convert` and S1 sweeps

**Files:**
- Create: `tools/mcsm/lib/src/convert_job.dart`, `tools/mcsm/lib/src/commands/convert_command.dart`
- Test: `tools/mcsm/test/convert_command_test.dart`
- Modify: `tools/mcsm/pubspec.yaml` (depend on `mcsm_convert`), `mcsm_tool.dart`

**Interfaces:**
- Produces:
  - `mcsm convert <install> --glob <g> --out DIR [--jobs N]`:
    - `.d3dtx` → `textures/<name>.png` + `textures/<name>.json`
    - `.d3dmesh` → `meshes/<name>.glb` (static, with texture URIs `../textures/<tex>.png`, sampler from the texture's own header)
    - `.skl` → `skeletons/<name>.json` (joints: name, parent, localPos, localQuat)
    - other extensions are skipped and counted
  - It is tolerant and fans out per archive in isolates. The summary line is `N converted, F failed, S skipped`; the exit code is 1 if anything failed.

- [ ] **Step 1: Failing test.** Use a fake install with:
  - one synthetic BC1 texture (4×4), built as a `T3Texture` MetaFile with the `testing.dart` writer pattern from 2a;
  - one synthetic static mesh referencing it;
  - one corrupt `.d3dtx`.

  `convert --glob '*'` must write the PNG, its JSON and the GLB, report `2 converted, 1 failed`, and exit 1.
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement** `convert_job.dart`, modelled on `meta_json_job.dart`. For each named winner, parse the MetaFile and dispatch on the extension:
  - textures: `TextureInfo` → `convertTexture` → write PNG + JSON;
  - meshes: `MeshS1` → `convertMeshS1`, with the texture binding resolved by parsing each referenced texture's header from the passed-in VFS name list. The binding is resolved lazily by name through `GameInstall.openArchive` over all archives in this job; for simplicity the main isolate passes a map of texture CRC → archive path;
  - skeletons: `SkeletonInfo` → JSON.

  Then `convert_command.dart`, modelled on `json_command.dart`.
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Real sweep.**
  - `mcsm convert s1 --glob '*.d3dtx' --out $MCSM_DATA/converted/s1` (all S1 textures) and the same for `*.d3dmesh` and `*.skl`. Record the counts and failures.
  - Look at 3 converted PNGs with the Read tool: a block texture, a character texture, and the treehouse lightmap.
  - Run the Khronos validator on 20 random GLBs.
- [ ] **Step 6:** Write `docs/reports/2026-10-10-sp2b-visual-sweep.md`. Update `docs/formats/visual.md` with anything new, plus memory. Commit: `git commit -m "Add mcsm convert; record S1 visual conversion sweep"`

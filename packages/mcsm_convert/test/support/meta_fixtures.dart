import 'dart:typed_data';

import 'package:telltale/telltale.dart';

final _reg = MetaTypeRegistry.s1;

/// Wraps a root object in an MSV5 file and parses it back.
MetaFile metaFileOf(MetaObject root, {Uint8List? async}) {
  final body = (MetaWriter(_reg)..write(root.type, root)).takeBytes();
  final a = async ?? Uint8List(0);
  final w = MetaWriter(_reg)
    ..bytes(Uint8List.fromList('5VSM'.codeUnits))
    ..u32(body.length)
    ..u32(0)
    ..u32(a.length)
    ..u32(1)
    ..u64(crc64OfName(root.type))
    ..u32(_reg.versionOf(root.type)!)
    ..bytes(body)
    ..bytes(a);
  return MetaFile.parse(MemoryByteSource(w.takeBytes(), name: root.type), _reg);
}

List<double> _v3() => [0.0, 0.0, 0.0];
List<double> _c() => [1.0, 1.0, 1.0, 1.0];
MetaObject _bbox() =>
    MetaObject('BoundingBox', fields: {'mMin': _v3(), 'mMax': _v3()});
MetaObject _sphere() =>
    MetaObject('Sphere', fields: {'mCenter': _v3(), 'mRadius': 1.0});
MetaObject _comp(int offset, int count, int type) => MetaObject(
  'T3VertexComponent',
  fields: {'mOffset': offset, 'mCount': count, 'mType': type},
);

MetaObject _triSet(
  int start,
  int count,
  int palette,
  int minV,
  int maxV, {
  int flags = 0,
  int alphaMode = 0,
}) => MetaObject(
  'D3DMesh::TriangleSet',
  fields: {
    'mFlags': flags,
    'mBonePaletteIndex': palette,
    'mLocalTransformPaletteIndex': -1,
    'mLocalTransformIndex': -1,
    'mMinVertIndex': minV,
    'mMaxVertIndex': maxV,
    'mStartIndex': start,
    'mNumPrimitives': count,
    'mBoundingBox': _bbox(),
    'mBoundingSphere': _sphere(),
    'mTxIndex': List.filled(14, -1),
    'mTriStrips': <Object?>[],
    'mNumTotalIndices': 3 * count,
    'mfBumpHeight': 0.0,
    'mfDetailBumpHeight': 0.0,
    'mSpecularPower': 0.0,
    'mSpecularColor': _c(),
    'mAmbientColor': _c(),
    'mToonOutlineColor': _c(),
    'mToonOutlineInvertColor': _c(),
    'mToonOutlineSize': 0.0,
    'mToonMaxZConstOutlineSize': 0.0,
    'mToonMinZConstOutlineSize': 0.0,
    'mGlowIntensity': 0.0,
    'mReceiveShadowIntensity': 0.0,
    'mAlphaMode': alphaMode,
    'mfReflectivity': 0.0,
    'mToonShades': 0,
    'mUVGenMode': 0,
    'mUVScreenSpaceScaling': 0.0,
    'mSpecularOnAlpha': 0.0,
    'mSubsurfaceScateringRadius': 0.0,
    'mDiffuseColor': _c(),
  },
);

/// Synthetic S1 mesh: buffer 0 = POSITION F32×3 (+ blend U8×4 when [blend] given),
/// buffer 1 = UV F32×2 (+ detail UV F32×2, + NORMAL F32×3, + TANGENT F32×4, + slot 12
/// F32×2, + the toon normal (slot 8) F32×3 when given). [setFlags] / [alphaModes] are
/// each set's `mFlags` / `mAlphaMode`.
MetaFile meshFile({
  required List<double> positions,
  required List<int> indices,
  required List<(int start, int count, int palette)> sets,
  List<List<int>> palettes = const [],
  List<int>? blend,
  List<List<int>>? blend4,
  List<List<double>>? weights,
  bool detailUv = false,
  List<double>? normals,
  List<double>? tangents,
  List<(int minV, int maxV)>? ranges,
  List<double>? slot12,
  List<double>? toonNormals,
  List<int>? setFlags,
  List<int>? alphaModes,
}) {
  final n = positions.length ~/ 3;
  final stride0 = blend == null && blend4 == null
      ? 12
      : (weights == null ? 16 : 24);
  final b0 = ByteData(n * stride0);
  for (var v = 0; v < n; v++) {
    for (var k = 0; k < 3; k++) {
      b0.setFloat32(v * stride0 + 4 * k, positions[v * 3 + k], Endian.little);
    }
    if (blend != null) b0.setUint8(v * stride0 + 12, blend[v]);
    if (blend4 != null) {
      for (var k = 0; k < 4; k++) {
        b0.setUint8(v * stride0 + 12 + k, blend4[v][k]);
      }
    }
    if (weights != null) {
      for (var k = 0; k < 4; k++) {
        b0.setInt16(
          v * stride0 + 16 + 2 * k,
          (weights[v][k] * 32767).round(),
          Endian.little,
        );
      }
    }
  }
  final idx = ByteData(indices.length * 2);
  for (var i = 0; i < indices.length; i++) {
    idx.setUint16(i * 2, indices[i], Endian.little);
  }
  final comps0 = [
    _comp(0, 3, 1),
    for (var s = 1; s < 13; s++)
      s == 4 && (blend != null || blend4 != null)
          ? _comp(12, 4, 8)
          : (s == 3 && weights != null ? _comp(16, 4, 4) : _comp(0, 0, 0)),
  ];
  final normalOffset = detailUv ? 16 : 8;
  final tangentOffset = normalOffset + (normals == null ? 0 : 12);
  final slot12Offset = tangentOffset + (tangents == null ? 0 : 16);
  final comps1 = [
    for (var s = 0; s < 13; s++)
      s == 1
          ? _comp(0, 2, 1)
          : (s == 10 && detailUv
                ? _comp(8, 2, 1)
                : (s == 2 && normals != null
                      ? _comp(normalOffset, 3, 1)
                      : (s == 7 && tangents != null
                            ? _comp(tangentOffset, 4, 1)
                            : (s == 12 && slot12 != null
                                  ? _comp(slot12Offset, 2, 1)
                                  : _comp(0, 0, 0))))),
  ];
  final toonOffset = slot12Offset + (slot12 == null ? 0 : 8);
  final stride1 = toonOffset + (toonNormals == null ? 0 : 12);
  if (toonNormals != null) comps1[8] = _comp(toonOffset, 3, 1);
  final b1 = ByteData(n * stride1);
  if (slot12 != null) {
    for (var v = 0; v < n; v++) {
      for (var k = 0; k < 2; k++) {
        b1.setFloat32(
          v * stride1 + slot12Offset + 4 * k,
          slot12[v * 2 + k],
          Endian.little,
        );
      }
    }
  }
  if (toonNormals != null) {
    for (var v = 0; v < n; v++) {
      for (var k = 0; k < 3; k++) {
        b1.setFloat32(
          v * stride1 + toonOffset + 4 * k,
          toonNormals[v * 3 + k],
          Endian.little,
        );
      }
    }
  }
  if (tangents != null) {
    for (var v = 0; v < n; v++) {
      for (var k = 0; k < 4; k++) {
        b1.setFloat32(
          v * stride1 + tangentOffset + 4 * k,
          tangents[v * 4 + k],
          Endian.little,
        );
      }
    }
  }
  if (normals != null) {
    for (var v = 0; v < n; v++) {
      for (var k = 0; k < 3; k++) {
        b1.setFloat32(
          v * stride1 + normalOffset + 4 * k,
          normals[v * 3 + k],
          Endian.little,
        );
      }
    }
  }
  return metaFileOf(
    MetaObject(
      'D3DMesh',
      fields: {
        'mName': 'synthetic',
        'mVersion': 18,
        'mFlags': 1,
        'mBoundingBox': _bbox(),
        'mBoundingSphere': _sphere(),
        'mTriangleSets': [
          for (final (i, (start, count, palette)) in sets.indexed)
            () {
              final used = indices.sublist(
                start.clamp(0, indices.length),
                (start + 3 * count).clamp(0, indices.length),
              );
              return _triSet(
                start,
                count,
                palette,
                ranges?[i].$1 ?? used.fold(0x7fffffff, (a, b) => a < b ? a : b),
                ranges?[i].$2 ?? used.fold(-1, (a, b) => a > b ? a : b),
                flags: setFlags?[i] ?? 0,
                alphaMode: alphaModes?[i] ?? 0,
              );
            }(),
        ],
        'mVertexAnimations': <Object?>[],
        'mBonePalettes': [
          for (final p in palettes)
            [
              for (final bone in p)
                MetaObject(
                  'D3DMesh::PaletteEntry',
                  fields: {
                    'mBoneName': MetaSymbol(bone),
                    'mBoundingBox': _bbox(),
                    'mBoundingSphere': _sphere(),
                    'mNumVerts': 0,
                  },
                ),
            ],
        ],
        'mSkinningData': <Object?>[],
        'mBoneData': <Object?>[],
        'mLocalTransformPalettes': <Object?>[],
        'mTriangleStripState': 1,
        'mAnimatedVertexCount': 0,
        'mTextures': [for (var i = 0; i < 14; i++) <Object?>[]],
        'mDiffuseScale': [1.0, 1.0],
        'mLightMapScale': [1.0, 1.0],
        'mShadowMapScale': [1.0, 1.0],
        'mDetailScale': [1.0, 1.0],
        'mScaledUVScale': [1.0, 1.0],
        'mToolAnimatedVertexEntries': <Object?>[],
        'mToolAnimatedVertexGroupEntries': MetaMap([]),
        'mToolProps': null,
      },
      extra: {
        'indexBuffer': MetaObject(
          'T3IndexBuffer',
          fields: {
            'mFormat': 101,
            'mNumIndicies': indices.length,
            'mFlags': 0,
            'mUsage': 0,
          },
        ),
        'indexData': idx.buffer.asUint8List(),
        'vertexBuffers': [
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': n,
                'mVertSize': stride0,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': comps0,
              },
            ),
            b0.buffer.asUint8List(),
          ),
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': n,
                'mVertSize': stride1,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': comps1,
              },
            ),
            b1.buffer.asUint8List(),
          ),
        ],
      },
    ),
  );
}

/// Synthetic skeleton: (name, parentIndex) per joint; identity rotation; by default each joint
/// 1 unit up its parent with unit translation scales.
MetaFile skeletonFile(
  List<(String, int)> joints, {
  List<List<double>>? localPos,
  List<List<double>>? animScale,
}) => metaFileOf(
  MetaObject(
    'Skeleton',
    fields: {
      'mEntries': [
        for (final (i, (name, parent)) in joints.indexed)
          MetaObject(
            'Skeleton::Entry',
            fields: {
              'mJointName': MetaSymbol(crc64OfName(name)),
              'mParentName': MetaSymbol(
                parent < 0 ? 0 : crc64OfName(joints[parent].$1),
              ),
              'mParentIndex': parent,
              'mMirrorBoneName': const MetaSymbol(0),
              'mMirrorBoneIndex': -1,
              'mLocalPos': [
                for (final c in localPos?[i] ?? const [0.0, 1.0, 0.0])
                  c.toDouble(),
              ],
              'mLocalQuat': [0.0, 0.0, 0.0, 1.0],
              'mRestXform': MetaObject(
                'Transform',
                fields: {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': _v3(),
                },
              ),
              // anim = global ⊙ local, as in every S1 skeleton.
              'mGlobalTranslationScale': [
                for (final c in animScale?[i] ?? const [1.0, 1.0, 1.0])
                  c.toDouble(),
              ],
              'mLocalTranslationScale': [1.0, 1.0, 1.0],
              'mAnimTranslationScale': [
                for (final c in animScale?[i] ?? const [1.0, 1.0, 1.0])
                  c.toDouble(),
              ],
              'mResourceGroupMembership': MetaMap([]),
              'mConstraints': MetaObject(
                'BoneContraints',
                fields: {
                  'mBoneType': 1,
                  'mHingeAxis': _v3(),
                  'mAxisRange': [
                    for (var i = 0; i < 3; i++)
                      MetaObject(
                        'TRange<float>',
                        fields: {'min': 0.0, 'max': 0.0},
                      ),
                  ],
                },
              ),
              'mFlags': 0,
            },
          ),
      ],
    },
  ),
);

/// First component of JOINTS_0 per vertex, read back from a GLB.
List<int> jointsOf(({Map<String, Object?> json, Uint8List bin}) glb) {
  final prim =
      ((((glb.json['meshes'] as List).first as Map)['primitives'] as List).first
          as Map);
  final acc =
      (glb.json['accessors'] as List)[(prim['attributes'] as Map)['JOINTS_0']
              as int]
          as Map;
  final view =
      (glb.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
  final bd = ByteData.sublistView(glb.bin, (view['byteOffset'] as int?) ?? 0);
  return [
    for (var v = 0; v < (acc['count'] as int); v++)
      bd.getUint16(v * 8, Endian.little),
  ];
}

/// Synthetic S1 texture with one mip-0 region holding [pixels].
MetaFile textureFile({
  required int width,
  required int height,
  required int format,
  required Uint8List pixels,
  List<Uint8List> mips = const [],
}) => metaFileOf(
  MetaObject(
    'T3Texture',
    fields: {
      'mVersion': 5,
      'mSamplerState': MetaObject(
        'T3SamplerStateBlock',
        fields: {'mData': 0x11},
      ),
      'mPlatform': MetaObject(
        'EnumPlatformType',
        fields: {'mVal': 2, 'Baseclass_EnumBase': null},
      ),
      'mName': 't.d3dtx',
      'mImportName': '',
      'mImportScale': 1.0,
      'mImportSpecularPower': 0.0,
      'mToolProps': null,
      'mNumMipLevels': 1 + mips.length,
      'mWidth': width,
      'mHeight': height,
      'mSurfaceFormat': format,
      'mTextureLayout': 0,
      'mSurfaceGamma': 0,
      'mResourceUsage': 0,
      'mType': 15,
      'mNormalMapFormat': 0,
      'mSpecularGlossExponent': 0.0,
      'mHDRLightmapScale': 1.0,
      'mToonGradientCutoff': 0.0,
      'mAlphaMode': 0,
      'mColorMode': 0,
      'mUVOffset': [0.0, 0.0],
      'mUVScale': [1.0, 1.0],
      'mToonRegions': <Object?>[],
    },
    extra: {
      'auxCount': 0,
      'totalDataSize': [pixels, ...mips].fold<int>(0, (n, p) => n + p.length),
      'regions': [
        [0, 0, 1, pixels.length, pixels.length ~/ height],
        for (var k = 0; k < mips.length; k++)
          [
            0,
            k + 1,
            1,
            mips[k].length,
            mips[k].length ~/ (height >> (k + 1) < 1 ? 1 : height >> (k + 1)),
          ],
      ],
    },
  ),
  async: Uint8List.fromList([...pixels, for (final m in mips) ...m]),
);

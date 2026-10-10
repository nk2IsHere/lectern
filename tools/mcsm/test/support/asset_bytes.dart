import 'dart:typed_data';

import 'package:telltale/telltale.dart';

final _reg = MetaTypeRegistry.s1;

/// MSV5 file bytes for [root] (+ optional async section).
Uint8List metaBytes(MetaObject root, {Uint8List? async}) {
  final body = (MetaWriter(_reg)..write(root.type, root)).takeBytes();
  final a = async ?? Uint8List(0);
  return (MetaWriter(_reg)
        ..bytes(Uint8List.fromList('5VSM'.codeUnits))
        ..u32(body.length)
        ..u32(0)
        ..u32(a.length)
        ..u32(1)
        ..u64(crc64OfName(root.type))
        ..u32(_reg.versionOf(root.type)!)
        ..bytes(body)
        ..bytes(a))
      .takeBytes();
}

/// A 4x4 BC1 texture (one solid red block).
Uint8List bc1TextureBytes(String name) {
  final block = Uint8List.fromList([0x00, 0xF8, 0x00, 0xF8, 0, 0, 0, 0]);
  return metaBytes(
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
        'mName': name,
        'mImportName': '',
        'mImportScale': 1.0,
        'mImportSpecularPower': 0.0,
        'mToolProps': null,
        'mNumMipLevels': 1,
        'mWidth': 4,
        'mHeight': 4,
        'mSurfaceFormat': 0x40,
        'mTextureLayout': 0,
        'mSurfaceGamma': 1,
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
        'totalDataSize': 8,
        'regions': [
          [0, 0, 1, 8, 8],
        ],
      },
    ),
    async: block,
  );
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

/// One triangle, slot-0 texture [texture] (file name), static.
Uint8List triangleMeshBytes(String texture, {int primitives = 1}) {
  final pos = ByteData(36);
  for (final (i, v) in [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0].indexed) {
    pos.setFloat32(i * 4, v, Endian.little);
  }
  final set = MetaObject(
    'D3DMesh::TriangleSet',
    fields: {
      'mFlags': 0,
      'mBonePaletteIndex': -1,
      'mLocalTransformPaletteIndex': -1,
      'mLocalTransformIndex': -1,
      'mMinVertIndex': 0,
      'mMaxVertIndex': 2,
      'mStartIndex': 0,
      'mNumPrimitives': primitives,
      'mBoundingBox': _bbox(),
      'mBoundingSphere': _sphere(),
      'mTxIndex': [0, ...List.filled(13, -1)],
      'mTriStrips': <Object?>[],
      'mNumTotalIndices': 3 * primitives,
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
      'mAlphaMode': 0,
      'mfReflectivity': 0.0,
      'mToonShades': 0,
      'mUVGenMode': 0,
      'mUVScreenSpaceScaling': 0.0,
      'mSpecularOnAlpha': 0.0,
      'mSubsurfaceScateringRadius': 0.0,
      'mDiffuseColor': _c(),
    },
  );
  final tex = MetaObject(
    'D3DMesh::Texture',
    fields: {
      'mName': MetaHandle(crc64OfName(texture)),
      'mFlags': 0,
      'mNameSymbol': MetaSymbol(crc64OfName(texture.replaceAll('.d3dtx', ''))),
      'mBoundingBox': _bbox(),
      'mBoundingSphere': _sphere(),
      'mMaxObjAreaPerUVArea': 0.0,
      'mAverageObjAreaPerUVArea': 0.0,
    },
  );
  return metaBytes(
    MetaObject(
      'D3DMesh',
      fields: {
        'mName': 'tri.d3dmesh',
        'mVersion': 18,
        'mFlags': 1,
        'mBoundingBox': _bbox(),
        'mBoundingSphere': _sphere(),
        'mTriangleSets': [set],
        'mVertexAnimations': <Object?>[],
        'mBonePalettes': <Object?>[],
        'mSkinningData': <Object?>[],
        'mBoneData': <Object?>[],
        'mLocalTransformPalettes': <Object?>[],
        'mTriangleStripState': 1,
        'mAnimatedVertexCount': 0,
        'mTextures': [
          [tex],
          for (var i = 1; i < 14; i++) <Object?>[],
        ],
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
          fields: {'mFormat': 101, 'mNumIndicies': 3, 'mFlags': 0, 'mUsage': 0},
        ),
        'indexData': Uint8List.fromList([0, 0, 1, 0, 2, 0]),
        'vertexBuffers': [
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': 3,
                'mVertSize': 12,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': [
                  _comp(0, 3, 1),
                  for (var s = 1; s < 13; s++) _comp(0, 0, 0),
                ],
              },
            ),
            pos.buffer.asUint8List(),
          ),
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': 3,
                'mVertSize': 8,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': [
                  for (var s = 0; s < 13; s++)
                    s == 1 ? _comp(0, 2, 1) : _comp(0, 0, 0),
                ],
              },
            ),
            Uint8List(24),
          ),
        ],
      },
    ),
  );
}

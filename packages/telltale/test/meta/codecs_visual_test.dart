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
MetaObject bbox() =>
    MetaObject('BoundingBox', fields: {'mMin': v3(), 'mMax': v3()});
MetaObject sphere() =>
    MetaObject('Sphere', fields: {'mCenter': v3(), 'mRadius': 1.0});
MetaObject comp(int offset, int count, int type) => MetaObject(
  'T3VertexComponent',
  fields: {'mOffset': offset, 'mCount': count, 'mType': type},
);

MetaObject mesh({
  required int flags,
  required Uint8List idx,
  required Uint8List v0,
}) => MetaObject(
  'D3DMesh',
  fields: {
    'mName': 'm',
    'mVersion': 18,
    'mFlags': flags,
    'mBoundingBox': bbox(),
    'mBoundingSphere': sphere(),
    'mTriangleSets': <Object?>[],
    'mVertexAnimations': <Object?>[],
    'mBonePalettes': <Object?>[],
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
        'mNumIndicies': idx.length ~/ 2,
        'mFlags': 0,
        'mUsage': 0,
      },
    ),
    'indexData': idx,
    'vertexBuffers': [
      (
        MetaObject(
          'T3VertexBuffer',
          fields: {
            'mNumVerts': v0.length ~/ 12,
            'mVertSize': 12,
            'mFlags': 0,
            'mUsage': 0,
            'mVertexComponents': [
              comp(0, 3, 1),
              for (var i = 1; i < 13; i++) comp(0, 0, 0),
            ],
          },
        ),
        v0,
      ),
      (
        MetaObject(
          'T3VertexBuffer',
          fields: {
            'mNumVerts': 0,
            'mVertSize': 0,
            'mFlags': 0,
            'mUsage': 0,
            'mVertexComponents': [for (var i = 0; i < 13; i++) comp(0, 0, 0)],
          },
        ),
        Uint8List(0),
      ),
    ],
  },
);

void main() {
  test('D3DMesh v18 tail: index data and two vertex buffers survive', () {
    final idx = Uint8List.fromList([0, 0, 1, 0, 2, 0]);
    final v0 = Uint8List(36);
    final back = rt('D3DMesh', mesh(flags: 1, idx: idx, v0: v0)) as MetaObject;
    expect(back.extra['indexData'], idx);
    expect((back.extra['vertexBuffers'] as List).length, 2);
  });

  test('an unknown D3DMesh version reads as UnsupportedVersionError', () {
    final m = mesh(flags: 0, idx: Uint8List(0), v0: Uint8List(12));
    m.fields['mVersion'] = 30;
    final bytes = (MetaWriter(reg)..write('D3DMesh', m)).takeBytes();
    expect(
      () => MetaReader(bytes, reg).read('D3DMesh'),
      throwsA(
        isA<UnsupportedVersionError>()
            .having((e) => e.version, 'version', 30)
            .having((e) => e.message, 'message', contains('unsupported')),
      ),
    );
  });

  test('D3DMesh without index flag stores no index bytes', () {
    final back =
        rt('D3DMesh', mesh(flags: 0, idx: Uint8List(0), v0: Uint8List(12)))
            as MetaObject;
    expect(back.extra['indexData'], isEmpty);
  });

  test('T3Texture v5 region header survives', () {
    final t = MetaObject(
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
    );
    final back = rt('T3Texture', t) as MetaObject;
    expect(back.extra['regions'], [
      [0, 0, 1, 8, 8],
    ]);
  });

  test('raw bytes render as a length in JSON', () {
    expect(metaToJson(Uint8List(5)), {r'$bytes': 5});
  });
}

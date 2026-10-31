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

MetaObject texture({
  required int w,
  required int h,
  required int format,
  required List<List<int>> regions,
}) => MetaObject(
  'T3Texture',
  fields: {
    'mVersion': 5,
    'mSamplerState': MetaObject('T3SamplerStateBlock', fields: {'mData': 0x11}),
    'mPlatform': MetaObject(
      'EnumPlatformType',
      fields: {'mVal': 2, 'Baseclass_EnumBase': null},
    ),
    'mName': 't.d3dtx',
    'mImportName': '',
    'mImportScale': 1.0,
    'mImportSpecularPower': 0.0,
    'mToolProps': null,
    'mNumMipLevels': regions.length,
    'mWidth': w,
    'mHeight': h,
    'mSurfaceFormat': format,
    'mTextureLayout': 0,
    'mSurfaceGamma': 1,
    'mResourceUsage': 0,
    'mType': 15,
    'mNormalMapFormat': 0,
    'mSpecularGlossExponent': 0.0,
    'mHDRLightmapScale': 1.6,
    'mToonGradientCutoff': 0.0,
    'mAlphaMode': 0,
    'mColorMode': 0,
    'mUVOffset': [0.0, 0.0],
    'mUVScale': [1.0, 1.0],
    'mToonRegions': <Object?>[],
  },
  extra: {
    'auxCount': 0,
    'totalDataSize': regions.fold<int>(0, (n, r) => n + r[3]),
    'regions': regions,
  },
);

void main() {
  test('halfToDouble', () {
    expect(halfToDouble(0x3c00), 1.0);
    expect(halfToDouble(0xc000), -2.0);
    expect(halfToDouble(0x3555), closeTo(0.33325, 1e-5));
    expect(halfToDouble(0x0001), closeTo(5.96e-8, 1e-9));
  });

  test(
    'TextureInfo picks mip 0 (stored smallest first) and decodes sampler bits',
    () {
      // 8x8 BC1: mip1 (4x4, 8 bytes) stored first, then mip0 (8x8, 32 bytes)
      final async = Uint8List.fromList([
        ...List.filled(8, 1),
        ...List.filled(32, 2),
      ]);
      final f = metaFileOf(
        texture(
          w: 8,
          h: 8,
          format: 0x40,
          regions: [
            [0, 1, 1, 8, 8],
            [0, 0, 1, 32, 16],
          ],
        ),
        async: async,
      );
      final t = TextureInfo.fromMeta(f);
      expect((t.width, t.height, t.format), (8, 8, 0x40));
      expect(t.topMip(), List.filled(32, 2));
      // The shipped chain: mip 1 is the 4×4 level stored first.
      expect(t.hasMip(1), isTrue);
      expect(t.hasMip(2), isFalse);
      expect(t.mipSize(1), (4, 4));
      expect(t.mip(1), List.filled(8, 1));
      expect(t.pointSampled, isTrue);
      expect((t.wrapU, t.wrapV), (1, 1));
      expect(t.hdrLightmapScale, closeTo(1.6, 1e-6));
    },
  );

  test('region size mismatch throws', () {
    final f = metaFileOf(
      texture(
        w: 8,
        h: 8,
        format: 0x40,
        regions: [
          [0, 0, 1, 16, 16],
        ],
      ),
      async: Uint8List(16),
    );
    expect(
      () => TextureInfo.fromMeta(f).topMip(),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('SkeletonInfo indexes joints by symbol', () {
    MetaObject entry(
      String name,
      String parent,
      int pi, [
      Map<String, double> groups = const {},
      int mirror = -1,
    ]) => MetaObject(
      'Skeleton::Entry',
      fields: {
        'mJointName': MetaSymbol(crc64OfName(name)),
        'mParentName': MetaSymbol(crc64OfName(parent)),
        'mParentIndex': pi,
        'mMirrorBoneName': const MetaSymbol(0),
        'mMirrorBoneIndex': mirror,
        'mLocalPos': [0.0, 1.0, 0.0],
        'mLocalQuat': [0.0, 0.0, 0.0, 1.0],
        'mRestXform': MetaObject(
          'Transform',
          fields: {
            'mRot': [0.0, 0.0, 0.0, 1.0],
            'mTrans': [0.0, 0.0, 0.0],
          },
        ),
        'mGlobalTranslationScale': [1.0, 1.0, 1.0],
        'mLocalTranslationScale': [1.0, 1.0, 1.0],
        'mAnimTranslationScale': [1.0, 1.0, 1.0],
        'mResourceGroupMembership': MetaMap([
          for (final MapEntry(:key, :value) in groups.entries) (key, value),
        ]),
        'mConstraints': MetaObject(
          'BoneContraints',
          fields: {
            'mBoneType': 1,
            'mHingeAxis': [0.0, 0.0, 0.0],
            'mAxisRange': [
              for (var i = 0; i < 3; i++)
                MetaObject('TRange<float>', fields: {'min': 0.0, 'max': 0.0}),
            ],
          },
        ),
        'mFlags': 0,
      },
    );
    final f = metaFileOf(
      MetaObject(
        'Skeleton',
        fields: {
          'mEntries': [
            entry('root', '', -1, const {}, 0),
            entry('head', 'root', 0, {'AG_Face': 1.0, 'AG_Neck': 0.5}),
          ],
        },
      ),
    );
    final s = SkeletonInfo.fromMeta(f);
    expect(s.joints, hasLength(2));
    expect(s.indexOf(crc64OfName('HEAD')), 1);
    expect(s.joints[1].localPos, [0.0, 1.0, 0.0]);
    expect(s.joints[0].resourceGroups, isEmpty);
    expect(s.joints[1].resourceGroups, {'AG_Face': 1.0, 'AG_Neck': 0.5});
    expect(s.joints[0].mirrorBoneIndex, 0);
    expect(s.joints[1].mirrorBoneIndex, -1);
  });
}

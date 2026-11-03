import 'dart:convert';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s2;

MetaSymbol sym(int c) => MetaSymbol(c);

MetaObject compiled(int passes, Uint8List preShader) => MetaObject(
  'T3MaterialCompiledData',
  fields: {
    'mParameters': [
      MetaObject(
        'T3MaterialParameter',
        fields: {
          'mName': sym(0x1234),
          'mPropertyType': 3,
          'mValueType': 2,
          'mFlags': 0,
          'mScalarOffset': 4,
          'mPreShaderScalarOffset': -1,
          'mNestedMaterialIndex': -1,
        },
      ),
    ],
    'mTextures': <Object?>[],
    'mTransforms': <Object?>[],
    'mNestedMaterials': <Object?>[],
    'mPreShaders': <Object?>[],
    'mStaticParameters': <Object?>[],
    'mTextureParams': <Object?>[],
    'mPasses': [
      for (var i = 0; i < passes; i++)
        MetaObject(
          'T3MaterialPassData',
          fields: {
            'mPassType': i,
            'mBlendMode': 0,
            'mMaterialCrc': MetaU64(0xfedcba9876543210),
          },
        ),
    ],
    'mMaterialBlendModes': [1],
    'mMaterialPasses': [0x1827],
    'mMaterialChannels': [5, 0],
    'mShaderInputs': [0x41, 2],
    'mOptionalPropertyTypes': [0],
    'mPreShaderBuffer': MetaObject(
      'BinaryBuffer',
      fields: {'mDataSize': preShader.length},
      extra: {'data': preShader},
    ),
    'mFlags': 5,
    'mParameterBufferScalarSize[0]': 7,
    'mParameterBufferScalarSize[1]': 7,
    'mPreShaderParameterBufferScalarSize': 4,
  },
);

MetaObject material() => MetaObject(
  'T3MaterialData',
  fields: {
    'mMaterialName': sym(0x7a837aec36cbd7f3),
    'mRuntimePropertiesName': sym(0x1af154d9c83b5b04),
    'mLegacyRenderTextureProperty': sym(0),
    'mLegacyBlendModeRuntimeProperty': sym(0),
    'mRuntimeProperties': [
      MetaObject(
        'T3MaterialRuntimeProperty',
        fields: {'mName': sym(1), 'mRuntimeName': sym(2)},
      ),
    ],
    'mFlags': 5,
    'mVersion': 2,
  },
  extra: {
    'compiled': [
      (0, compiled(3, Uint8List.fromList([1, 2, 3, 4]))),
      (1, compiled(2, Uint8List(0))),
    ],
  },
);

void main() {
  test('BitSetBase<N> is N u32 words inside its member block', () {
    final req = MetaObject(
      'T3MaterialRequirements',
      fields: {
        'mPasses': [0x11],
        'mChannels': [0x22, 0x33],
        'mInputs': [0x44, 0x55],
      },
    );
    final bytes = (MetaWriter(reg)..writeClass(req)).takeBytes();
    expect(bytes.length, 8 + 12 + 12);
    expect(ByteData.sublistView(bytes).getUint32(0, Endian.little), 8);
    final back = MetaReader(bytes, reg).readClass('T3MaterialRequirements');
    expect(back['mChannels'], [0x22, 0x33]);
  });

  test('T3MaterialData carries its compiled slots after its members', () {
    final bytes = encodeMaterial(material(), reg);
    final (m, end) = decodeMaterial(bytes, reg);
    expect(end, bytes.length);
    final slots = (m.extra['compiled'] as List).cast<(int, MetaObject)>();
    expect(slots.map((s) => s.$1), [0, 1]);
    final buf = slots.first.$2['mPreShaderBuffer'] as MetaObject;
    expect(buf.extra['data'], [1, 2, 3, 4]);
    expect(encodeMaterial(m, reg), bytes);
  });

  test('the JSON mirror rebuilds the exact bytes', () {
    final bytes = encodeMaterial(material(), reg);
    final (m, _) = decodeMaterial(bytes, reg);
    final json = jsonDecode(jsonEncode(materialToJson(m))) as Map;
    expect(json['format'], materialMirrorFormat);
    final again = materialFromJson(json.cast());
    expect(encodeMaterial(again, reg), bytes);
  });

  test('the mirror keeps NaN payloads and raw strings', () {
    final o = MetaObject(
      'T3MaterialData',
      fields: {
        'mMaterialName': sym(1),
        'odd': const MetaF32Bits(0x7fa00001),
        'raw': MetaRawString(Uint8List.fromList([0xff, 0x41])),
      },
    );
    final back = materialFromJson(
      (jsonDecode(jsonEncode(materialToJson(o))) as Map).cast(),
    );
    expect((back['odd'] as MetaF32Bits).bits, 0x7fa00001);
    expect((back['raw'] as MetaRawString).bytes, [0xff, 0x41]);
  });
}

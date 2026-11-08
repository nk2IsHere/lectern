import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

Map<String, Object?> entry(String resource, String texture, int inputs) => {
  'resource': resource,
  'key': '__T3MaterialData__',
  'material': {
    'format': 'mcsm.material/1',
    'material': {
      'mMaterialName': {r'$sym': '00000000000000aa'},
      'mRuntimeProperties': const [],
      'mFlags': 5,
      r'$extra': {
        'compiled': [
          {
            'slot': 0,
            'data': {
              'mParameters': [
                {
                  'mName': {r'$sym': '0000000000000001'},
                  'mPropertyType': -1,
                  'mValueType': 2,
                  'mFlags': 0,
                  'mScalarOffset': 4,
                  'mPreShaderScalarOffset': -1,
                },
              ],
              'mTextures': [
                {
                  'mName': {r'$sym': '0000000000000002'},
                  'mTextureName': {r'$sym': texture, 'name': '$texture.d3dtx'},
                  'mTextureIndex': 3,
                  'mPropertyType': -1,
                  'mTextureTypes': [16],
                },
              ],
              'mTransforms': const [],
              'mPreShaders': const [],
              'mPreShaderBuffer': {'mDataSize': 0},
              'mPasses': [
                {
                  'mPassType': 0,
                  'mBlendMode': 0,
                  'mMaterialCrc': {r'$u64': '6254f51fdbda0d47'},
                },
              ],
              'mMaterialChannels': [0, 0],
              'mShaderInputs': [inputs, 0],
              'mFlags': 0,
              'mParameterBufferScalarSize[0]': 0,
              'mParameterBufferScalarSize[1]': 8,
              'mPreShaderParameterBufferScalarSize': 0,
            },
          },
        ],
      },
    },
  },
};

Uint8List glb(Map<String, Object?> json, List<int> binary) {
  var text = utf8.encode(jsonEncode(json));
  text = Uint8List.fromList([...text, ...List.filled(-text.length & 3, 0x20)]);
  final out = Uint8List(20 + text.length + 8 + binary.length);
  final d = ByteData.sublistView(out);
  d.setUint32(0, 0x46546c67, Endian.little);
  d.setUint32(4, 2, Endian.little);
  d.setUint32(8, out.length, Endian.little);
  d.setUint32(12, text.length, Endian.little);
  d.setUint32(16, 0x4e4f534a, Endian.little);
  out.setRange(20, 20 + text.length, text);
  d.setUint32(20 + text.length, binary.length, Endian.little);
  d.setUint32(24 + text.length, 0x004e4942, Endian.little);
  out.setRange(28 + text.length, out.length, binary);
  return out;
}

Map<String, Object?> meshMaterial(String handle) => {
  'name': 'm',
  'extras': {
    'telltale': {
      'mhMaterial': {r'$handle': handle},
    },
  },
};

void main() {
  test('a record names what the renderer reads', () {
    final r = s2MaterialRecord(entry('a', 'x', 1));
    expect(r['name'], '00000000000000aa');
    final slot = (r['slots'] as Map)['0'] as Map;
    expect((slot['parameters'] as List).single, {
      'key': '0000000000000001',
      'property': -1,
      'value': 2,
      'flags': 0,
      'row': 4,
      'input': -1,
    });
    expect((slot['textures'] as List).single['file'], 'x.d3dtx');
    expect((slot['passes'] as List).single['crc'], '6254f51fdbda0d47');
    expect(slot['rows'], [0, 8]);
    expect(jsonEncode(r), isNot(contains(r'$type')));
    final m = S2Material.fromRecord(r);
    expect(m.slots[0]!.parameters.single.scalarOffset, 4);
    expect(m.slots[0]!.textures.single.index, 3);
  });

  test('a glb takes materials by handle and keeps its binary', () {
    final source = glb(
      {
        'materials': [meshMaterial('a'), meshMaterial('b')],
      },
      [1, 2, 3, 4],
    );
    final out = withS2Materials(source, [
      {'resource': 'b', 'mark': 1},
    ])!;
    final json = readGlbJson(out);
    final m = (json['materials'] as List).cast<Map>();
    expect(m[0]['extensions'], isNull);
    expect((m[1]['extensions'] as Map)[s2MaterialExtension], {
      'resource': 'b',
      'mark': 1,
    });
    expect(json['extensionsUsed'], [s2MaterialExtension]);
    expect(out.sublist(out.length - 4), [1, 2, 3, 4]);
    expect(ByteData.sublistView(out).getUint32(8, Endian.little), out.length);
    expect(ByteData.sublistView(out).getUint32(12, Endian.little) % 4, 0);
  });

  test('a material no mesh entry takes leaves the glb alone', () {
    final source = glb({
      'materials': [meshMaterial('a')],
    }, const []);
    expect(
      withS2Materials(source, [
        {'resource': 'z'},
      ]),
      isNull,
    );
  });

  test('a slice reads records back from glbs and materials-only files', () {
    final dir = Directory.systemTemp.createTempSync('materials');
    addTearDown(() => dir.deleteSync(recursive: true));
    final mesh = s2MaterialRecord(entry('a', 'x', 1));
    final prop = s2MaterialRecord(entry('b', 'y', 2));
    Directory('${dir.path}/meshes').createSync();
    Directory('${dir.path}/materials').createSync();
    File('${dir.path}/meshes/m.glb').writeAsBytesSync(
      withS2Materials(
        glb({
          'materials': [meshMaterial('a')],
        }, const []),
        [mesh],
      )!,
    );
    File('${dir.path}/materials/p.prop.gltf').writeAsStringSync(
      jsonEncode({
        'materials': [
          {
            'extensions': {s2MaterialExtension: prop},
          },
        ],
      }),
    );
    final read = S2SliceMaterials(dir.path);
    expect(read.files().toSet(), {'m.d3dmesh', 'p.prop'});
    expect(jsonEncode(read.of('m.d3dmesh').single), jsonEncode(mesh));
    expect(jsonEncode(read.of('p.prop').single), jsonEncode(prop));
    expect(read.of('none.d3dmesh'), isEmpty);
  });
}

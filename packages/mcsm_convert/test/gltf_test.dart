import 'dart:convert';
import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

void main() {
  GltfBuilder triangle({List<int> idx = const [0, 1, 2]}) {
    final b = GltfBuilder();
    final pos = b.addFloatAccessor(
      Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
      'VEC3',
      minMax: true,
    );
    final ind = b.addIndexAccessor(Uint16List.fromList(idx));
    final mesh = b.addMesh('tri', [
      {
        'attributes': {'POSITION': pos},
        'indices': ind,
      },
    ]);
    b.setScene([
      b.addNode({'mesh': mesh}),
    ]);
    return b;
  }

  test(
    'GLB: header, JSON chunk (space-padded), BIN chunk (zero-padded), 4-byte alignment',
    () {
      final glb = triangle().toGlb();
      final bd = ByteData.sublistView(glb);
      expect(bd.getUint32(0, Endian.little), 0x46546C67); // 'glTF'
      expect(bd.getUint32(4, Endian.little), 2);
      expect(bd.getUint32(8, Endian.little), glb.length);
      expect(bd.getUint32(16, Endian.little), 0x4E4F534A); // 'JSON'
      final jsonLen = bd.getUint32(12, Endian.little);
      expect(jsonLen % 4, 0);
      expect(
        bd.getUint32(20 + jsonLen + 4, Endian.little),
        0x004E4942,
      ); // 'BIN\0'
      final parsed = readGlb(glb);
      expect((parsed.json['asset'] as Map)['version'], '2.0');
      expect(validateGltf(parsed.json, parsed.bin), isEmpty);
    },
  );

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
    expect(
      validateGltf(json, readGlb(b.toGlb()).bin),
      contains(contains('exceeds bufferView')),
    );
  });

  test('mat4: compose then invert gives identity', () {
    final m = mat4Compose(
      [1, 2, 3],
      [0, 0.7071067811865476, 0, 0.7071067811865476],
    );
    final i = mat4Mul(m, mat4InvertAffine(m));
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        expect(i[c * 4 + r], closeTo(r == c ? 1 : 0, 1e-9));
      }
    }
  });

  test('validator flags empty arrays (glTF forbids empty entities)', () {
    final b = triangle();
    final json = jsonDecode(jsonEncode(b.json)) as Map<String, Object?>;
    ((json['nodes'] as List).first as Map)['children'] = <int>[];
    expect(
      validateGltf(json, readGlb(b.toGlb()).bin),
      contains(contains('empty')),
    );
  });

  test('validator flags a gap in TEXCOORD_n numbering', () {
    final b = GltfBuilder();
    final pos = b.addFloatAccessor(Float32List(9), 'VEC3', minMax: true);
    final uv = b.addFloatAccessor(Float32List(6), 'VEC2');
    b.setScene([
      b.addNode({
        'mesh': b.addMesh('m', [
          {
            'attributes': {'POSITION': pos, 'TEXCOORD_1': uv},
          },
        ]),
      }),
    ]);
    final p = readGlb(b.toGlb());
    expect(
      validateGltf(p.json, p.bin),
      contains(contains('TEXCOORD_1 without TEXCOORD_0')),
    );
  });

  test('validator flags non-unit NORMAL vectors', () {
    final b = GltfBuilder();
    final pos = b.addFloatAccessor(Float32List(9), 'VEC3', minMax: true);
    final nrm = b.addFloatAccessor(
      Float32List.fromList([0, 0, 1, 0, 0, 0, 0, 0, 1]),
      'VEC3',
    );
    b.setScene([
      b.addNode({
        'mesh': b.addMesh('m', [
          {
            'attributes': {'POSITION': pos, 'NORMAL': nrm},
          },
        ]),
      }),
    ]);
    final p = readGlb(b.toGlb());
    expect(
      validateGltf(p.json, p.bin),
      contains(contains('NORMAL 1 not unit length')),
    );
  });
}

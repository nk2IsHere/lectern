import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final reg = MetaTypeRegistry.s1;

  Uint8List file(MetaObject root, {List<int> debug = const [], int? version}) {
    final body = (MetaWriter(reg)..write(root.type, root)).takeBytes();
    final b = BytesBuilder()..add('5VSM'.codeUnits);
    void u32(int v) =>
        b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
    void u64(int v) =>
        b.add(Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little));
    u32(body.length);
    u32(debug.length);
    u32(0);
    u32(1);
    u64(crc64OfName(root.type));
    u32(version ?? reg.versionOf(root.type)!);
    b
      ..add(body)
      ..add(debug);
    return b.toBytes();
  }

  final wbox = MetaObject(
    'WalkBoxes',
    fields: {
      'mName': 'a.wbox',
      'mTris': <Object?>[],
      'mVerts': <Object?>[],
      'mNormals': <Object?>[],
      'mQuads': <Object?>[],
    },
  );

  test('parse → toBytes is byte-identical, debug section kept', () {
    final bytes = file(wbox, debug: [1, 2, 3]);
    final f = MetaFile.parse(MemoryByteSource(bytes, name: 'a.wbox'), reg);
    expect(f.rootType, 'WalkBoxes');
    expect((f.root as MetaObject)['mName'], 'a.wbox');
    expect(f.toBytes(), bytes);
  });

  test('version mismatch is rejected', () {
    expect(
      () => MetaFile.parse(MemoryByteSource(file(wbox, version: 0x1234)), reg),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'message',
          contains('version mismatch'),
        ),
      ),
    );
  });

  test('trailing bytes in the default section are an error', () {
    final bytes = file(wbox);
    final def = ByteData.sublistView(bytes).getUint32(4, Endian.little);
    final longer = BytesBuilder()
      ..add(bytes.sublist(0, 4))
      ..add(
        Uint8List(4)..buffer.asByteData().setUint32(0, def + 1, Endian.little),
      )
      ..add(bytes.sublist(8))
      ..addByte(0);
    expect(
      () => MetaFile.parse(MemoryByteSource(longer.toBytes()), reg),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'message',
          contains('trailing'),
        ),
      ),
    );
  });
}

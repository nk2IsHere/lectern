import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

Uint8List meta(
  String magic,
  List<(int, int)> classes,
  int def,
  int dbg,
  int asy,
) {
  final b = BytesBuilder()..add(magic.split('').reversed.join().codeUnits);
  void u32(int v) =>
      b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u64(int v) =>
      b.add(Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little));
  u32(def);
  u32(dbg);
  u32(asy);
  u32(classes.length);
  for (final (t, v) in classes) {
    u64(t);
    u32(v);
  }
  b.add(Uint8List(def + dbg + asy));
  return b.toBytes();
}

void main() {
  test('parses MSV5 class table and sections', () {
    final h = parseMetaHeader(
      MemoryByteSource(
        meta('MSV5', [(crc64OfName('D3DMesh'), 0x1234)], 10, 2, 5),
      ),
    );
    expect(h.version, 'MSV5');
    expect(h.classes.single.typeCrc, crc64OfName('D3DMesh'));
    expect(h.classes.single.versionCrc, 0x1234);
    expect((h.defaultSize, h.debugSize, h.asyncSize), (10, 2, 5));
    expect(h.headerSize, 32);
  });
  test('MSV6 has the same layout', () {
    expect(
      parseMetaHeader(MemoryByteSource(meta('MSV6', [], 0, 0, 0))).version,
      'MSV6',
    );
  });
  test('sizes not summing to file length is a format error', () {
    final bytes = meta('MSV5', [], 10, 0, 0);
    expect(
      () => parseMetaHeader(
        MemoryByteSource(Uint8List.sublistView(bytes, 0, bytes.length - 1)),
      ),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
  test('other versions are a format error', () {
    expect(
      () => parseMetaHeader(MemoryByteSource(meta('MBIN', [], 0, 0, 0))),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
}

// Prints each T3MaterialData's compiled slot indices in one meta file.
import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';

void main(List<String> a) {
  final b = File(a[0]).readAsBytesSync();
  final h = parseMetaHeader(MemoryByteSource(b, name: a[0]));
  final def = Uint8List.sublistView(
    b,
    h.headerSize,
    h.headerSize + h.defaultSize,
  );
  final bd = ByteData.sublistView(def);
  final crc = crc64OfName('T3MaterialData');
  for (var i = 0; i + 12 <= def.length; i++) {
    if (bd.getUint64(i, Endian.little) != crc) continue;
    final (m, end) = decodeMaterial(def, MetaTypeRegistry.s2, offset: i + 20);
    final c = (m.extra['compiled'] as List).cast<(int, MetaObject)>();
    print(
      '@${i + 20}..$end slots ${c.map((e) => e.$1).toList()} passes ${c.map((e) => [for (final p in (e.$2['mPasses'] as List).cast<MetaObject>()) p['mPassType']]).toList()} params ${c.map((e) => (e.$2['mParameters'] as List).length).toList()} sizes ${c.map((e) => [e.$2['mParameterBufferScalarSize[0]'], e.$2['mParameterBufferScalarSize[1]'], e.$2['mPreShaderParameterBufferScalarSize']]).toList()}',
    );
  }
}

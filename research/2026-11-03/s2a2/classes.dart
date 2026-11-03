// Prints the class table (type, typeCrc, versionCrc) of MetaStream files.
import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> a) {
  for (final p in a) {
    final b = File(p).readAsBytesSync();
    final h = parseMetaHeader(MemoryByteSource(b, name: p));
    print('$p header=${h.headerSize} default=${h.defaultSize}');
    for (final c in h.classes) {
      print(
        '  ${MetaTypeRegistry.s2.typeNameOf(c.typeCrc)} ${hex64(c.typeCrc)} ${c.versionCrc.toRadixString(16)}',
      );
    }
  }
}

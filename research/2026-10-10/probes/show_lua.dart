import 'dart:convert';
import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  for (final name in args.skip(1)) {
    final p = inst.resdescPaths().firstWhere((p) => p.endsWith(name));
    final d = decodeLua(File(p).readAsBytesSync(), inst.cipher, source: p);
    print('== $name (${d.form})');
    print(utf8.decode(d.bytes, allowMalformed: true));
  }
}

import 'dart:io';
import 'package:telltale/telltale.dart';
void main(List<String> a) {
  final install = GameInstall.open(a[0]);
  for (final p in install.resdescPaths()) {
    if (!p.contains(a[1])) continue;
    final raw = install.readFile(p);
    stdout.writeln('== $p');
    stdout.writeln(String.fromCharCodes(decodeLua(raw, install.cipher).bytes));
  }
}

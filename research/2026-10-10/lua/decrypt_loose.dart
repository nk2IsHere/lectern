// Decrypt loose Archives/*.lua descriptor files using the repo's telltale package (read-only use).
// usage: dart run --packages=<repo>/.dart_tool/package_config.json decrypt_loose.dart s1|s2 <inDir> <outDir>
import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final profile = args[0] == 's1' ? GameProfile.s1 : GameProfile.s2;
  final inDir = Directory(args[1]);
  final outDir = args[2];
  var n = 0;
  for (final e in inDir.listSync()) {
    if (e is! File || !e.path.endsWith('.lua')) continue;
    final name = e.uri.pathSegments.last;
    final d = decodeLua(e.readAsBytesSync(), profile.newCipher(), source: name);
    File('$outDir/$name').writeAsBytesSync(d.bytes);
    print('$name\t${d.form.name}\t${d.encryption.name}\t${d.bytes.length}');
    n++;
  }
  stderr.writeln('decoded $n');
}

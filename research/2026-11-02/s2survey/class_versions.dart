// S2 survey probe: every (class, versionCrc) pair in the class tables of an
// install's winning meta files, with the type name where the registry knows
// its CRC64, as JSON: {"Type": {"versionHex": count}}.
// dart --packages=<pc_s2.json> class_versions.dart <install> <out.json>
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:telltale/src/meta/types/generated/s2_types.g.dart';
import 'package:telltale/src/meta/types/extra_type_names.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final reg = MetaTypeRegistry(
    versions: s2TypeVersions,
    members: s2TypeMembers,
    typeNames: [...s2TypeNames, ...extraTypeNames],
  );
  final vfs = GameVfs.mount(inst, tolerant: true);
  final out = <String, Map<String, int>>{};
  var n = 0;
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    final src = c.open();
    if (src.length < 20) continue;
    final m = src.read(0, 4);
    if (!(m[0] == 0x36 && m[1] == 0x56 && m[2] == 0x53 && m[3] == 0x4d) &&
        !(m[0] == 0x35 && m[1] == 0x56 && m[2] == 0x53 && m[3] == 0x4d)) {
      continue;
    }
    try {
      final h = parseMetaHeader(src);
      n++;
      for (final k in h.classes) {
        final name = reg.typeNameOf(k.typeCrc) ??
            '?${k.typeCrc.toRadixString(16)}';
        final v = out[name] ??= {};
        final key = k.versionCrc.toRadixString(16).padLeft(8, '0');
        v[key] = (v[key] ?? 0) + 1;
      }
    } catch (_) {}
  }
  vfs.close();
  File(args[1]).writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(out));
  print('meta files $n, classes ${out.length}, '
      'unnamed ${out.keys.where((k) => k.startsWith('?')).length}');
}

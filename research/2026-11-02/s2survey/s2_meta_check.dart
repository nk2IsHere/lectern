// S2 survey probe: parse + byte-exact round trip of S2 meta files with an S2
// type registry generated from TTK's minecraft-story-mode-season-2-2017.vdb
// (telltale's gen_meta_types.dart run with prefix s2 in a scratch copy of the
// package; see README.md). Reports per extension: files, parsed, exact, and
// the most common first failures.
// dart --packages=<pc_s2.json> s2_meta_check.dart <install> <ext,ext,...> [max per ext] [--out=<dir>]
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:telltale/src/meta/types/generated/s2_types.g.dart';
import 'package:telltale/src/meta/types/extra_type_names.dart';

void main(List<String> args) {
  final out = args
      .firstWhere((a) => a.startsWith('--out='), orElse: () => '')
      .replaceFirst('--out=', '');
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final inst = GameInstall.open(pos[0]);
  final exts = pos[1].split(',');
  final max = pos.length > 2 ? int.parse(pos[2]) : 1 << 30;
  final reg = MetaTypeRegistry(
    versions: s2TypeVersions,
    members: s2TypeMembers,
    typeNames: [...s2TypeNames, ...extraTypeNames],
  );
  final vfs = GameVfs.mount(inst, tolerant: true);
  final byExt = <String, List<FileCopy>>{};
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    final ext = c.name.contains('.')
        ? c.name.substring(c.name.lastIndexOf('.') + 1).toLowerCase()
        : '';
    if (exts.contains(ext)) (byExt[ext] ??= []).add(c);
  }
  for (final ext in exts) {
    final list = (byExt[ext] ?? [])..sort((a, b) => a.name.compareTo(b.name));
    // Spread the sample over the list.
    final step = list.length <= max ? 1 : list.length / max;
    final pick = [
      for (var i = 0.0; i < list.length && (i / step) < max; i += step)
        list[i.floor()],
    ];
    var parsed = 0, exact = 0;
    final fails = <String, List<String>>{};
    for (final c in pick) {
      try {
        final src = c.open();
        final f = MetaFile.parse(src, reg);
        parsed++;
        final a = f.toBytes(), b = src.read(0, src.length);
        var same = a.length == b.length;
        for (var i = 0; same && i < a.length; i++) {
          same = a[i] == b[i];
        }
        if (same) {
          exact++;
        } else {
          (fails['round-trip differs'] ??= []).add(c.name);
        }
        if (out.isNotEmpty) {
          File('$out/$ext/${c.name}.json')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(
                const JsonEncoder.withIndent(' ').convert(metaFileToJson(f)));
        }
      } catch (e) {
        final m = Platform.environment['RAW'] != null ? '$e' : '$e'
            .replaceAll(RegExp(r'0x[0-9a-f]+|\b\d+\b'), '#')
            .split('\n')
            .first;
        (fails[m.length > 160 ? m.substring(0, 160) : m] ??= []).add(c.name);
      }
    }
    print('$ext: total ${list.length} sampled ${pick.length} parsed $parsed '
        'exact $exact');
    final top = fails.entries.toList()
      ..sort((a, b) => b.value.length - a.value.length);
    for (final e in top.take(4)) {
      print('   ${e.value.length}× ${e.key}  (e.g. ${e.value.first})');
    }
  }
  vfs.close();
}

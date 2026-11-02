// S2 survey probe: a rough reference closure of S2 scenes. Mounts the
// constant sets plus the given bootable sets, then walks from the roots: every
// 8-byte value in a file (at any offset) that equals the CRC-64 of a mounted
// file name counts as a reference (Handles and Symbols are such CRCs in MSV6),
// and so does every NUL/quote-delimited string that is a mounted file name
// (Lua scripts, prop strings). Lua scripts are not followed (their references
// are by string and mostly dynamic). Prints counts and MB per extension.
// dart --packages=<pc_s2.json> closure_estimate.dart <install> <set,set,...> <root,root,...> [--list=<out.txt>]
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final want = args[1].split(',').toSet();
  final probe = GameVfs.mount(inst, tolerant: true);
  final sets = <String>{};
  for (final s in probe.sets) {
    if (s.enableMode.name == 'constant' || want.contains(s.setName)) {
      sets.add(s.setName);
    }
  }
  probe.close();
  stderr.writeln('enabled sets (${sets.length}): ${sets.toList()..sort()}');
  final vfs = GameVfs.mount(inst,
      tolerant: true, enabledSets: sets, includeUnregistered: false);
  final byCrc = <int, FileCopy>{};
  final byName = <String, FileCopy>{};
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    byCrc[c.entry.nameCrc] = c;
    byName[c.name.toLowerCase()] = c;
  }
  final seen = <String>{};
  final queue = <FileCopy>[];
  final roots = args[2].toLowerCase().split(',').toSet();
  // Other scenes and dialogs are reached by name at run time (SceneAdd,
  // Dialog_Run): kept as leaves unless they are roots.
  const stopExt = {'scene', 'dlog'};
  for (final r in args[2].split(',')) {
    final c = byName[r.toLowerCase()];
    if (c == null) {
      stderr.writeln('root $r not mounted');
      continue;
    }
    queue.add(c);
  }
  while (queue.isNotEmpty) {
    final c = queue.removeLast();
    if (!seen.add(c.name)) continue;
    final isRoot = roots.contains(c.name.toLowerCase());
    final ext = c.name.substring(c.name.lastIndexOf('.') + 1).toLowerCase();
    // Textures, audio and Lua are leaves.
    if (const {'d3dtx', 'wav', 'bank', 'lua', 'ogg'}.contains(ext)) continue;
    if (stopExt.contains(ext) && !isRoot) continue;
    final b = c.open().read(0, c.open().length);
    final bd = ByteData.sublistView(b);
    for (var i = 0; i + 8 <= b.length; i++) {
      final v = bd.getUint64(i, Endian.little);
      final t = byCrc[v];
      if (t != null && !seen.contains(t.name)) queue.add(t);
    }
    var start = 0;
    for (var i = 0; i < b.length; i++) {
      final ch = b[i];
      if (ch < 0x20 || ch > 0x7e) {
        if (i - start >= 5) {
          final s = String.fromCharCodes(b, start, i).toLowerCase();
          final t = byName[s];
          if (t != null && !seen.contains(t.name)) queue.add(t);
        }
        start = i + 1;
      }
    }
  }
  final count = <String, int>{}, bytes = <String, int>{};
  for (final n in seen) {
    final c = byName[n.toLowerCase()]!;
    final ext = n.substring(n.lastIndexOf('.') + 1).toLowerCase();
    count[ext] = (count[ext] ?? 0) + 1;
    bytes[ext] = (bytes[ext] ?? 0) + c.entry.size;
  }
  final total = bytes.values.fold(0, (a, b) => a + b);
  print('closure: ${seen.length} files, ${(total / 1e6).toStringAsFixed(0)} MB');
  final exts = count.keys.toList()..sort((a, b) => bytes[b]! - bytes[a]!);
  for (final e in exts) {
    print('  $e ${count[e]} ${(bytes[e]! / 1e6).toStringAsFixed(1)} MB');
  }
  final list = args.firstWhere((a) => a.startsWith('--list='),
      orElse: () => '');
  if (list.isNotEmpty) {
    File(list.substring(7)).writeAsStringSync((seen.toList()..sort()).join('\n'));
  }
  vfs.close();
}

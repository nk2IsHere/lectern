// Compares the views of two overlays of game folders path by path, byte for
// byte, without the mods on top (usage: dart run tool/view_same.dart <a> <b>).
// Prints the paths that differ or that one view lacks, at most 20 of each,
// and exits 0 when the two views read the same bytes at every path.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_files.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('usage: dart run tool/view_same.dart <overlay> <overlay>');
    exit(2);
  }
  SliceOverlays.pointers = false;
  final views = [
    for (final o in args)
      {
        for (final p in slicePaths(o))
          if (p.isNotEmpty && !p.endsWith('/')) p.toLowerCase(): p,
      },
  ];
  final both = [
    for (final k in views[0].keys)
      if (views[1].containsKey(k)) k,
  ]..sort();
  final only = [
    for (final (i, v) in views.indexed)
      [
        for (final k in v.keys)
          if (!views[1 - i].containsKey(k)) v[k]!,
      ]..sort(),
  ];
  final files = [
    for (final (i, o) in args.indexed)
      [for (final k in both) sliceGameFile(o, views[i][k]!)!],
  ];
  final a = await hashGameFiles(files[0]);
  final b = await hashGameFiles(files[1]);
  final differ = [
    for (var i = 0; i < both.length; i++)
      if (a[i] != b[i]) views[0][both[i]]!,
  ];
  var bytes = 0;
  for (final f in files[0]) {
    bytes += f.length;
  }
  for (final p in differ.take(20)) {
    stdout.writeln('differs: $p');
  }
  for (final (i, l) in only.indexed) {
    for (final p in l.take(20)) {
      stdout.writeln('only in ${args[i]}: $p');
    }
  }
  stdout.writeln(
    '${both.length} paths in both (${(bytes / 1e9).toStringAsFixed(2)} GB), '
    '${differ.length} differ, ${only[0].length} only in the first, '
    '${only[1].length} only in the second',
  );
  exit(differ.isEmpty && only[0].isEmpty && only[1].isEmpty ? 0 : 1);
}

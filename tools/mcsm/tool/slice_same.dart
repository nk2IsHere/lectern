// Compares two slices or overlays of either form file by file: `dart run
// tool/slice_same.dart <a> <b> [--skip=<path prefix>,…]`. Prints each path
// that one holds and the other lacks or holds with other bytes, then the
// counts. Exits 0 when both hold the same files with the same bytes.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_files.dart' show hashGameFiles;

Future<void> main(List<String> args) async {
  final paths = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  if (paths.length != 2) {
    stderr.writeln('usage: slice_same.dart <a> <b> [--skip=<prefix>,…]');
    exit(2);
  }
  final skip = [
    for (final a in args)
      if (a.startsWith('--skip=')) ...a.substring(7).split(','),
  ];
  Map<String, GameFile> files(String dir) => {
    for (final e in overlayEntries(dir, '', recursive: true))
      if (e.file case final f?
          when !skip.any(e.rel.startsWith) && e.rel != 'metadata.yml')
        e.rel: f,
  };
  final a = files(paths[0]), b = files(paths[1]);
  final both = [
    for (final p in a.keys)
      if (b.containsKey(p)) p,
  ]..sort();
  final ha = await hashGameFiles([for (final p in both) a[p]!]);
  final hb = await hashGameFiles([for (final p in both) b[p]!]);
  var differ = 0;
  for (var i = 0; i < both.length; i++) {
    if (ha[i] == hb[i]) continue;
    differ++;
    if (differ <= 40) stdout.writeln('differs: ${both[i]}');
  }
  final onlyA = [
    for (final p in a.keys)
      if (!b.containsKey(p)) p,
  ]..sort();
  final onlyB = [
    for (final p in b.keys)
      if (!a.containsKey(p)) p,
  ]..sort();
  for (final p in onlyA.take(20)) {
    stdout.writeln('only in a: $p');
  }
  for (final p in onlyB.take(20)) {
    stdout.writeln('only in b: $p');
  }
  stdout.writeln(
    '${both.length} in both, $differ differ, ${onlyA.length} only in a, '
    '${onlyB.length} only in b',
  );
  exit(differ == 0 && onlyA.isEmpty && onlyB.isEmpty ? 0 : 1);
}

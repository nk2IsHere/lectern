// The storage images that the cooked programs of a game folder's episodes
// declare, counted by qualifier and image type.
//   dart run research/2026-12-12/uav/scan_cooked.dart <game folder> <episode>...
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

void main(List<String> args) {
  final game = args[0];
  final image = RegExp(r'layout\(([a-z0-9]+)\) uniform (\w*image\w*) ');
  for (final episode in args.skip(1)) {
    var programs = 0;
    final counts = <String, int>{};
    for (final f in sliceFiles(
      '$game/$episode',
      'cooked/shaders/programs',
      recursive: true,
    )) {
      programs++;
      for (final m in image.allMatches(f.readAsString())) {
        final k = '${m[1]} ${m[2]}';
        counts[k] = (counts[k] ?? 0) + 1;
      }
    }
    stdout.writeln('$episode: $programs programs, storage images $counts');
  }
}

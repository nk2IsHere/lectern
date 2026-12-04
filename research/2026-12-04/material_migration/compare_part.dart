// Compares the files of a slice part with an overlay's view of the same
// paths, through its dependencies. Run as
// `dart run compare_part.dart <part dir> <overlay dir> <folder>...`.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

void main(List<String> args) {
  final part = args[0], overlay = args[1];
  var same = 0, missing = 0;
  final differ = <String>[];
  for (final folder in args.skip(2)) {
    final d = Directory('$part/$folder');
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      final rel = f.path.substring(part.length + 1);
      final there = sliceGameFile(overlay, rel);
      if (there == null) {
        missing++;
        continue;
      }
      final a = f.readAsBytesSync(), b = there.bytes();
      var eq = a.length == b.length;
      for (var i = 0; eq && i < a.length; i++) {
        eq = a[i] == b[i];
      }
      eq ? same++ : differ.add(rel);
    }
  }
  print('$same same, ${differ.length} differ, $missing not in the overlay');
  for (final d in differ.take(20)) {
    print('differs: $d');
  }
  exit(0);
}

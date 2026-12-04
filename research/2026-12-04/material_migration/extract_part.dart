// Writes the files of an overlay's folders, as the overlay reads them
// through its dependencies, into a folder. Run as
// `dart run extract_part.dart <overlay dir> <out dir> <folder>...`.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

void main(List<String> args) {
  final overlay = args[0], out = args[1];
  var n = 0;
  for (final folder in args.skip(2)) {
    for (final e in sliceEntries(overlay, folder, recursive: true)) {
      final f = e.file;
      if (f == null) continue;
      File('$out/${e.rel}')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(f.bytes());
      n++;
    }
  }
  print('$n files');
  exit(0);
}

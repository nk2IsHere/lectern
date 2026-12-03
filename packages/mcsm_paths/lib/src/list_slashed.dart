import 'dart:io';

import 'slashed.dart';

/// Lists [dir] as `Directory.listSync` does, with each entry's path in the
/// form of [slashed]. Windows lists the entries of a folder with `\`, while
/// mcsm joins and splits paths on `/`.
List<FileSystemEntity> listSlashed(
  Directory dir, {
  bool recursive = false,
  bool followLinks = true,
}) {
  final found = dir.listSync(recursive: recursive, followLinks: followLinks);
  if (!Platform.isWindows) return found;
  return [
    for (final e in found)
      switch (e) {
        Link() => Link(slashed(e.path)),
        File() => File(slashed(e.path)),
        Directory() => Directory(slashed(e.path)),
        _ => e,
      },
  ];
}

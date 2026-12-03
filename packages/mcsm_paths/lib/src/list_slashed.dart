import 'dart:io';

/// Lists [dir] as `Directory.listSync` does, each entry's path with forward
/// slashes on Windows. mcsm joins and splits paths on '/', while Windows
/// lists the entries of a folder with '\' after the folder's own path.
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
        Link() => Link(e.path.replaceAll(r'\', '/')),
        File() => File(e.path.replaceAll(r'\', '/')),
        Directory() => Directory(e.path.replaceAll(r'\', '/')),
        _ => e,
      },
  ];
}

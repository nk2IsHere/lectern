import 'dart:io';

/// Lists [dir] as `Directory.listSync` does, with forward slashes on Windows
/// in each entry's path after the path of [dir], which stays as given. mcsm
/// joins and splits paths on '/', while Windows lists the entries of a
/// folder with '\' after the folder's own path.
List<FileSystemEntity> listSlashed(
  Directory dir, {
  bool recursive = false,
  bool followLinks = true,
}) {
  final found = dir.listSync(recursive: recursive, followLinks: followLinks);
  if (!Platform.isWindows) return found;
  final n = dir.path.length;
  String slashed(String p) => p.length <= n
      ? p
      : p.substring(0, n) + p.substring(n).replaceAll(r'\', '/');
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

/// mcsm joins and splits paths on `/`. The functions of this package take a
/// path in any form, also `F:\mcsm\data` or the `F:/mcsm/data/game\ep201`
/// of a listing on Windows, and bring it to that form with [slashed]. A `\`
/// is a separator on every platform, since no folder of mcsm has one in its
/// name.
library;

// alloc-cold: once per path that a caller hands in. A path in the form
// already is returned as it is.
/// Returns [path] with forward slashes and without a trailing slash. A drive
/// letter stays, as in `F:/mcsm/data`, and a root such as `/` or `F:/` keeps
/// its slash.
String slashed(String path) {
  final p = path.contains(r'\') ? path.replaceAll(r'\', '/') : path;
  if (p.length < 2 || !p.endsWith('/')) return p;
  if (p.length == 3 && p.codeUnitAt(1) == 0x3a) return p;
  return p.substring(0, p.length - 1);
}

/// Returns the last part of [path], the name of its file or folder.
String baseNameOf(String path) {
  final p = slashed(path);
  return p.substring(p.lastIndexOf('/') + 1);
}

/// Returns the folder that holds [path], or `.` for a path without a folder.
String folderOf(String path) {
  final p = slashed(path);
  final i = p.lastIndexOf('/');
  return i < 0 ? '.' : p.substring(0, i);
}

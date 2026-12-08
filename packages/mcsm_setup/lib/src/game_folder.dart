import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show gameProfiles;
import 'package:telltale/telltale.dart';

/// A folder that holds a season, with its exe and its `Archives/` folder or
/// the archives of the Mac version's app bundle.
final class GameFolder {
  const GameFolder({
    required this.dir,
    required this.season,
    this.exe,
    this.archives,
  });

  final String dir;
  final GameProfile season;

  /// The season's exe, missing in the Mac version.
  final String? exe;

  /// The folder of the archives and the resource descriptors.
  final String? archives;
}

/// The children of [dir] by their lower-case names, or empty when it is
/// missing.
Map<String, FileSystemEntity> childrenOf(String dir) {
  try {
    return {
      for (final e in Directory(dir).listSync(followLinks: true))
        _base(e.path).toLowerCase(): e,
    };
  } on FileSystemException {
    return const {};
  }
}

String _base(String path) {
  final p = path.replaceAll(r'\', '/');
  return p.substring(p.lastIndexOf('/') + 1);
}

/// The season that [dir] holds, or null when it holds none. A folder holds
/// a season when its `Archives/`, or the Mac version's
/// `<app>.app/Contents/Resources/Archives` [INF], holds archives of the
/// season's `archive_prefix` and one of them opens with the season's key. The season's exe is taken where it is there. A folder with
/// a season's exe and no archives holds that season, whose files are
/// missing. The seasons are [seasons], by default the declared ones.
GameFolder? readGameFolder(String dir, {List<GameProfile>? seasons}) {
  final all = seasons ?? gameProfiles();
  final children = childrenOf(dir);
  String? exeOf(GameProfile p) => switch (children[p.exeName.toLowerCase()]) {
    final File f => f.path,
    _ => null,
  };
  final archives = _archivesDir(dir, children);
  if (archives == null) {
    for (final p in all) {
      if (exeOf(p) case final exe?) {
        return GameFolder(dir: dir, season: p, exe: exe);
      }
    }
    return null;
  }
  final files = childrenOf(archives);
  for (final p in all) {
    final prefix = p.archivePrefix.toLowerCase();
    final own = [
      for (final MapEntry(:key, :value) in files.entries)
        if (key.startsWith(prefix) && key.endsWith('.ttarch2') && value is File)
          value,
    ];
    if (own.isEmpty || !_opensWith(own, p)) continue;
    return GameFolder(dir: dir, season: p, exe: exeOf(p), archives: archives);
  }
  return null;
}

/// An archive of [archives] opens with [season]'s key, the smallest tried
/// first.
bool _opensWith(List<File> archives, GameProfile season) {
  final bySize = [for (final f in archives) (f, f.lengthSync())]
    ..sort((a, b) => a.$2.compareTo(b.$2));
  for (final (f, _) in bySize) {
    ByteSource? source;
    try {
      source = FileByteSource.open(f.path);
      Tta4Archive.parse(
        openContainer(source, decrypt: season.newCipher().decrypt),
      );
      return true;
    } on TelltaleFormatError {
      continue;
    } on FileSystemException {
      continue;
    } finally {
      source?.close();
    }
  }
  return false;
}

String? _archivesDir(String dir, Map<String, FileSystemEntity> children) {
  if (children['archives'] case final Directory d) return d.path;
  final apps = [
    if (dir.toLowerCase().endsWith('.app')) dir,
    for (final MapEntry(:key, :value) in children.entries)
      if (key.endsWith('.app') && value is Directory) value.path,
  ];
  for (final app in apps) {
    final contents = childrenOf(app)['contents'];
    if (contents == null) continue;
    final resources = childrenOf(contents.path)['resources'];
    if (resources == null) continue;
    if (childrenOf(resources.path)['archives'] case final Directory d) {
      return d.path;
    }
  }
  return null;
}

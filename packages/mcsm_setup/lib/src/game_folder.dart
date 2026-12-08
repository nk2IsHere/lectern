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
/// a season when it has the season's exe and its `Archives/` holds archives
/// of the season's name or is missing, or when it has no exe and its
/// archives are the season's. The Mac version keeps them in
/// `<app>.app/Contents/Resources/Archives` [INF]. The seasons are
/// [seasons], by default the declared ones.
GameFolder? readGameFolder(String dir, {List<GameProfile>? seasons}) {
  final all = seasons ?? gameProfiles();
  final children = childrenOf(dir);
  final archives = _archivesDir(dir, children);
  final names = archives == null
      ? const <String>[]
      : childrenOf(archives).keys.toList();
  bool holds(GameProfile p) =>
      names.any((n) => n.startsWith(p.archivePrefix.toLowerCase()));
  for (final p in all) {
    final exe = children[p.exeName.toLowerCase()];
    if (exe is! File) continue;
    if (archives != null && !all.any(holds)) return null;
    if (archives != null && !holds(p)) continue;
    return GameFolder(dir: dir, season: p, exe: exe.path, archives: archives);
  }
  for (final p in all) {
    if (holds(p)) return GameFolder(dir: dir, season: p, archives: archives);
  }
  return null;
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

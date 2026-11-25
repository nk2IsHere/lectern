/// Where mcsm's data lives — converted slices, captures, runs, research
/// data, the Lua oracle — outside git (game-derived files are never
/// committed).
///
/// In order: the `MCSM_DATA` environment variable; `MCSM_DATA=` in the
/// repo's `.env` (a relative path is the `.env`'s directory's); else the
/// repo's own `data/` (gitignored). The repo is found by walking up from the
/// working directory to the workspace `pubspec.yaml` (`name:
/// mcsm_workspace`) or a `.env`, so tests, tools and the player's build
/// mirror (`data/work/…`, inside the repo) all agree.
library;

import 'dart:io';

export 'src/slice_files.dart';

/// The data root.
/// On Windows with forward slashes: Dart's file APIs take them, and mcsm
/// joins and splits paths on '/'.
String mcsmData() => _cached ??= _slashes(resolveMcsmData());
String? _cached;

/// [relative] under the data root.
String mcsmPath(String relative) => '${mcsmData()}/$relative';

/// The season the tools assume when none is given (`s1`, `s2`: the
/// install folder and `converted/<season>` names).
const defaultSeason = 's1';

/// A season's converted data: `converted/<season>` under the data root.
String convertedDir([String season = defaultSeason]) =>
    mcsmPath('converted/$season');

/// The slices folder of a season: `converted/<season>/slices`.
String convertedSlicesDir([String season = defaultSeason]) =>
    '${convertedDir(season)}/slices';

/// The game folder: a folder per season, each holding its assets once,
/// its episodes in `<season>/episodes/` (the one-game-folder spec in
/// docs/superpowers/specs).
String gameDir() => mcsmPath('converted/game');

/// One slice ([name]: `ep101`, `adv_forestTreehouse`) of a season.
String convertedSlice(String name, {String season = defaultSeason}) =>
    '${convertedSlicesDir(season)}/$name';

/// The mcsm repository at or above [from] (default: the working directory),
/// the folder whose `pubspec.yaml` is the workspace's, or null outside it.
String? mcsmRepo({String? from}) {
  var dir = Directory(from ?? Directory.current.path).absolute;
  while (true) {
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains(
          RegExp(r'^name:\s*mcsm_workspace\s*$', multiLine: true),
        )) {
      return _slashes(_real(dir));
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

/// [mcsmData] from [from] (default: the working directory) and
/// [environment] (default: the process's).
String resolveMcsmData({String? from, Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final fromEnv = env['MCSM_DATA'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  var dir = Directory(from ?? Directory.current.path).absolute;
  Directory? repo;
  while (true) {
    final dotEnv = File('${dir.path}/.env');
    if (dotEnv.existsSync()) {
      final v = _fromDotEnv(dotEnv);
      if (v != null) {
        return File(v).isAbsolute ? v : '${_real(dir)}/$v';
      }
    }
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (repo == null &&
        pubspec.existsSync() &&
        pubspec.readAsStringSync().contains(
          RegExp(r'^name:\s*mcsm_workspace\s*$', multiLine: true),
        )) {
      repo = dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  if (repo != null) return '${_real(repo)}/data';
  throw StateError(
    'mcsm data: set MCSM_DATA, or run inside the mcsm repo (its .env or '
    'data/)',
  );
}

String _real(Directory d) => d.resolveSymbolicLinksSync();

String _slashes(String p) => Platform.isWindows ? p.replaceAll(r'\', '/') : p;

String? _fromDotEnv(File f) {
  for (var line in f.readAsLinesSync()) {
    line = line.trim();
    if (line.startsWith('export ')) line = line.substring(7).trim();
    if (!line.startsWith('MCSM_DATA=')) continue;
    var v = line.substring('MCSM_DATA='.length).trim();
    if (v.length >= 2 &&
        (v.startsWith('"') && v.endsWith('"') ||
            v.startsWith("'") && v.endsWith("'"))) {
      v = v.substring(1, v.length - 1);
    }
    return v.isEmpty ? null : v;
  }
  return null;
}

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

import 'dart:convert';
import 'dart:io';

import 'src/game_file.dart';
import 'src/slice_files.dart';

export 'src/game_file.dart';
export 'src/game_format.dart';
export 'src/list_slashed.dart';
export 'src/overlay_pack.dart';
export 'src/packed_layer.dart' show PackedLayer;
export 'src/read_text.dart';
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

/// The game folder: its overlays side by side, each a folder `<name>/`
/// described by its `metadata.yml` (seasons, episodes, mods; the
/// one-game-folder spec in docs/superpowers/specs).
String gameDir() => mcsmPath('converted/game');

/// One episode ([name]: `ep101`, `adv_forestTreehouse`): its overlay in the
/// game folder, or its slice folder of its own where the game folder lacks
/// it.
String convertedSlice(String name, {String season = defaultSeason}) {
  final episode = '${gameDir()}/$name';
  return File('$episode/${SliceOverlays.metadataFile}').existsSync()
      ? episode
      : '${convertedSlicesDir(season)}/$name';
}

/// The overlay [season] (`s2`) of the game folder that holds the episode
/// [slice], or null when the slice is not in a game folder that has it.
String? seasonOverlayOf(String slice, String season) {
  final s = slice.endsWith('/') ? slice.substring(0, slice.length - 1) : slice;
  final i = s.lastIndexOf('/');
  final dir = '${i < 0 ? '.' : s.substring(0, i)}/$season';
  return File('$dir/${SliceOverlays.metadataFile}').existsSync() ? dir : null;
}

/// [path] as a slice to read: as it is where it exists; an old slice
/// folder's path (`…/converted/<season>/slices/<name>`, as recordings name
/// it) mapped to that episode's overlay in the game folder beside it.
String resolveSlice(String path) {
  final p = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  if (Directory(p).existsSync()) return p;
  final m = RegExp(r'^(.*)/converted/s[12]/slices/([^/]+)$').firstMatch(p);
  if (m == null) return p;
  final episode = '${m[1]}/converted/game/${m[2]}';
  return File('$episode/${SliceOverlays.metadataFile}').existsSync()
      ? episode
      : p;
}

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

/// The slice report of the episode [slice] (its folder): what the game
/// folder's manifests leave out of the slicer's record (warnings, the clip
/// census, the agents' unresolved entries, sound-event references, the
/// clips' `via` chains), for the tools.
String sliceReportPath(String slice) {
  final s = slice.endsWith('/') ? slice.substring(0, slice.length - 1) : slice;
  return mcsmPath('reports/slices/${s.substring(s.lastIndexOf('/') + 1)}.json');
}

// alloc-cold: a tool's read, once.
/// The record [key] of [slice]: its cooked one (`cooked/<key>.json`, the
/// symbols' names and the scene agents), its manifest's, or the record file a slice made before
/// kept beside it ([manifestRecords]), or its slice report's; `unresolved`
/// joins the manifest's and the report's. Null when none has it.
Object? sliceRecord(String slice, String key) {
  Map? read(GameFile? f) =>
      f == null ? null : jsonDecode(f.readAsString()) as Map;

  // The cook's records: the symbols' names, the scene agents.
  if (key == 'symbols' || key == 'agents') {
    final f = sliceGameFile(slice, 'cooked/$key.json');
    if (f != null) return jsonDecode(f.readAsString());
  }

  final m = read(overlayGameFile(slice, 'manifest.json'));
  final reportFile = File(sliceReportPath(slice));
  final report = reportFile.existsSync()
      ? read(GameFile.file(reportFile.path))
      : null;
  if (key == 'unresolved') {
    final both = [...?m?[key] as List?, ...?report?[key] as List?];
    return m?[key] == null && report?[key] == null ? null : both;
  }
  if (m?[key] case final v?) return v;
  for (final MapEntry(key: file, value: k) in manifestRecords.entries) {
    if (k != key) continue;
    final f = sliceGameFile(slice, file);
    if (f != null) return jsonDecode(f.readAsString());
  }
  return report?[key];
}

/// The file of an episode overlay that lists its assets: one entry a file
/// it has (`source`), with the walk's `type` when the slicer's walk reached
/// it as a file, the converter's `kind` and `outputs` when it was converted,
/// and the clip's `skeleton` or the rig's `agent` (formats/port/slice.md
/// "In the game folder").
const assetsFile = 'assets.json';

/// The asset entries of a slicer's [manifest] (its `assets` and `files`) as
/// an episode's [assetsFile] holds them: an asset's entry without its
/// status (a slice's assets are converted) or what only reports need, a
/// walked file's name with its type, both in one entry for one file.
List<Map<String, Object?>> assetEntries(Map manifest) {
  const dropped = {
    'status', 'via', 'numSamples', 'rate', 'channels', 'trailingBytes', //
  };
  final out = <Map<String, Object?>>[];
  final first = <String, Map<String, Object?>>{};
  for (final a in (manifest['assets'] as List? ?? const []).cast<Map>()) {
    final e = <String, Object?>{
      for (final MapEntry(:key, :value) in a.entries)
        if (!dropped.contains(key)) '$key': value,
    };
    out.add(e);
    first.putIfAbsent('${a['source']}'.toLowerCase(), () => e);
  }
  final walked = <Map<String, Object?>>[];
  for (final MapEntry(key: type, value: names)
      in (manifest['files'] as Map? ?? const {}).entries) {
    for (final n in (names as List).cast<String>()) {
      if (first[n.toLowerCase()] case final e?) {
        e['type'] = type;
      } else {
        walked.add({'source': n, 'type': type});
      }
    }
  }
  return [...out, ...walked];
}

/// [entries] as the text of an [assetsFile]: one entry a line.
String assetsJson(List<Map<String, Object?>> entries) =>
    '[\n${entries.map(jsonEncode).join(',\n')}\n]\n';

// alloc-cold: once per tool run or slice open.
/// The asset entries of [slice]: its [assetsFile], or those of its
/// manifest (a slice the game folder didn't take).
List<Map<String, Object?>> sliceAssets(String slice) {
  if (overlayGameFile(slice, assetsFile) case final f?) {
    return (jsonDecode(f.readAsString()) as List).cast<Map<String, Object?>>();
  }
  final m = overlayGameFile(slice, 'manifest.json');
  return m != null
      ? assetEntries(jsonDecode(m.readAsString()) as Map)
      : const [];
}

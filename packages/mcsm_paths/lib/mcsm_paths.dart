/// Where mcsm's data lives — converted slices, captures, runs, research
/// data, the Lua oracle — outside git (game-derived files are never
/// committed).
///
/// In order: the `MCSM_DATA` environment variable; a release's own data
/// folder in the home folder ([userDataDir]); `MCSM_DATA=` in the repo's
/// `.env` (a relative path is the `.env`'s directory's); the repo's own
/// `data/` (gitignored); else that same folder of [userDataDir]. The repo is found by walking up from the
/// working directory to the workspace `pubspec.yaml` (`name:
/// mcsm_workspace`) or a `.env`, so tests, tools and the player's build
/// mirror (`data/work/…`, inside the repo) all agree.
library;

import 'dart:convert';
import 'dart:io';

import 'src/game_file.dart';
import 'src/game_seasons.dart';
import 'src/player_mods.dart';
import 'src/player_settings.dart';
import 'src/release.dart';
import 'src/slashed.dart';
import 'src/slice_files.dart';

export 'package:prismarine_archive/prismarine_archive.dart' show OwnedBytes;
export 'package:telltale/telltale.dart' show GameProfile, TracedExe;

export 'src/declaration_files.dart'
    show DeclarationSubject, FieldForm, declarationSubjects;
export 'src/declarations.dart';
export 'src/declared.dart';
export 'src/disk_space.dart';
export 'src/engine_tools.dart';
export 'src/game_file.dart';
export 'src/game_format.dart';
export 'src/game_seasons.dart';
export 'src/kept_files.dart';
export 'src/list_slashed.dart';
export 'src/mod_borrows.dart';
export 'src/mod_chores.dart';
export 'src/mod_mouths.dart';
export 'src/mod_option.dart';
export 'src/mod_program.dart';
export 'src/mod_restores.dart';
export 'src/mod_textures.dart';
export 'src/name_patterns.dart';
export 'src/overlay_pack.dart';
export 'src/packed_layer.dart' show PackedLayer;
export 'src/player_mods.dart';
export 'src/player_settings.dart';
export 'src/read_text.dart';
export 'src/release.dart';
export 'src/replace_file.dart' show renameFolder, replaceFile;
export 'src/shipped_programs.dart';
export 'src/slashed.dart';
export 'src/slice_files.dart';
export 'src/texture_files.dart';

/// The data root, in the form of [slashed].
String mcsmData() => _cached ??= slashed(resolveMcsmData());
String? _cached;

/// [relative] under the data root.
String mcsmPath(String relative) => '${mcsmData()}/$relative';

/// The season the tools assume when none is given: the first declared
/// season, whose id is its install folder's and `converted/<season>`'s name.
String get defaultSeason => gameProfiles().first.season;

/// A season's converted data: `converted/<season>` under the data root,
/// [defaultSeason]'s by default.
String convertedDir([String? season]) =>
    mcsmPath('converted/${season ?? defaultSeason}');

/// The slices folder of a season: `converted/<season>/slices`.
String convertedSlicesDir([String? season]) => '${convertedDir(season)}/slices';

/// The game folder: its overlays side by side, each a folder `<name>/`
/// described by its `metadata.yml` (seasons, episodes, mods; the
/// one-game-folder spec in docs/superpowers/specs). It is the `game` of
/// [settingsFile] when the setup put it elsewhere, else `converted/game` of
/// the data folder.
String gameDir() => _game ??= switch (readPlayerSettings(settingsFile())) {
  {'game': final String g} when g.isNotEmpty => slashed(g),
  _ => mcsmPath('converted/game'),
};
String? _game;

/// The player's settings that the tools read too, `settings.json` of the
/// data folder.
String settingsFile() => mcsmPath('settings.json');

/// The folders of the shipped games by season that the setup chose.
Map<Object?, Object?> playerInstalls() =>
    switch (readPlayerSettings(settingsFile())['installs']) {
      final Map m => m,
      _ => const {},
    };

/// The folder of the mods that the player added, `mods` of the data folder
/// ([PlayerMods.root]).
String playerModsDir() => mcsmPath('mods');

/// Writes [changes] into [settingsFile], such as the setup's `installs` and
/// `game`. [gameDir] reads the new place.
void writeSettings(Map<String, Object?> changes) {
  writePlayerSettings(settingsFile(), changes);
  _game = null;
}

/// One episode ([name]: `ep101`, `adv_forestTreehouse`): its overlay in the
/// game folder, or its slice folder of its own where the game folder lacks
/// it.
String convertedSlice(String name, {String? season}) {
  final episode = '${gameDir()}/$name';
  return File('$episode/${SliceOverlays.metadataFile}').existsSync()
      ? episode
      : '${convertedSlicesDir(season)}/$name';
}

/// The overlay [season] (`s2`) of the game folder that holds the episode
/// [slice], or null when the slice is not in a game folder that has it.
String? seasonOverlayOf(String slice, String season) {
  final dir = '${folderOf(slice)}/$season';
  return File('$dir/${SliceOverlays.metadataFile}').existsSync() ? dir : null;
}

// alloc-cold: once per start of a session or a tool.
/// Returns [path] as a slice to read, in the form of [slashed].
///
/// A folder that exists stays as it is. An old slice folder's path, of the
/// form `…/converted/<season>/slices/<name>`, becomes that episode's overlay
/// in the game folder beside it. A bare overlay name, such as `ep201`, is
/// the overlay of the game folder of [data]. A path of another computer, as
/// a recorded route holds it, becomes the overlay of the same name in the
/// game folder of [data], or else the old slice folder of that name there,
/// and [note] receives a line that gives the path in use. Any other path
/// stays as it is. [data] is [mcsmData] by default. Throws [NotPlayable]
/// for an episode's base.
String resolveSlice(
  String path, {
  String? data,
  void Function(String line)? note,
}) {
  final slice = _resolveSlice(path, data: data, note: note);
  _refuseBase(slice);
  return slice;
}

/// A slice that does not play alone, such as an episode's base.
final class NotPlayable implements Exception {
  NotPlayable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Throws [NotPlayable] for the base of an episode's layers: a folder that
/// a split made, or a name that the declarations give layers to and no
/// folder of the layout before layers holds.
void _refuseBase(String slice) {
  final exists = Directory(slice).existsSync();
  if (exists && !SliceOverlays.isBase(slice)) return;
  final name = baseNameOf(slice);
  List<String> layers;
  try {
    layers = gameDeclarations().layersOfBase(name);
  } on Object {
    layers = const [];
  }
  if (!exists && layers.isEmpty) return;
  final named = layers.length < 2
      ? layers.join()
      : '${layers.take(layers.length - 1).join(', ')} or ${layers.last}';
  throw NotPlayable(
    '$name is the base of an episode, which does not play alone. Play one '
    'of its layers${named.isEmpty ? '' : ': $named'}.',
  );
}

String _resolveSlice(
  String path, {
  String? data,
  void Function(String line)? note,
}) {
  final p = slashed(path);
  if (Directory(p).existsSync()) return p;
  bool isOverlay(String dir) =>
      File('$dir/${SliceOverlays.metadataFile}').existsSync();
  final old = RegExp(r'^(.*)/converted/(s[12])/slices/([^/]+)$').firstMatch(p);
  if (old != null && isOverlay('${old[1]}/converted/game/${old[3]}')) {
    return '${old[1]}/converted/game/${old[3]}';
  }
  final String root;
  try {
    root = data == null ? mcsmData() : slashed(data);
  } on StateError {
    return p;
  }
  final games = data == null ? gameDir() : '$root/converted/game';
  if (!p.contains('/')) {
    return isOverlay('$games/$p') ? '$games/$p' : p;
  }
  final m = old ?? RegExp(r'/converted/game/([^/]+)$').firstMatch(p);
  if (m == null) return p;
  final name = m[m.groupCount]!;
  final overlay = '$games/$name';
  final folder = old == null ? null : '$root/converted/${old[2]}/slices/$name';
  final here = isOverlay(overlay)
      ? overlay
      : folder != null && Directory(folder).existsSync()
      ? folder
      : null;
  if (here == null) return p;
  note?.call(
    'The slice $p is not on this computer. Playing $here, the slice of the '
    'same name here.',
  );
  return here;
}

/// Returns [slice] as a recording keeps it: the name of an overlay of the
/// game folder of [data], which [resolveSlice] finds on any computer, or
/// else the path in the form of [slashed]. [data] is [mcsmData] by default.
String recordedSlice(String slice, {String? data}) {
  final p = slashed(slice);
  final String game;
  try {
    game = '${data == null ? gameDir() : '${slashed(data)}/converted/game'}/';
  } on StateError {
    return p;
  }
  if (!p.startsWith(game)) return p;
  final name = p.substring(game.length);
  return name.isEmpty || name.contains('/') ? p : name;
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
      return slashed(_real(dir));
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

/// The folder with the repository's files that the tools and the player read
/// at run time, such as `mods/` and the shader sources: the resources of the
/// release that holds the running program, else [mcsmRepo], else null.
String? mcsmRoot() => McsmRelease.current?.resources ?? mcsmRepo();

/// [mcsmData] from [from] (default: the working directory),
/// [environment] (default: the process's) and [release], whether the
/// program runs from a release (default: [McsmRelease.current]).
String resolveMcsmData({
  String? from,
  Map<String, String>? environment,
  bool? release,
}) {
  final env = environment ?? Platform.environment;
  final fromEnv = env['MCSM_DATA'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  if (release ?? McsmRelease.current != null) {
    return userDataDir(environment: env);
  }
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
  return userDataDir(environment: env);
}

String _real(Directory d) => d.resolveSymbolicLinksSync();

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
String sliceReportPath(String slice) =>
    mcsmPath('reports/slices/${baseNameOf(slice)}.json');

// alloc-cold: once per slice open.
/// Returns the season of [slice] from its manifest (`s1`, `s2`). Only the
/// manifest's head is read. The slicer puts `season` first after the slice's
/// name. Throws a [StateError] for a folder without a manifest or a manifest
/// without a season.
String sliceSeasonName(String slice) {
  final f = overlayGameFile(slice, 'manifest.json');
  if (f == null) {
    throw StateError(
      '$slice has no manifest.json. Give the path of an episode or a scene '
      'slice.',
    );
  }
  final head = utf8.decode(
    f.range(0, f.length < 4096 ? f.length : 4096),
    allowMalformed: true,
  );
  return RegExp(r'"season"\s*:\s*"([a-z0-9]+)"').firstMatch(head)?[1] ??
      (throw StateError(
        '$slice has no season in its manifest. Make it again with mcsm game '
        'update.',
      ));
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

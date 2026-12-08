import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_base.dart';
import 'game_files.dart';
import 'game_metadata.dart';
import 'game_migrations.dart' show compatibleWith;

/// One slice taken into the game folder: its season, its name (the episode
/// folder's) and where it is.
typedef GameSource = ({String season, String name, String dir});

/// The unit a path belongs to: a folder that goes into one place whole, or
/// a file with its sidecars. An episode's top-level files, scenes, cooked
/// caches and programs are its own whatever they hold; an audio bank or an
/// Enlighten scene is read through its folder, and a file's sidecars
/// through its path, so each stays whole wherever it lands (the
/// one-game-folder spec in docs/superpowers/specs).
///
/// Units are keyed in lower case: Telltale's names ignore case, two
/// episodes can spell one file two ways, and the season folder (on a volume
/// that ignores case, as macOS's does) holds one of them.
String unitOf(String path) {
  final parts = path.toLowerCase().split('/');
  if (parts.length == 1) return '<own>';
  switch (parts.first) {
    case 'scenes' || 'cooked' || 'shaders':
      return '<own>';
    case 'audio' when parts.length > 3 && parts[1] == 'banks':
      return 'audio/banks/${parts[2]}';
    case 'enlighten' when parts.length > 2:
      return 'enlighten/${parts[1]}';
  }
  // A file and its sidecars (a clip's .glb and .json, a texture's .ktx2
  // with an older slice's .png and .json) are found from each other's path,
  // and they are one unit.
  final b = parts.last, dot = b.indexOf('.');
  return [
    ...parts.take(parts.length - 1),
    dot < 0 ? b : b.substring(0, dot),
  ].join('/');
}

/// Makes the game folder [game] from [sources], its overlays side by side:
/// per season, each unit in the version most of its episodes hold goes into
/// the season's folder (`<season>/`), an episode's own units and its other
/// versions into the episode's (`<name>/`), each with its `metadata.yml`,
/// and every episode's `metadata.yml` takes the steps its slice's
/// `RESLICE_COMMAND.txt` recorded as its `provenance:` and the `format` its
/// slice's manifest records (0 without one), the season the lowest of its
/// episodes'. Files are linked from the slices (APFS clones on macOS).
/// Returns per season the bytes in the season folder and in the episodes'.
Future<Map<String, (int, int)>> buildGameFolder(
  String game,
  List<GameSource> sources, {
  Map<String, List<MadeStep>> provenance = const {},
  void Function(String)? log,
}) async {
  final out = <String, (int, int)>{};
  for (final season in {for (final s in sources) s.season}) {
    final eps = [
      for (final s in sources)
        if (s.season == season) s,
    ];
    // Every episode's files with their contents.
    final files = <String, Map<String, (int, String)>>{};
    for (final e in eps) {
      final paths = _sliceFiles(e.dir);
      final hashes = await hashFiles([for (final p in paths) '${e.dir}/$p']);
      files[e.name] = {
        for (var i = 0; i < paths.length; i++)
          paths[i]: (File('${e.dir}/${paths[i]}').lengthSync(), hashes[i]),
      };
      log?.call('$season/${e.name}: ${paths.length} files hashed');
    }
    // Each unit's version per episode: its files and their contents.
    final versions = <String, Map<String, List<String>>>{};
    final unitKey = <String, Map<String, String>>{};
    for (final e in eps) {
      final byUnit = <String, List<String>>{};
      for (final MapEntry(key: p, value: (_, h)) in files[e.name]!.entries) {
        (byUnit[unitOf(p)] ??= []).add('${p.toLowerCase()}\t$h');
      }
      final keys = unitKey[e.name] = {};
      for (final MapEntry(key: u, value: lines) in byUnit.entries) {
        if (u == '<own>') continue;
        final key = (lines..sort()).join('\n');
        keys[u] = key;
        (versions[u] ??= {}).putIfAbsent(key, () => []).add(e.name);
      }
    }
    // The season takes each unit's most held version (the first episode's
    // on a tie).
    final seasonKey = <String, String>{
      for (final MapEntry(key: u, value: v) in versions.entries)
        u:
            (v.entries.toList()
                  ..sort((a, b) => b.value.length.compareTo(a.value.length)))
                .first
                .key,
    };
    final root = '$game/$season';
    final made = <String>{};
    void link(String from, String to) {
      final dir = to.substring(0, to.lastIndexOf('/'));
      if (made.add(dir)) Directory(dir).createSync(recursive: true);
      linkFile(from, to);
    }

    var seasonBytes = 0, ownBytes = 0;
    final placed = <String>{};
    final formats = <int>[];
    for (final e in eps) {
      final own = '$game/${e.name}';
      Directory(own).createSync(recursive: true);
      final keys = unitKey[e.name]!;
      for (final MapEntry(key: p, value: (size, _)) in files[e.name]!.entries) {
        final u = unitOf(p);
        if (u != '<own>' && keys[u] == seasonKey[u]) {
          if (placed.add(p.toLowerCase())) {
            link('${e.dir}/$p', '$root/$p');
            seasonBytes += size;
          }
          continue;
        }
        link('${e.dir}/$p', '$own/$p');
        ownBytes += size;
      }
      // The slice's empty folders, where the episode's own units hold them.
      for (final p in listFiles(e.dir)) {
        if (p.endsWith('/') && unitOf('${p}x') == '<own>') {
          Directory('$own/$p').createSync(recursive: true);
        }
      }
      // The manifest holds the slice's records and every file it holds;
      // what the folder leaves out goes to the slice report.
      final manifest = episodeManifest(e.dir, files[e.name]!.keys);
      File('$own/manifest.json')
        ..deleteSync()
        ..writeAsStringSync(manifest.text);
      File('$own/$assetsFile').writeAsStringSync(manifest.assets);
      writeSliceReport(own, manifest.report);
      final format = manifest.format ?? 0;
      formats.add(format);
      File('$own/${SliceOverlays.metadataFile}').writeAsStringSync(
        metadataText(
          '${e.name}: an episode of $season.',
          dependencies: [season],
          provenance: provenance[e.name] ?? stepsOfResliceRecord(e.dir),
          slice: manifest.arguments,
          format: format,
          compatible: compatibleWith(format),
        ),
      );
    }
    Directory(root).createSync(recursive: true);
    // The season's files are its episodes'. It holds the lowest format.
    File('$root/${SliceOverlays.metadataFile}').writeAsStringSync(
      metadataText(
        "$season: the season's files, each once; its episodes sit on it.",
        format: formats.reduce((a, b) => a < b ? a : b),
        compatible: compatibleWith(formats.reduce((a, b) => a < b ? a : b)),
      ),
    );
    // Each episode's cooked records, from the season as placed.
    for (final e in eps) {
      tidyEpisode('$game/${e.name}');
    }
    writeSeasonRecords(root, log: log);
    out[season] = (seasonBytes, ownBytes);
    log?.call(
      '$season: ${(seasonBytes / 1e9).toStringAsFixed(2)} GB in the season, '
      '${(ownBytes / 1e9).toStringAsFixed(2)} GB in its episodes',
    );
  }
  return out;
}

/// What of [source] its episode in the game folder [game] reads otherwise
/// than the slice: each path the lookup ([sliceGameFile]) finds with other
/// bytes or not at all, and the paths the episode's whole view
/// ([slicePaths]) holds that the slice doesn't, or lacks that it holds. The
/// slice and the game folder's overlays may be of either form. The mods on
/// top are left out.
Future<List<String>> checkGameEpisode(String game, GameSource source) async {
  final had = SliceOverlays.pointers;
  SliceOverlays.pointers = false;
  try {
    return await _checkEpisode(game, source);
  } finally {
    SliceOverlays.pointers = had;
    SliceOverlays.forget('$game/${source.name}');
  }
}

Future<List<String>> _checkEpisode(String game, GameSource source) async {
  final episode = '$game/${source.name}';
  SliceOverlays.forget(episode);
  final files = {
    for (final e in overlayEntries(source.dir, '', recursive: true))
      if (e.file case final f? when !foldedFile(e.rel)) e.rel: f,
  };
  final paths = files.keys.toList()..sort();
  final looked = [for (final p in paths) sliceGameFile(episode, p)];
  final out = <String>[
    for (var i = 0; i < paths.length; i++)
      if (looked[i] == null) 'missing: ${paths[i]}',
  ];
  if (out.isNotEmpty) return out;
  final found = [for (final f in looked) f!];
  final a = await hashGameFiles([for (final p in paths) files[p]!]);
  final b = await hashGameFiles(found);
  // The manifest is the slice's with its records and the files it didn't
  // record added.
  final want0 = files.containsKey('manifest.json')
      ? episodeManifest(source.dir, paths)
      : null;
  final wantManifest = want0?.text;
  final assets = overlayGameFile(episode, assetsFile);
  if (want0 != null &&
      (assets == null || assets.readAsString() != want0.assets)) {
    out.add('differs: $assetsFile');
  }
  out.addAll([
    for (var i = 0; i < paths.length; i++)
      if (paths[i] == 'manifest.json' && wantManifest != null
          ? found[i].readAsString() != wantManifest
          : a[i] != b[i])
        'differs: ${paths[i]}',
  ]);
  // A file and its sidecars come from one overlay ([unitOf]).
  final from = <String, String>{};
  for (var i = 0; i < paths.length; i++) {
    final u = unitOf(paths[i]);
    if (u == '<own>') continue;
    final at = found[i].diskPath;
    final overlay = at.substring(0, at.length - paths[i].length);
    if ((from[u] ??= overlay) != overlay) out.add('split unit: $u');
  }
  final want = {for (final p in paths) p.toLowerCase()};
  final view = {for (final p in slicePaths(episode)) p.toLowerCase()};
  out
    ..addAll([
      // The cook's records join an episode's cooked/ beside the slice's,
      // its assets.json its manifest.
      for (final p in view)
        if (!want.contains(p) && !cookedRecords.contains(p) && p != assetsFile)
          'listed, not in the slice: $p',
    ])
    ..addAll([
      for (final p in want)
        if (!view.contains(p)) 'in the slice, not listed: $p',
    ]);
  return out;
}

/// A slice's files but those its episode's metadata and manifest take in
/// ([foldedFile]).
List<String> _sliceFiles(String slice) => [
  for (final p in listFiles(slice))
    if (!p.endsWith('/') && !foldedFile(p)) p,
];

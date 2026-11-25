import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_files.dart';

/// One slice taken into the game folder: its season, its name (the episode
/// folder's) and where it is.
typedef GameSource = ({String season, String name, String dir});

/// The unit a path belongs to: a folder that goes into one place whole, or
/// the path itself. An episode's top-level files, scenes, cooked caches
/// and programs are its own whatever they hold; an audio bank or an
/// Enlighten scene is read through its folder, so it stays whole wherever
/// it lands (the one-game-folder spec in docs/superpowers/specs).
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
  return path.toLowerCase();
}

/// Makes the game folder [game] from [sources], its overlays side by side:
/// per season, each unit in the version most of its episodes hold goes into
/// the season's folder (`<season>/`), an episode's own units and its other
/// versions into the episode's (`<name>/`), each with its `metadata.yml`,
/// and every episode gets `files.txt`, the paths its slice holds. Files are linked from the slices (APFS clones on macOS).
/// Returns per season the bytes in the season folder and in the episodes'.
Future<Map<String, (int, int)>> buildGameFolder(
  String game,
  List<GameSource> sources, {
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
      final paths = listFiles(e.dir).where((p) => !p.endsWith('/')).toList();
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
      final paths = files[e.name]!.keys.toList()..sort();
      File('$own/files.txt').writeAsStringSync('${paths.join('\n')}\n');
      File('$own/${SliceOverlays.metadataFile}').writeAsStringSync(
        '# ${e.name}: an episode of $season, over its season folder.\n'
        'kind: episode\n'
        'on: $season\n'
        '# The season files it sees, one path a line.\n'
        'sees: files.txt\n'
        '${switch (madeBy(e.dir)) {
          final String c => '# The commit whose slicer made it.\nmade: $c\n',
          null => '',
        }}',
      );
    }
    File('$root/${SliceOverlays.metadataFile}').writeAsStringSync(
      '# $season: the season\'s files, each once; its episodes sit on it.\n'
      'kind: season\n',
    );
    out[season] = (seasonBytes, ownBytes);
    log?.call(
      '$season: ${(seasonBytes / 1e9).toStringAsFixed(2)} GB in the season, '
      '${(ownBytes / 1e9).toStringAsFixed(2)} GB in its episodes',
    );
  }
  return out;
}

/// The paths of [source] that its episode in the game folder [game] reads
/// through the lookup ([sliceFile]) with other bytes than the slice's, or
/// not at all.
Future<List<String>> checkGameEpisode(String game, GameSource source) async {
  final episode = '$game/${source.name}';
  final paths = listFiles(source.dir).where((p) => !p.endsWith('/')).toList();
  final looked = [for (final p in paths) sliceFile(episode, p)];
  final missing = <String>[
    for (var i = 0; i < paths.length; i++)
      if (!File(looked[i]).existsSync()) paths[i],
  ];
  if (missing.isNotEmpty) return missing;
  final a = await hashFiles([for (final p in paths) '${source.dir}/$p']);
  final b = await hashFiles(looked);
  return [
    for (var i = 0; i < paths.length; i++)
      if (a[i] != b[i]) paths[i],
  ];
}

/// The last commit a slice's `RESLICE_COMMAND.txt` names (`main <hash>` or
/// `slicer <hash>`), or null.
String? madeBy(String slice) {
  final f = File('$slice/RESLICE_COMMAND.txt');
  if (!f.existsSync()) return null;
  final all = RegExp(
    r'\((?:main|slicer) ([0-9a-f]{8})',
  ).allMatches(f.readAsStringSync());
  return all.isEmpty ? null : all.last[1];
}

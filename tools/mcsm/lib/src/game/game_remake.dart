import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

import 'file_link.dart';
import 'game_files.dart';
import 'game_folder.dart' show unitOf;

/// The code that makes an episode: a change under any of these since the
/// commit that made it (its `metadata.yml`'s `made:`) makes it stale. Wide
/// on purpose: an episode remade needlessly costs minutes, one missed a
/// wrong asset.
const slicerSources = [
  'tools/mcsm/lib/src/slice',
  'tools/mcsm/lib/src/convert',
  'tools/mcsm/lib/src/cook',
  'packages/mcsm_convert',
  'packages/mcsm_slice_scene',
  'packages/telltale',
  'packages/fmod_bank',
];

/// The episode overlay [episode]'s `metadata.yml`, or null.
Map? episodeMetadata(String episode) {
  final f = File('$episode/${SliceOverlays.metadataFile}');
  if (!f.existsSync()) return null;
  final y = loadYaml(f.readAsStringSync());
  return y is Map ? y : null;
}

/// Why [episode] is stale against the checkout [repo]: the commits that
/// changed the slicer since its `made:` commit, `['no commit recorded']`
/// without one, `['missing']` without the overlay; empty when current.
Future<List<String>> episodeStale(String episode, String repo) async {
  final meta = episodeMetadata(episode);
  if (meta == null) return const ['missing'];
  final made = meta['made'];
  if (made is! String) return const ['no commit recorded'];
  final r = await Process.run('git', [
    '-C',
    repo,
    'log',
    '--format=%h %s',
    '$made..HEAD',
    '--',
    ...slicerSources,
  ]);
  if (r.exitCode != 0) return ['git: ${(r.stderr as String).trim()}'];
  return [
    for (final l in (r.stdout as String).split('\n'))
      if (l.trim().isNotEmpty) l,
  ];
}

/// The paths [episode] sees whose content [made] (a remade slice) changes
/// or lacks, its listings aside: what a remake that only adds leaves alone.
Future<List<String>> remakeChanges(String episode, String made) async {
  const listings = {
    'RESLICE_COMMAND.txt',
    'manifest.json',
    'symbols.json',
    'audit.json',
    'files.txt',
    'metadata.yml',
  };
  final sees = File('$episode/files.txt').existsSync()
      ? File('$episode/files.txt').readAsLinesSync()
      : listFiles(episode).where((p) => !p.endsWith('/')).toList();
  final old = [
    for (final p in sees)
      if (p.isNotEmpty && !listings.contains(p)) p,
  ];
  final present = [
    for (final p in old)
      if (File('$made/$p').existsSync()) p,
  ];
  final a = await hashFiles([for (final p in present) sliceFile(episode, p)]);
  final b = await hashFiles([for (final p in present) '$made/$p']);
  final same = {
    for (var i = 0; i < present.length; i++)
      if (a[i] == b[i]) present[i],
  };
  return [
    for (final p in old)
      if (!same.contains(p)) p,
  ];
}

/// [made] (a remade slice of [episode]) put in [episode]'s place: a new
/// overlay beside it holds the slice's own units and every file its season
/// lacks or holds otherwise, with `files.txt` and `metadata.yml` (`made:`
/// [commit] when known); then it replaces the old one. The season is not
/// written.
Future<void> mergeEpisode(String episode, String made, String? commit) async {
  final meta = episodeMetadata(episode)!;
  final season = SliceOverlays.of(episode).base!;
  final paths = listFiles(made).where((p) => !p.endsWith('/')).toList();
  final inSeason = [
    for (final p in paths)
      if (unitOf(p) != '<own>' && File('$season/$p').existsSync()) p,
  ];
  final a = await hashFiles([for (final p in inSeason) '$made/$p']);
  final b = await hashFiles([for (final p in inSeason) '$season/$p']);
  final shared = {
    for (var i = 0; i < inSeason.length; i++)
      if (a[i] == b[i]) inSeason[i],
  };
  final next = '$episode.next', old = '$episode.old';
  for (final d in [next, old]) {
    if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
  }
  final dirs = <String>{};
  for (final p in paths) {
    if (shared.contains(p)) continue;
    final to = '$next/$p';
    final dir = to.substring(0, to.lastIndexOf('/'));
    if (dirs.add(dir)) Directory(dir).createSync(recursive: true);
    linkFile('$made/$p', to);
  }
  Directory(next).createSync(recursive: true);
  File('$next/files.txt').writeAsStringSync('${(paths..sort()).join('\n')}\n');
  File('$next/${SliceOverlays.metadataFile}').writeAsStringSync(
    '# ${episode.split('/').last}: an episode of ${meta['on']}, over its '
    'season folder.\n'
    'kind: episode\n'
    'on: ${meta['on']}\n'
    '# The season files it sees, one path a line.\n'
    'sees: files.txt\n'
    '${commit == null ? '' : '# The commit whose slicer made it.\nmade: $commit\n'}',
  );
  Directory(episode).renameSync(old);
  Directory(next).renameSync(episode);
  Directory(old).deleteSync(recursive: true);
  SliceOverlays.forget(episode);
}

/// [episode]'s whole view (every path its `files.txt` lists, from wherever
/// the lookup finds it) put into the new folder [dir]: a slice of its own
/// that a refresh tool writes into before [mergeEpisode] takes it back.
/// Its files are APFS clones on macOS and copies elsewhere: a hard link
/// written in place would change the season's file.
void copyEpisode(String episode, String dir) {
  if (Directory(dir).existsSync()) {
    throw FileSystemException('exists', dir);
  }
  final dirs = <String>{};
  for (final p in File('$episode/files.txt').readAsLinesSync()) {
    if (p.isEmpty) continue;
    final to = '$dir/$p';
    final at = to.substring(0, to.lastIndexOf('/'));
    if (dirs.add(at)) Directory(at).createSync(recursive: true);
    linkFile(sliceFile(episode, p), to, writable: true);
  }
  // The episode's empty folders, as its slice had them.
  for (final p in listFiles(episode)) {
    if (p.endsWith('/')) Directory('$dir/$p').createSync(recursive: true);
  }
}

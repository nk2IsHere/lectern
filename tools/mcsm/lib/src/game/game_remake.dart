import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_files.dart';
import 'game_folder.dart' show unitOf;
import 'game_metadata.dart';

/// The code that makes an episode: a change under any of these since the
/// last commit its `metadata.yml`'s `provenance:` steps name makes it stale. Wide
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

/// Why [episode] is stale against the checkout [repo]: the commits that
/// changed the slicer since the last commit its `provenance:` steps name,
/// `['no commit recorded']` without one, `['missing']` without the
/// overlay; empty when current.
Future<List<String>> episodeStale(String episode, String repo) async {
  final meta = overlayMetadata(episode);
  if (meta == null) return const ['missing'];
  final made = lastMade(meta);
  if (made == null) return const ['no commit recorded'];
  return (await _SlicerHistory.of(repo)).since(made);
}

/// The checkout's history as far as the slicer goes, read once with two git
/// calls (the update's check runs on every `prismarine run`): every commit
/// in order, and those that changed [slicerSources].
final class _SlicerHistory {
  _SlicerHistory(this._order, this._touching);
  final List<String> _order;
  final List<String> _touching;
  static final _cache = <String, Future<_SlicerHistory>>{};

  static Future<_SlicerHistory> of(String repo) => _cache[repo] ??= () async {
    Future<List<String>> lines(List<String> args) async {
      final r = await Process.run('git', ['-C', repo, ...args]);
      return [
        for (final l in (r.stdout as String).split('\n'))
          if (l.trim().isNotEmpty) l,
      ];
    }

    return _SlicerHistory(
      await lines(['rev-list', 'HEAD']),
      await lines(['log', '--format=%H %s', 'HEAD', '--', ...slicerSources]),
    );
  }();

  /// The slicer's commits after [made] (`<hash> <subject>`, newest first);
  /// a commit outside this history reads stale.
  List<String> since(String made) {
    final at = _order.indexWhere((h) => h.startsWith(made));
    if (at < 0) return ['$made: not in this checkout\'s history'];
    final newer = {for (final h in _order.take(at)) h};
    return [
      for (final t in _touching)
        if (newer.contains(t.substring(0, t.indexOf(' '))))
          t.substring(0, 8) + t.substring(t.indexOf(' ')),
    ];
  }
}

/// The paths [episode] sees whose content [made] (a remade slice) changes
/// or lacks, its listings aside: what a remake that only adds leaves alone.
Future<List<String>> remakeChanges(String episode, String made) async {
  const listings = {'manifest.json', assetsFile, ...cookedRecords};
  final sees = slicePaths(episode);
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
/// overlay beside it holds the slice's own units and every file the
/// overlays beneath lack or hold otherwise, with its `metadata.yml`
/// ([step] added to its `provenance:`); then it replaces the old
/// one. Nothing beneath is written.
Future<void> mergeEpisode(String episode, String made, MadeStep step) async {
  final meta = overlayMetadata(episode)!;
  final beneath = SliceOverlays.of(episode).beneath;
  final paths = [
    for (final p in listFiles(made))
      if (!p.endsWith('/') &&
          p != SliceOverlays.metadataFile &&
          p != assetsFile &&
          !foldedFile(p))
        p,
  ];
  // Each path's file beneath, the nearest that has one.
  String? below(String p) => beneath
      .map((b) => '$b/$p')
      .where((f) => File(f).existsSync())
      .firstOrNull;
  final under = <String, String>{
    for (final p in paths)
      if (unitOf(p) != '<own>') p: ?below(p),
  };
  final inBase = under.keys.toList();
  final a = await hashFiles([for (final p in inBase) '$made/$p']);
  final b = await hashFiles([for (final p in inBase) under[p]!]);
  final same = {
    for (var i = 0; i < inBase.length; i++)
      if (a[i] == b[i]) inBase[i],
  };
  // A unit is left to what lies beneath only whole: a file and its
  // sidecars are found from each other's path.
  final units = <String, List<String>>{};
  for (final p in paths) {
    (units[unitOf(p)] ??= []).add(p);
  }
  final shared = {
    for (final MapEntry(key: u, value: files) in units.entries)
      if (u != '<own>' && files.every(same.contains)) ...files,
  };
  final next = '$episode.next', old = '$episode.old';
  for (final d in [next, old]) {
    if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
  }
  final manifest = File('$made/manifest.json').existsSync()
      ? episodeManifest(made, paths)
      : null;
  final dirs = <String>{};
  for (final p in paths) {
    if (shared.contains(p)) continue;
    final to = '$next/$p';
    final dir = to.substring(0, to.lastIndexOf('/'));
    if (dirs.add(dir)) Directory(dir).createSync(recursive: true);
    if (p == 'manifest.json' && manifest != null) {
      // Written again for what lies beneath, they list the same view as the
      // copy's manifest, so they keep its time: the cooked records judge
      // their freshness by it (staleRecords).
      final time = File('$made/manifest.json').lastModifiedSync();
      File(to)
        ..writeAsStringSync(manifest.text)
        ..setLastModifiedSync(time);
      File('$next/$assetsFile')
        ..writeAsStringSync(manifest.assets)
        ..setLastModifiedSync(time);
    } else {
      linkFile('$made/$p', to);
    }
  }
  Directory(next).createSync(recursive: true);
  if (manifest != null) writeSliceReport(episode, manifest.report);
  final name = episode.substring(episode.lastIndexOf('/') + 1);
  File('$next/${SliceOverlays.metadataFile}').writeAsStringSync(
    metadataText(
      '$name: an episode of ${SliceOverlays.dependenciesOf(meta).join(', ')}.',
      dependencies: SliceOverlays.dependenciesOf(meta),
      provenance: [...provenanceOf(meta), step],
      hold: meta['hold'] as String?,
    ),
  );
  Directory(episode).renameSync(old);
  Directory(next).renameSync(episode);
  Directory(old).deleteSync(recursive: true);
  SliceOverlays.forget(episode);
  // Its cooked records, from the episode as it now stands.
  tidyEpisode(episode);
}

/// [episode]'s whole view without mods (every path [slicePaths] lists,
/// from wherever the lookup finds it) put into the new folder [dir]: a slice of its own
/// that a refresh tool writes into before [mergeEpisode] takes it back.
/// Its files are APFS clones on macOS and copies elsewhere: a hard link
/// written in place would change the season's file.
void copyEpisode(String episode, String dir) {
  if (Directory(dir).existsSync()) {
    throw FileSystemException('exists', dir);
  }
  // The view without the mods on top: [mergeEpisode] takes every file of
  // the copy that its season lacks as the episode's own, so a mod's file
  // copied out would come back into the episode.
  final had = SliceOverlays.pointers;
  SliceOverlays.pointers = false;
  SliceOverlays.forget(episode);
  try {
    final dirs = <String>{};
    for (final p in slicePaths(episode)) {
      final to = '$dir/$p';
      final at = to.substring(0, to.lastIndexOf('/'));
      if (dirs.add(at)) Directory(at).createSync(recursive: true);
      linkFile(sliceFile(episode, p), to, writable: true);
    }
  } finally {
    SliceOverlays.pointers = had;
    SliceOverlays.forget(episode);
  }
  // The episode's empty folders, as its slice had them.
  for (final p in listFiles(episode)) {
    if (p.endsWith('/')) Directory('$dir/$p').createSync(recursive: true);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_base.dart';
import 'game_files.dart';
import 'game_folder.dart' show unitOf;
import 'game_metadata.dart';
import 'game_migrations.dart' show compatibleWith;
import 'game_pack.dart' show episodeOrder;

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
/// overlay; empty when current. Without a checkout (a release) only a
/// missing overlay is stale.
Future<List<String>> episodeStale(String episode, String? repo) async {
  final meta = overlayMetadata(episode);
  if (meta == null) return const ['missing'];
  if (repo == null) return const [];
  final made = lastMade(meta);
  if (made == null) return const ['no commit recorded'];
  return (await _SlicerHistory.of(repo)).since(made);
}

/// The reminder line of the episode [name] whose slicer changed by the
/// commits [why] ([episodeStale]) since its last step, the newest first.
String slicerReminder(String name, List<String> why) => why.length == 1
    ? '$name: the slicer changed since its last step (${why.single})'
    : '$name: the slicer changed since its last step (${why.length} commits, '
          'the newest ${why.first})';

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

/// The paths [episode] sees whose content [made] (a remade slice of either
/// form) changes or lacks, its listings aside: what a remake that only adds
/// leaves alone.
Future<List<String>> remakeChanges(String episode, String made) async {
  const listings = {'manifest.json', assetsFile, ...cookedRecords};
  final old = [
    for (final p in slicePaths(episode))
      if (p.isNotEmpty && !listings.contains(p)) p,
  ];
  final pairs = [
    for (final p in old)
      if (overlayGameFile(made, p) case final f?)
        (p, sliceGameFile(episode, p)!, f),
  ];
  final same = await samePaths(pairs);
  return [
    for (final p in old)
      if (!same.contains(p)) p,
  ];
}

/// The paths of [pairs] whose two files hold the same bytes: the lengths
/// and the CRCs of two entries compared first, the rest hashed on several
/// isolates.
Future<Set<String>> samePaths(List<(String, GameFile, GameFile)> pairs) async {
  final open = [
    for (final pair in pairs)
      if (pair.$2.length == pair.$3.length &&
          (!pair.$2.packed || !pair.$3.packed || pair.$2.crc == pair.$3.crc))
        pair,
  ];
  final a = await hashGameFiles([for (final p in open) p.$2]);
  final b = await hashGameFiles([for (final p in open) p.$3]);
  return {
    for (var i = 0; i < open.length; i++)
      if (a[i] == b[i]) open[i].$1,
  };
}

/// The own files of the overlay or slice [dir] of either form, as paths in
/// it, without its `metadata.yml`.
Map<String, GameFile> ownFiles(String dir) => {
  for (final e in overlayEntries(dir, '', recursive: true))
    if (e.file case final f? when e.rel != SliceOverlays.metadataFile) e.rel: f,
};

/// [made] (a remade slice of [episode], of either form) put in [episode]'s
/// place: a new overlay beside it holds the slice's own units and every
/// file the overlays beneath lack or hold otherwise, with its
/// `metadata.yml` ([step] added to its `provenance:`); then it replaces the
/// old one. Nothing beneath is written. [intoArchive] packs the new
/// overlay, in the order of first need with the entries of a packed slice
/// copied raw, or writes a folder; by default it keeps the episode's form.
/// With [only], [made] holds those folders of the episode alone (a copy of
/// part of it, [copyEpisode]): they replace the episode's own files there
/// and its other files stay as they are, a packed episode's entries copied
/// raw.
Future<void> mergeEpisode(
  String episode,
  String made,
  MadeStep step, {
  bool? intoArchive,
  List<String> only = const [],
}) async {
  final meta = overlayMetadata(episode)!;
  final packed = intoArchive ?? PackedLayer.packedAt(episode);
  final beneath = SliceOverlays.of(episode).beneath;
  final copied = ownFiles(made)
    ..removeWhere(
      (p, _) => p == assetsFile || p == baseRecordFile || foldedFile(p),
    );
  if (only.isNotEmpty) {
    final outside = [
      for (final p in copied.keys)
        if (!underAny(p, only)) p,
    ];
    if (outside.isNotEmpty) {
      throw ArgumentError(
        '$made holds ${outside.first} outside ${only.join(', ')}',
      );
    }
  }
  final files =
      {
        if (only.isNotEmpty)
          for (final MapEntry(key: p, value: f) in ownFiles(episode).entries)
            if (!underAny(p, only)) p: f,
        ...copied,
      }..removeWhere(
        (p, _) => p == assetsFile || p == baseRecordFile || foldedFile(p),
      );
  final paths = files.keys.toList()..sort();
  // Each path's file beneath, the nearest that has one.
  GameFile? below(String p) =>
      beneath.map((b) => overlayGameFile(b, p)).nonNulls.firstOrNull;
  // A part's copy compares only its own files: the episode's other files
  // stay its own.
  final same = await samePaths([
    for (final p in paths)
      if (unitOf(p) != '<own>' && copied.containsKey(p))
        if (below(p) case final b?) (p, files[p]!, b),
  ]);
  // A unit is left to what lies beneath only whole: a file and its
  // sidecars are found from each other's path.
  final units = <String, List<String>>{};
  for (final p in paths) {
    (units[unitOf(p)] ??= []).add(p);
  }
  final shared = {
    for (final MapEntry(key: u, value: members) in units.entries)
      if (u != '<own>' && members.every(same.contains)) ...members,
  };
  final name = episode.substring(episode.lastIndexOf('/') + 1);
  final next = '$episode.next', old = '$episode.old';
  for (final d in [next, old]) {
    if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
  }
  final from = only.isEmpty ? made : episode;
  final manifest = files.containsKey('manifest.json')
      ? episodeManifest(from, paths)
      : null;
  // Written again for what lies beneath, the manifest and the asset list
  // list the same view as the slice's manifest, so they keep its time: the
  // cooked records judge their freshness by it (staleRecords).
  final time = files['manifest.json']?.modified;
  final kept = [
    for (final p in paths)
      if (!shared.contains(p)) p,
  ];
  Directory(next).createSync(recursive: true);
  if (packed) {
    final seconds = (time ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    writeOverlayArchives(next, name: name, [
      for (final p in inNeedOrder([
        ...kept,
        if (manifest != null) assetsFile,
      ], episodeOrder(from)))
        if (p == 'manifest.json' && manifest != null)
          (p, EntryBytes(utf8.encode(manifest.text), seconds))
        else if (p == assetsFile)
          (p, EntryBytes(utf8.encode(manifest!.assets), seconds))
        else
          (p, EntrySource.of(files[p]!)),
    ]);
  } else {
    final dirs = <String>{};
    for (final p in kept) {
      final to = '$next/$p';
      final dir = to.substring(0, to.lastIndexOf('/'));
      if (dirs.add(dir)) Directory(dir).createSync(recursive: true);
      if (p == 'manifest.json' && manifest != null) {
        File(to)
          ..writeAsStringSync(manifest.text)
          ..setLastModifiedSync(time!);
        File('$next/$assetsFile')
          ..writeAsStringSync(manifest.assets)
          ..setLastModifiedSync(time);
      } else {
        placeGameFile(files[p]!, to);
      }
    }
  }
  if (manifest != null) writeSliceReport(episode, manifest.report);
  File('$next/${SliceOverlays.metadataFile}').writeAsStringSync(
    metadataText(
      '$name: an episode of ${SliceOverlays.dependenciesOf(meta).join(', ')}.',
      dependencies: SliceOverlays.dependenciesOf(meta),
      provenance: [...provenanceOf(meta), step],
      hold: meta['hold'] as String?,
      slice: manifest?.arguments ?? sliceArgumentsOf(meta),
      // A new slice records the format that made it. A refreshed copy of
      // the episode records none and keeps the episode's.
      format: manifest?.format ?? overlayFormat(meta),
      compatible: switch (manifest?.format) {
        final f? => compatibleWith(f),
        null => compatibleOf(meta),
      },
      migrating: migratingTo(meta),
    ),
  );
  // Its records go in before it does: a stop after the swap leaves it right.
  writeBaseRecord(next);
  Directory(episode).renameSync(old);
  Directory(next).renameSync(episode);
  Directory(old).deleteSync(recursive: true);
  SliceOverlays.forget(episode);
  // Its cooked records, from the episode as it now stands.
  tidyEpisode(episode);
}

/// Puts [f] at the new path [to]: a file on disk linked ([linkFile]), an
/// archive's entry written out with its time.
void placeGameFile(GameFile f, String to, {bool writable = false}) {
  if (!f.packed) {
    linkFile(f.path, to, writable: writable);
    return;
  }
  File(to)
    ..writeAsBytesSync(f.bytes())
    ..setLastModifiedSync(f.modified);
}

/// [episode]'s whole view without mods (every path [slicePaths] lists,
/// from wherever the lookup finds it) put into the new folder [dir]: a
/// slice of its own that a refresh tool writes into before [mergeEpisode]
/// takes it back. Its files are APFS clones on macOS, copies elsewhere and
/// written out from a packed overlay's archive: a hard link written in
/// place would change the season's file. With [only], the view's files in
/// those folders alone, for a [mergeEpisode] with the same [only].
void copyEpisode(String episode, String dir, {List<String> only = const []}) {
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
      if (only.isNotEmpty && !underAny(p, only)) continue;
      final to = '$dir/$p';
      final at = to.substring(0, to.lastIndexOf('/'));
      if (dirs.add(at)) Directory(at).createSync(recursive: true);
      placeGameFile(sliceGameFile(episode, p)!, to, writable: true);
    }
  } finally {
    SliceOverlays.pointers = had;
    SliceOverlays.forget(episode);
  }
  // The episode's empty folders, as its slice had them.
  for (final p in listFiles(episode)) {
    if (!p.endsWith('/') || (only.isNotEmpty && !underAny(p, only))) continue;
    Directory('$dir/$p').createSync(recursive: true);
  }
  Directory(dir).createSync(recursive: true);
}

/// [path] is one of the [folders] or in one of them.
bool underAny(String path, List<String> folders) =>
    folders.any((f) => path == f || path == '$f/' || path.startsWith('$f/'));

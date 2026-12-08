// The rebuild of an overlay made over other files of its season than this
// game folder holds, as an episode copied from another computer (the overlay
// import design in docs/superpowers/specs). Its whole view is found from its
// own files and the files that its record says it read from beneath, then
// merged against this folder's season as a remake is. The overlay then holds
// the units that differ from it and nothing beneath is written.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_base.dart';
import 'game_folder.dart' show unitOf;
import 'game_metadata.dart';
import 'game_pack.dart' show episodeOrder;
import 'game_remake.dart' show ownFiles, placeGameFile;

/// The overlays of [game] that read other files beneath them than they were
/// made over ([madeOverBeneath]), by name. A folder whose name holds a dot
/// is not an overlay.
List<String> foreignOverlays(String game) => [
  if (Directory(game).existsSync())
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.') &&
          SliceOverlays.playable(d.path) &&
          !madeOverBeneath(
            game,
            baseNameOf(d.path),
            SliceOverlays.metadataOf(d.path),
          ))
        baseNameOf(d.path),
]..sort();

/// The overlays of [game] that others depend on whose recorded content id
/// is missing or differs from their files ([contentsId]), each with the id
/// of its files.
Map<String, String> staleContents(String game) {
  final out = <String, String>{};
  if (!Directory(game).existsSync()) return out;
  final bases = {
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.'))
        ...overlaysBeneath(game, baseNameOf(d.path)),
  };
  for (final b in bases) {
    final dir = '$game/$b';
    final meta = SliceOverlays.metadataOf(dir);
    if (meta == null || overlayFormat(meta) < baseRecordFormat) continue;
    final id = contentsId(dir);
    if (contentsOf(meta) != id) out[b] = id;
  }
  return out;
}

/// The whole view of an overlay that a rebase merges, each path with the
/// file that holds its bytes, and the paths that were found nowhere.
typedef RebaseView = ({Map<String, GameFile> files, List<String> missing});

/// The view of the overlay [src] for a rebase over the overlays beneath
/// [target] in the game folder [game], its own files and each path that it
/// read from beneath. Those are its files beneath in their own game folder
/// when [src] is outside [game] in a folder that holds the overlays beneath
/// it, as a game folder of another computer. Otherwise its record (`cooked/base.json`) gives each with its CRC-32
/// and size, found beneath [target] first, then at the same path in the
/// other overlays of [game] and of [sources] (game folders or overlay
/// folders). Null when [src] is in [game] and has no record or one
/// without a file.
RebaseView? rebaseView(
  String src,
  String target,
  String game, {
  List<String> sources = const [],
}) {
  final files = <String, GameFile>{
    for (final MapEntry(:key, :value) in ownFiles(src).entries)
      if (key != baseRecordFile) key: value,
  };
  final home = folderOf(src);
  final deps = SliceOverlays.dependenciesOf(overlayMetadata(src));
  if (home != game && deps.every((d) => Directory('$home/$d').existsSync())) {
    files.addAll(filesBeneath(src));
    return (files: files, missing: const []);
  }
  final record = readBaseRecord(src);
  // An episode reads part of its view from its season. A record without a
  // file is not one that a whole view wrote.
  if (record == null || record.files.isEmpty) return null;
  final beneath = [
    for (final d in deps)
      for (final b in [d, ...overlaysBeneath(game, d)]) '$game/$b',
  ];
  final others = [
    for (final g in [game, ...sources]) ..._overlaysIn(g),
  ]..removeWhere((o) => o == src || o == target || beneath.contains(o));
  final missing = <String>[];
  for (final MapEntry(key: p, value: want) in record.files.entries) {
    GameFile? found;
    for (final o in [...beneath, ...others]) {
      final f = overlayGameFile(o, p);
      if (f != null && f.length == want.size && crcOf(f) == want.crc) {
        found = f;
        break;
      }
    }
    if (found == null) {
      missing.add(p);
    } else {
      files[p] = found;
    }
  }
  return (files: files, missing: missing);
}

/// The overlay folders of [dir], its own when it is one, else those of the
/// game folder that it is. A folder whose name holds a dot is not one.
List<String> _overlaysIn(String dir) {
  if (File('$dir/${SliceOverlays.metadataFile}').existsSync()) return [dir];
  if (!Directory(dir).existsSync()) return const [];
  return [
    for (final d in listSlashed(Directory(dir)).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.') &&
          File('${d.path}/${SliceOverlays.metadataFile}').existsSync())
        d.path,
  ];
}

/// Merges [view] (from [rebaseView] of [src]) against the overlays beneath
/// the overlay [name] of [game] and puts the result in place of [name]. A
/// unit whose files all match beneath by CRC-32 and size is left to it, and
/// every other unit goes into the overlay whole. The new overlay is written
/// beside as `<name>.next` with its records, packed when [src] is packed,
/// its `metadata.yml` [src]'s with [step] added. Every path of [view] is
/// then read through it and compared, and it is swapped in. Throws before the
/// swap when a path reads otherwise. Returns the count of files that it
/// holds of [view].
int placeRebased(
  String game,
  String name,
  String src,
  Map<String, GameFile> view,
  MadeStep step,
) {
  final meta = overlayMetadata(src)!;
  final beneath = [
    for (final d in SliceOverlays.dependenciesOf(meta))
      for (final b in [d, ...overlaysBeneath(game, d)]) '$game/$b',
  ];
  GameFile? below(String p) =>
      beneath.map((b) => overlayGameFile(b, p)).nonNulls.firstOrNull;
  final sums = <String, FileSum>{
    for (final MapEntry(:key, :value) in view.entries) key: sumOf(value),
  };
  final units = <String, List<String>>{};
  for (final p in view.keys) {
    (units[unitOf(p)] ??= []).add(p);
  }
  bool same(String p) {
    final b = below(p);
    return b != null && sumOf(b) == sums[p];
  }

  final shared = {
    for (final MapEntry(key: u, value: members) in units.entries)
      if (u != '<own>' && members.every(same)) ...members,
  };
  final kept = [
    for (final p in view.keys)
      if (!shared.contains(p)) p,
  ];
  final target = '$game/$name';
  final next = '$target.next', old = '$target.old';
  for (final d in [next, old]) {
    if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
  }
  Directory(next).createSync(recursive: true);
  // The cooked records hold what the same view makes. They take the time of
  // the rebase, as the season beneath may be newer than their cook
  // (staleRecords).
  final now = DateTime.now();
  final records = {for (final r in cookedRecords) r.toLowerCase()};
  if (PackedLayer.packedAt(src)) {
    writeOverlayArchives(next, name: name, [
      for (final p in inNeedOrder(kept, episodeOrder(src)))
        if (records.contains(p.toLowerCase()))
          (p, EntryBytes(view[p]!.bytes(), now.millisecondsSinceEpoch ~/ 1000))
        else
          (p, EntrySource.of(view[p]!)),
    ]);
  } else {
    final dirs = <String>{};
    for (final p in kept) {
      final to = '$next/$p';
      final dir = to.substring(0, to.lastIndexOf('/'));
      if (dirs.add(dir)) Directory(dir).createSync(recursive: true);
      // A record gets a file of its own, as a hard link shares its time.
      final record = records.contains(p.toLowerCase());
      placeGameFile(view[p]!, to, writable: record);
      if (record) File(to).setLastModifiedSync(now);
    }
  }
  final first = File(
    '$src/${SliceOverlays.metadataFile}',
  ).readAsLinesSync().firstOrNull;
  File('$next/${SliceOverlays.metadataFile}').writeAsStringSync(
    metadataText(
      first != null && first.startsWith('# ') ? first.substring(2) : '$name.',
      dependencies: SliceOverlays.dependenciesOf(meta),
      provenance: [...provenanceOf(meta), step],
      hold: meta['hold'] as String?,
      slice: sliceArgumentsOf(meta),
      format: overlayFormat(meta),
      compatible: compatibleOf(meta),
      migrating: migratingTo(meta),
    ),
  );
  writeBaseRecord(next);
  // The view without the mods on top, which the record leaves out.
  final had = SliceOverlays.pointers;
  SliceOverlays.pointers = false;
  SliceOverlays.forget(next);
  try {
    for (final MapEntry(key: p, value: want) in sums.entries) {
      final f = sliceGameFile(next, p);
      if (f == null || sumOf(f) != want) {
        throw StateError(
          '$name: the rebuilt overlay reads $p otherwise; it was not put in '
          'place',
        );
      }
    }
  } finally {
    SliceOverlays.pointers = had;
    SliceOverlays.forget(next);
  }
  if (Directory(target).existsSync()) Directory(target).renameSync(old);
  Directory(next).renameSync(target);
  if (Directory(old).existsSync()) Directory(old).deleteSync(recursive: true);
  for (final d in [target, next, old, src]) {
    SliceOverlays.forget(d);
  }
  return kept.length;
}

/// Puts back the overlays of [game] whose swap a stop left between its two
/// renames ([placeRebased], `mergeEpisode`) and deletes what a stop left
/// beside an overlay. A `<name>.next` or `<name>.import` with its
/// `metadata.yml` takes the missing name, else `<name>.old` does. Any other
/// such folder is a part written before the stop, or the old overlay after
/// its swap, and is deleted. With [only] just those names. Returns the names
/// put back.
List<String> recoverSwaps(String game, {Set<String>? only}) {
  final out = <String>[];
  if (!Directory(game).existsSync()) return out;
  const ends = ['.next', '.import', '.old'];
  final left = [
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      for (final end in ends)
        if (baseNameOf(d.path).endsWith(end))
          (
            baseNameOf(
              d.path,
            ).substring(0, baseNameOf(d.path).length - end.length),
            end,
          ),
  ];
  // A whole new overlay first, then the old one.
  left.sort((a, b) => ends.indexOf(a.$2).compareTo(ends.indexOf(b.$2)));
  for (final (name, end) in left) {
    if (only != null && !only.contains(name)) continue;
    final target = '$game/$name', dir = Directory('$target$end');
    if (!dir.existsSync()) continue;
    final whole =
        end == '.old' ||
        File('${dir.path}/${SliceOverlays.metadataFile}').existsSync();
    if (!Directory(target).existsSync() && whole) {
      dir.renameSync(target);
      out.add(name);
    } else {
      dir.deleteSync(recursive: true);
    }
    SliceOverlays.forget(target);
  }
  return out..sort();
}

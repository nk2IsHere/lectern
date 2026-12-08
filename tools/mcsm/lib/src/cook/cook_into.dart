import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_pack.dart' show episodeOrder;

/// Returns the folder [rel] of the overlay [dir] itself as a folder on disk,
/// for a step that reads files by path. It is the overlay's own folder when
/// that holds every file loose, else a temporary copy of those files, with
/// [only] the given subfolders. [done] deletes a copy.
({String path, void Function() done}) ownFolderOnDisk(
  String dir,
  String rel, {
  List<String>? only,
}) {
  final entries = [
    for (final sub in only ?? [''])
      ...overlayEntries(dir, sub.isEmpty ? rel : '$rel/$sub', recursive: true),
  ];
  if (!entries.any((e) => e.file?.packed ?? false)) {
    return (path: '$dir/$rel', done: () {});
  }
  final tmp = Directory.systemTemp.createTempSync('own').path;
  for (final e in entries) {
    final f = e.file;
    if (f == null) continue;
    File('$tmp/${e.rel}')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(f.bytes());
  }
  return (
    path: '$tmp/$rel',
    done: () => Directory(tmp).deleteSync(recursive: true),
  );
}

/// The paths under the folder [rel] of the overlay [dir] that its archives
/// hold, for a cook that writes that folder anew. With [name] only the
/// files whose name passes it.
List<String> packedUnder(
  String dir,
  String rel, {
  bool Function(String name)? name,
}) => [
  for (final e in overlayEntries(dir, rel, recursive: true))
    if ((e.file?.packed ?? false) &&
        (name == null || name(e.rel.substring(e.rel.lastIndexOf('/') + 1))))
      e.rel,
];

// alloc-cold: once per cook of a packed overlay.
/// Folds the files that a cook wrote loose into the packed overlay [dir].
/// Its cooked archive is written again in the order of first need, the
/// entries that stay copied with their packed bytes and the paths of
/// [replaced] that the cook did not write again left out. The data archive
/// is written again only when the cook wrote into it. Each archive is
/// written beside the old one and read back before it replaces it, and a
/// stop leaves the old one whole. Returns the count of entries.
int foldCook(String dir, Set<String> replaced) {
  SliceOverlays.forget(dir);
  final remove = {
    for (final p in replaced)
      if (!File('$dir/$p').existsSync()) p,
  };
  final n = packOverlay(
    dir,
    order: episodeOrder(dir),
    remove: remove,
    reorder: false,
    check: true,
  );
  SliceOverlays.forget(dir);
  return n;
}

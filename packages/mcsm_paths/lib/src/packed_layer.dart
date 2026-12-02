import 'dart:io';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'game_file.dart';

/// An overlay folder that holds its files in `<name>.zip` and its cooked
/// data, every path under `cooked/`, in `cooked.zip`, with loose files
/// beside them that are read over the archives' entries at the same path.
/// Either archive may be missing. Paths compare without case.
final class PackedLayer {
  PackedLayer._(this.dir, this.archive, this.cooked, this._loose);

  final String dir;

  /// The overlay's archive of its other files, or null.
  final Archive? archive;

  /// The archive of the overlay's `cooked/` folder, or null.
  final Archive? cooked;

  /// The loose files by lower-cased path, each to its path in the folder.
  final Map<String, String> _loose;

  /// The file that marks a folder as an overlay. It is not a game file.
  static const metadataFile = 'metadata.yml';

  static String archivePath(String dir) =>
      '$dir/${dir.substring(dir.lastIndexOf('/') + 1)}.zip';

  static String cookedPath(String dir) => '$dir/cooked.zip';

  /// Whether [rel] belongs in the cooked archive.
  static bool isCooked(String rel) =>
      rel.length > 7 && rel.substring(0, 7).toLowerCase() == 'cooked/';

  static final _open = <String, PackedLayer?>{};

  // alloc-cold: once per overlay folder.
  /// The packed layer of the folder [dir], or null for a folder overlay.
  static PackedLayer? at(String dir) => _open.putIfAbsent(dir, () {
    final zips = [archivePath(dir), cookedPath(dir)];
    final have = [for (final z in zips) File(z).existsSync()];
    if (!have[0] && !have[1]) return null;
    final own = {
      metadataFile,
      for (final z in zips) ...[
        z.substring(dir.length + 1),
        '${z.substring(dir.length + 1)}.new',
      ],
    };
    final loose = <String, String>{};
    for (final e in Directory(dir).listSync(recursive: true)) {
      if (e is! File) continue;
      final rel = e.path.substring(dir.length + 1);
      if (own.contains(rel)) continue;
      loose[rel.toLowerCase()] = rel;
    }
    return PackedLayer._(
      dir,
      have[0] ? Archive.open(zips[0]) : null,
      have[1] ? Archive.open(zips[1]) : null,
      loose,
    );
  });

  /// Whether the overlay folder [dir] holds an archive.
  static bool packedAt(String dir) =>
      File(archivePath(dir)).existsSync() || File(cookedPath(dir)).existsSync();

  // alloc-cold: once per overlay that a stack considers.
  /// Whether the overlay folder [dir] holds [rel], loose or in its archive.
  /// An archive not open yet is opened for the look and closed again.
  static bool holds(String dir, String rel) {
    if (_open[dir] case final pk?) return pk.file(rel) != null;
    if (File('$dir/$rel').existsSync()) return true;
    for (final zip in [archivePath(dir), cookedPath(dir)]) {
      if (!File(zip).existsSync()) continue;
      final a = Archive.open(zip);
      try {
        if (a.find(rel) != null) return true;
      } finally {
        a.close();
      }
    }
    return false;
  }

  /// Drops what was read of [dir] after its archive was written again.
  static void forget(String dir) => _open.remove(dir);

  // alloc-cold: a path looked up once.
  /// The file at [rel], a loose file first, or null.
  GameFile? file(String rel) {
    final loose = _loose[rel.toLowerCase()];
    if (loose != null) return GameFile.file('$dir/$loose');
    for (final a in [if (isCooked(rel)) cooked, archive]) {
      final i = a?.find(rel);
      if (i != null) return GameFile.packed(a!.path, a.handle, i, rel);
    }
    return null;
  }

  late final _tree = _Tree.of(this);

  /// Whether a file of the layer is in the folder [rel].
  bool hasFolder(String rel) =>
      _tree.files.containsKey(_key(rel)) ||
      _tree.folders.containsKey(_key(rel));

  // alloc-cold: a folder listed once.
  /// The entries of the folder [rel] as paths in the overlay, a folder with
  /// a null file. With [recursive] every file below it and its folders.
  Iterable<(String, GameFile?)> list(
    String rel, {
    bool recursive = false,
  }) sync* {
    final key = _key(rel);
    for (final f in _tree.folders[key] ?? const <String>[]) {
      yield (f, null);
      if (recursive) yield* list(f, recursive: true);
    }
    for (final f in _tree.files[key] ?? const <String>[]) {
      yield (f, file(f));
    }
  }

  // alloc-cold: once per tool run.
  /// Every file of the layer as a path in the overlay.
  Iterable<String> paths() => _tree.files.values.expand((f) => f);

  static String _key(String rel) {
    final r = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
    return r.toLowerCase();
  }
}

/// The folders of a packed layer, each folder's files and subfolders as
/// paths in the overlay, by the folder's lower-cased path. The root is ''.
final class _Tree {
  _Tree(this.files, this.folders);
  final Map<String, List<String>> files;
  final Map<String, List<String>> folders;

  // alloc-cold: once per packed layer that is listed.
  static _Tree of(PackedLayer l) {
    final files = <String, List<String>>{};
    final folders = <String, List<String>>{};
    final seen = <String>{};
    void add(String rel) {
      final cut = rel.lastIndexOf('/');
      final parent = cut < 0 ? '' : rel.substring(0, cut);
      final list = files.putIfAbsent(parent.toLowerCase(), () => []);
      if (seen.add(rel.toLowerCase())) list.add(rel);
      var folder = parent;
      while (folder.isNotEmpty) {
        final up = folder.lastIndexOf('/');
        final above = up < 0 ? '' : folder.substring(0, up);
        final subs = folders.putIfAbsent(above.toLowerCase(), () => []);
        if (!seen.add('${folder.toLowerCase()}/')) break;
        subs.add(folder);
        folder = above;
      }
    }

    l._loose.values.forEach(add);
    l.cooked?.names().forEach(add);
    l.archive?.names().forEach(add);
    return _Tree(files, folders);
  }
}

import 'dart:io';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'game_file.dart';

/// An overlay folder that holds its files in `<name>.zip`, with loose files
/// beside it that are read over the archive's entries at the same path.
/// Paths compare without case.
final class PackedLayer {
  PackedLayer._(this.dir, this.archive, this._loose);

  final String dir;
  final Archive archive;

  /// The loose files by lower-cased path, each to its path in the folder.
  final Map<String, String> _loose;

  /// The file that marks a folder as an overlay. It is not a game file.
  static const metadataFile = 'metadata.yml';

  static String archivePath(String dir) =>
      '$dir/${dir.substring(dir.lastIndexOf('/') + 1)}.zip';

  static final _open = <String, PackedLayer?>{};

  // alloc-cold: once per overlay folder.
  /// The packed layer of the folder [dir], or null for a folder overlay.
  static PackedLayer? at(String dir) => _open.putIfAbsent(dir, () {
    final zip = archivePath(dir);
    if (!File(zip).existsSync()) return null;
    final loose = <String, String>{};
    for (final e in Directory(dir).listSync(recursive: true)) {
      if (e is! File || e.path == zip) continue;
      final rel = e.path.substring(dir.length + 1);
      if (rel == metadataFile ||
          rel == '${zip.substring(dir.length + 1)}.new') {
        continue;
      }
      loose[rel.toLowerCase()] = rel;
    }
    return PackedLayer._(dir, Archive.open(zip), loose);
  });

  // alloc-cold: once per overlay that a stack considers.
  /// Whether the overlay folder [dir] holds [rel], loose or in its archive.
  /// An archive not open yet is opened for the look and closed again.
  static bool holds(String dir, String rel) {
    if (_open[dir] case final pk?) return pk.file(rel) != null;
    if (File('$dir/$rel').existsSync()) return true;
    final zip = archivePath(dir);
    if (!File(zip).existsSync()) return false;
    final a = Archive.open(zip);
    try {
      return a.find(rel) != null;
    } finally {
      a.close();
    }
  }

  /// Drops what was read of [dir] after its archive was written again.
  static void forget(String dir) => _open.remove(dir);

  // alloc-cold: a path looked up once.
  /// The file at [rel], a loose file first, or null.
  GameFile? file(String rel) {
    final loose = _loose[rel.toLowerCase()];
    if (loose != null) return GameFile.file('$dir/$loose');
    final i = archive.find(rel);
    if (i == null) return null;
    return GameFile.packed(archive.path, archive.handle, i, rel);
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
    l.archive.names().forEach(add);
    return _Tree(files, folders);
  }
}

import 'dart:io';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'game_file.dart';
import 'list_slashed.dart';
import 'slashed.dart';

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

  /// The archive of the overlay folder [dir] that holds its files other
  /// than the cooked ones, `<dir>/<name>.zip`. A folder that a tool writes
  /// beside an overlay, such as `ep202.next`, holds the archive of the
  /// overlay's name, the part before the dot. An overlay's name holds no
  /// dot.
  static String archivePath(String dir) {
    final d = slashed(dir);
    final base = baseNameOf(d), dot = base.indexOf('.');
    return '$d/${dot < 0 ? base : base.substring(0, dot)}.zip';
  }

  static String cookedPath(String dir) => '${slashed(dir)}/cooked.zip';

  /// Whether [rel] belongs in the cooked archive.
  static bool isCooked(String rel) =>
      rel.length > 7 && rel.substring(0, 7).toLowerCase() == 'cooked/';

  static final _open = <String, PackedLayer?>{};

  // alloc-cold: once per overlay folder.
  /// The packed layer of the folder [dir], or null for a folder overlay.
  static PackedLayer? at(String dir) =>
      _open.putIfAbsent(slashed(dir), () => _read(slashed(dir)));

  // alloc-cold: once per overlay folder.
  static PackedLayer? _read(String dir) {
    final zips = [archivePath(dir), cookedPath(dir)];
    final have = [for (final z in zips) File(z).existsSync()];
    if (!have[0] && !have[1]) return null;
    final own = {
      metadataFile,
      for (final z in zips) ...[
        z.substring(dir.length + 1),
        '${z.substring(dir.length + 1)}.new',
        '${z.substring(dir.length + 1)}.pack',
        '${z.substring(dir.length + 1)}.pack.new',
      ],
    };
    final loose = <String, String>{};
    for (final e in listSlashed(Directory(dir), recursive: true)) {
      if (e is! File) continue;
      final rel = e.path.substring(dir.length + 1);
      if (own.contains(rel)) continue;
      loose[rel.toLowerCase()] = rel;
    }
    return PackedLayer._(
      dir,
      have[0] ? _archive(zips[0]) : null,
      have[1] ? _archive(zips[1]) : null,
      loose,
    );
  }

  /// The archives that this isolate's layers opened, by path, each with
  /// the size and time of its file at the opening.
  static final _opened =
      <String, ({Archive archive, int size, DateTime time})>{};

  // alloc-cold: once per archive that a layer reads.
  /// The open archive at [zip], the one opened before while its file stays
  /// the same.
  static Archive _archive(String zip) {
    final stat = File(zip).statSync();
    if (_opened[zip] case final had?) {
      if (_same(had, stat)) return had.archive;
      had.archive.close();
    }
    final a = Archive.open(zip);
    _opened[zip] = (archive: a, size: stat.size, time: stat.modified);
    return a;
  }

  static bool _same(
    ({Archive archive, int size, DateTime time}) had,
    FileStat now,
  ) =>
      now.type == FileSystemEntityType.file &&
      now.size == had.size &&
      now.modified == had.time;

  /// Whether the overlay folder [dir] holds an archive.
  static bool packedAt(String dir) =>
      File(archivePath(dir)).existsSync() || File(cookedPath(dir)).existsSync();

  // alloc-cold: once per overlay that a stack considers.
  /// Whether the overlay folder [dir] holds [rel], loose or in its archive.
  /// An archive this isolate has not opened answers through the process's
  /// kept answers.
  static bool holds(String dir, String rel) {
    dir = slashed(dir);
    if (_open[dir] case final pk?) return pk.file(rel) != null;
    if (File('$dir/$rel').existsSync()) return true;
    return [
      if (isCooked(rel)) cookedPath(dir),
      archivePath(dir),
    ].any((z) => File(z).existsSync() && Archive.holds(z, rel));
  }

  // alloc-cold: once per overlay that a tool writes again.
  /// Drops what was read of [dir] after its files or archives were written
  /// again. Each archive that this isolate opened and whose file was
  /// replaced or deleted since is closed, the archives of [dir] and those
  /// of folders that no layer reads now, such as a remake's staged slice.
  /// The file's space is then free once no other opening holds it. A
  /// [GameFile] of a closed archive can not be read any more.
  static void forget(String dir) {
    _open.remove(slashed(dir));
    final gone = [
      for (final MapEntry(key: zip, value: had) in _opened.entries)
        if (!_open.containsKey(folderOf(zip)) &&
            !_same(had, File(zip).statSync()))
          zip,
    ];
    for (final zip in gone) {
      _opened.remove(zip)!.archive.close();
    }
  }

  // alloc-cold: once per archive that a tool replaces.
  /// Closes the archive at [zip] if this isolate's layers opened it and
  /// drops what was read of its folder, before a tool replaces or deletes
  /// the file. Windows replaces a file that a handle holds open only on some
  /// volumes. A [GameFile] of the archive can not be read any more.
  static void closeArchive(String zip) {
    _open.remove(folderOf(zip));
    _opened.remove(zip)?.archive.close();
  }

  // alloc-cold: once per folder that a tool renames.
  /// Closes every archive in the folder [dir] or below it that this
  /// isolate's layers opened and drops what was read of those folders. A
  /// [GameFile] of them can not be read any more.
  static void closeFolder(String dir) {
    final d = '${slashed(dir)}/';
    _open.removeWhere((k, _) => '$k/'.startsWith(d));
    for (final zip in [..._opened.keys]) {
      if (zip.startsWith(d)) _opened.remove(zip)!.archive.close();
    }
  }

  // alloc-cold: once per tool run.
  /// Drops what was read of every folder and closes every archive that this
  /// isolate's layers opened, its file kept or not. A [GameFile] of a layer
  /// can not be read any more.
  static void forgetAll() {
    _open.clear();
    for (final had in _opened.values) {
      had.archive.close();
    }
    _opened.clear();
  }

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

  // alloc-cold: a path looked up once.
  /// The path [rel] as the layer spells it, a loose file's first, or null.
  String? spelling(String rel) {
    final loose = _loose[rel.toLowerCase()];
    if (loose != null) return loose;
    for (final a in [if (isCooked(rel)) cooked, archive]) {
      final i = a?.find(rel);
      if (i != null) return a!.name(i);
    }
    return null;
  }

  late final _tree = _Tree.of(_loose.values);

  /// Whether a file of the layer is in the folder [rel].
  bool hasFolder(String rel) {
    final key = _key(rel);
    if (_tree.files.containsKey(key) || _tree.folders.containsKey(key)) {
      return true;
    }
    return _archives(key).any((a) => a.hasFolder(key));
  }

  /// The archives that may hold the folder of lower-cased path [key].
  Iterable<Archive> _archives(String key) sync* {
    final c = cooked;
    if (c != null && (key.isEmpty || key == 'cooked' || isCooked(key))) {
      yield c;
    }
    if (archive case final a?) yield a;
  }

  // alloc-cold: a folder listed once.
  /// The entries of the folder [rel] as paths in the overlay, a folder with
  /// a null file. With [recursive] every file below it and its folders.
  /// Loose files come first, then the cooked archive's, then the other
  /// archive's, each path once without case.
  Iterable<(String, GameFile?)> list(
    String rel, {
    bool recursive = false,
  }) sync* {
    final key = _key(rel);
    final folders = <String>[], seen = <String>{};
    final files = <(String, GameFile?)>[];
    for (final f in _tree.folders[key] ?? const <String>[]) {
      if (seen.add('${f.toLowerCase()}/')) folders.add(f);
    }
    for (final f in _tree.files[key] ?? const <String>[]) {
      if (seen.add(f.toLowerCase())) files.add((f, GameFile.file('$dir/$f')));
    }
    for (final a in _archives(key)) {
      for (final (:path, :entry) in a.list(key)) {
        final low = path.toLowerCase();
        if (!seen.add(entry == null ? '$low/' : low)) continue;
        if (entry == null) {
          folders.add(path);
        } else {
          files.add((path, GameFile.packed(a.path, a.handle, entry, path)));
        }
      }
    }
    for (final f in folders) {
      yield (f, null);
      if (recursive) yield* list(f, recursive: true);
    }
    yield* files;
  }

  // alloc-cold: once per tool run.
  /// Every file of the layer as a path in the overlay.
  Iterable<String> paths() sync* {
    final seen = <String>{};
    for (final p in [
      ..._loose.values,
      ...?cooked?.names(),
      ...?archive?.names(),
    ]) {
      if (seen.add(p.toLowerCase())) yield p;
    }
  }

  static String _key(String rel) {
    final r = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
    return r.toLowerCase();
  }
}

/// The folders of a packed layer's loose files, each folder's files and
/// subfolders as paths in the overlay, by the folder's lower-cased path.
/// The root is ''.
final class _Tree {
  _Tree(this.files, this.folders);
  final Map<String, List<String>> files;
  final Map<String, List<String>> folders;

  // alloc-cold: once per packed layer that is listed.
  static _Tree of(Iterable<String> paths) {
    final files = <String, List<String>>{};
    final folders = <String, List<String>>{};
    final seen = <String>{};
    for (final rel in paths) {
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
    return _Tree(files, folders);
  }
}

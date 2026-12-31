import 'dart:io';
import 'dart:typed_data';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'game_file.dart';
import 'list_slashed.dart';
import 'packed_layer.dart';
import 'replace_file.dart';
import 'slashed.dart';

/// Returns true for an entry [rel] that is stored without compression. The
/// mixer reads the audio by range and the manifest and the cooked agents
/// are mapped.
bool storedEntry(String rel) {
  final r = rel.toLowerCase();
  return r.startsWith('audio/') ||
      r == 'manifest.json' ||
      r == 'cooked/agents.json';
}

/// The source of one entry of an archive that a tool writes.
sealed class EntrySource {
  const EntrySource();

  /// Returns the source of the game file [f], its entry copied with its
  /// packed bytes or its file on disk.
  factory EntrySource.of(GameFile f) => f.packed
      ? EntryCopy(Archive.ofHandle(f.path, f.handle), f.entry)
      : EntryFile(f.path);
}

/// Entry [entry] of the open archive [archive], copied with its packed
/// bytes, its name and its time.
final class EntryCopy extends EntrySource {
  const EntryCopy(this.archive, this.entry);
  final Archive archive;
  final int entry;
}

/// The file at [path], with its time.
final class EntryFile extends EntrySource {
  const EntryFile(this.path);
  final String path;
}

/// [bytes] with [time] in seconds since 1970.
final class EntryBytes extends EntrySource {
  const EntryBytes(this.bytes, this.time);
  final List<int> bytes;
  final int time;
}

/// [paths] in the order of [order], then the rest by path. Each path comes
/// once. Paths compare without case and keep the spelling of [paths].
List<String> inNeedOrder(Iterable<String> paths, List<String> order) {
  final byKey = <String, String>{};
  for (final p in paths) {
    byKey.putIfAbsent(p.toLowerCase(), () => p);
  }
  final out = <String>[];
  for (final o in order) {
    if (byKey.remove(o.toLowerCase()) case final p?) out.add(p);
  }
  return out..addAll(byKey.values.toList()..sort());
}

// alloc-cold: a tool's write of one overlay.
/// Writes the archives of the overlay folder [dir] from [entries] in their
/// order. The paths under `cooked/` go into `cooked.zip` and the rest into
/// `<name>.zip`, with [name] the folder's own by default. An archive that gets
/// no entries is deleted. With [check] every entry is read back and
/// compared with its source.
void writeOverlayArchives(
  String dir,
  List<(String, EntrySource)> entries, {
  String? name,
  int level = 9,
  bool check = false,
  bool Function(String rel) store = storedEntry,
}) {
  dir = slashed(dir);
  final zips = [
    name == null ? PackedLayer.archivePath(dir) : '$dir/$name.zip',
    PackedLayer.cookedPath(dir),
  ];
  final made = <String?>[null, null];
  for (var z = 0; z < 2; z++) {
    final part = [
      for (final e in entries)
        if (PackedLayer.isCooked(e.$1) == (z == 1)) e,
    ];
    if (part.isNotEmpty) {
      made[z] = _writeArchive(
        zips[z],
        part,
        level: level,
        check: check,
        store: store,
      );
    }
  }
  _putInPlace(zips, made);
  PackedLayer.forget(dir);
}

// alloc-cold: a tool's write of one archive.
/// Writes [part] into `<zip>.pack` beside [zip] and returns its path. With
/// [check] every entry is read back first. A stop leaves [zip] whole.
String _writeArchive(
  String zip,
  List<(String, EntrySource)> part, {
  required int level,
  required bool check,
  required bool Function(String rel) store,
}) {
  final out = '$zip.pack';
  final w = ArchiveWriter(out, level: level, ordered: true);
  try {
    for (final (rel, source) in part) {
      switch (source) {
        case EntryCopy(:final archive, :final entry):
          w.copy(archive, entry);
        case EntryFile(:final path):
          w.addFile(rel, path, store: store(rel));
        case EntryBytes(:final bytes, :final time):
          w.addBytes(rel, bytes, time: time, store: store(rel));
      }
    }
    w.finish();
  } on Object {
    w.abort();
    rethrow;
  }
  if (!check) return out;
  try {
    _check(out, part);
  } on Object {
    File(out).deleteSync();
    rethrow;
  }
  return out;
}

// alloc-cold: once per overlay that a tool writes.
/// Puts each archive of [made], a written `<zip>.pack` or null, over its
/// path in [zips], and deletes the archive of a null. This isolate's
/// handles of the old archives are closed first. Call it after the last
/// read of an old archive.
void _putInPlace(List<String> zips, List<String?> made) {
  for (var z = 0; z < zips.length; z++) {
    PackedLayer.closeArchive(zips[z]);
    if (made[z] case final pack?) {
      replaceFile(pack, zips[z]);
    } else if (File(zips[z]).existsSync()) {
      File(zips[z]).deleteSync();
    }
  }
}

// alloc-cold: a tool's pack of one overlay.
/// Packs the overlay folder [dir] into `<name>.zip` and its `cooked/`
/// folder into `cooked.zip`, a folder overlay whole. A packed overlay's
/// loose files and the files of [add] by path, entries of other archives or
/// files on disk, replace the entries at their paths, the paths in [remove]
/// are left out and every other entry is copied with its packed bytes, as
/// an entry of [add] is. An archive whose entries all stay as they are, in
/// the same order, is not written again, and without [reorder] in any
/// order. The entries come in the order of [order], then by path. With
/// [check] every entry of a written archive is read back and compared with
/// its source. The folded loose files are deleted after the archives are in
/// place. Returns the count of entries.
int packOverlay(
  String dir, {
  List<String> order = const [],
  Set<String> remove = const {},
  Map<String, GameFile> add = const {},
  int level = 9,
  bool check = false,
  bool reorder = true,
  bool Function(String rel) store = storedEntry,
}) {
  dir = slashed(dir);
  if (!Directory(dir).existsSync()) {
    throw ArgumentError(
      'pack: there is no folder $dir. Nothing was converted into it.',
    );
  }
  final zips = [PackedLayer.archivePath(dir), PackedLayer.cookedPath(dir)];
  final olds = [
    for (final z in zips) File(z).existsSync() ? Archive.open(z) : null,
  ];
  try {
    final own = {
      PackedLayer.metadataFile,
      for (final z in zips) ...[
        z.substring(dir.length + 1),
        '${z.substring(dir.length + 1)}.new',
        '${z.substring(dir.length + 1)}.pack',
        '${z.substring(dir.length + 1)}.pack.new',
      ],
    };
    final loose = <String, String>{};
    for (final rel in overlayLooseFiles(dir, step: 'pack')) {
      if (own.contains(rel)) continue;
      if (loose.putIfAbsent(rel.toLowerCase(), () => rel) != rel) {
        throw StateError(
          'pack $dir: $rel and ${loose[rel.toLowerCase()]} differ only in '
          'case. Rename or delete one of them.',
        );
      }
    }
    final removed = {for (final r in remove) r.toLowerCase()};
    // Each path once, lower-cased, to its name and its source, a loose file
    // or an entry of an old archive.
    final sources = <String, (String, EntrySource)>{};
    for (final old in olds) {
      final names = old?.names() ?? const <String>[];
      for (var i = 0; i < names.length; i++) {
        final key = names[i].toLowerCase();
        if (!removed.contains(key)) {
          sources[key] = (names[i], EntryCopy(old!, i));
        }
      }
    }
    for (final MapEntry(:key, :value) in loose.entries) {
      if (!removed.contains(key)) {
        sources[key] = (value, EntryFile('$dir/$value'));
      }
    }
    for (final MapEntry(:key, :value) in add.entries) {
      sources[key.toLowerCase()] = (key, EntrySource.of(value));
    }
    final keys = inNeedOrder(sources.keys, order);
    final parts = [
      for (final cooked in [false, true])
        [
          for (final k in keys)
            if (PackedLayer.isCooked(k) == cooked) sources[k]!,
        ],
    ];
    // Both archives are written and read back before either replaces its
    // old one. The old ones are the sources of the entries that stay.
    final made = <String?>[null, null];
    final keep = [false, false];
    for (var z = 0; z < 2; z++) {
      final part = parts[z];
      if (part.isEmpty) continue;
      if (_unchanged(part, olds[z], reorder: reorder)) {
        keep[z] = true;
        continue;
      }
      made[z] = _writeArchive(
        zips[z],
        part,
        level: level,
        check: check,
        store: store,
      );
    }
    for (var z = 0; z < 2; z++) {
      if (keep[z]) continue;
      olds[z]?.close();
      olds[z] = null;
    }
    _putInPlace(
      [
        for (var z = 0; z < 2; z++)
          if (!keep[z]) zips[z],
      ],
      [
        for (var z = 0; z < 2; z++)
          if (!keep[z]) made[z],
      ],
    );
    for (final rel in loose.values) {
      File('$dir/$rel').deleteSync();
    }
    _dropEmptyFolders(Directory(dir));
    return keys.length;
  } finally {
    for (final old in olds) {
      old?.close();
    }
    PackedLayer.forget(dir);
  }
}

/// Whether the archive [old] holds the entries of [part], each from
/// itself, in that order or with [reorder] off in any order.
bool _unchanged(
  List<(String, EntrySource)> part,
  Archive? old, {
  required bool reorder,
}) {
  if (old == null || old.count != part.length) return false;
  for (var i = 0; i < part.length; i++) {
    if (part[i].$2 case EntryCopy(
      :final archive,
      :final entry,
    ) when identical(archive, old) && (!reorder || entry == i)) {
      continue;
    }
    return false;
  }
  return true;
}

// alloc-cold: a tool's check of one archive.
/// Reads every entry of [zip] back, which checks its CRC, and compares each
/// entry with its source, a copied entry with its old archive's.
void _check(String zip, List<(String, EntrySource)> part) {
  final a = Archive.open(zip);
  try {
    for (var i = 0; i < part.length; i++) {
      final got = a.read(i);
      final want = switch (part[i].$2) {
        EntryFile(:final path) => File(path).readAsBytesSync(),
        EntryBytes(:final bytes) => bytes,
        EntryCopy(:final archive, :final entry) => archive.read(entry),
      };
      if (!sameBytes(got, want)) {
        throw StateError(
          'pack: the entry ${part[i].$1} of $zip differs from its source. '
          'The source is kept.',
        );
      }
    }
  } finally {
    a.close();
  }
}

void _dropEmptyFolders(Directory d) {
  for (final e in listSlashed(d, followLinks: false)) {
    if (e is! Directory) continue;
    _dropEmptyFolders(e);
    if (e.listSync(followLinks: false).isEmpty) e.deleteSync();
  }
}

// alloc-cold: once per overlay that a tool packs, unpacks or balances.
/// The files of the overlay folder [dir] as paths in it, without following
/// links. A link to a file counts as a file. Throws a [StateError] that
/// names [step] for a link to a folder, whose files a pack would take and
/// then delete as the overlay's own.
List<String> overlayLooseFiles(String dir, {required String step}) {
  dir = slashed(dir);
  final out = <String>[];
  if (!Directory(dir).existsSync()) return out;
  for (final e in listSlashed(
    Directory(dir),
    recursive: true,
    followLinks: false,
  )) {
    final rel = e.path.substring(dir.length + 1);
    if (e is Link) {
      if (FileSystemEntity.isDirectorySync(e.path)) {
        throw StateError(
          '$step $dir: $rel is a link to the folder ${e.targetSync()}. An '
          'overlay holds no links to folders. Remove the link or copy the '
          'folder in its place.',
        );
      }
      out.add(rel);
    } else if (e is File) {
      out.add(rel);
    }
  }
  return out;
}

// alloc-cold: a tool's unpack of one overlay.
/// Writes the entries of the packed overlay [dir] at [paths] as loose files,
/// or every entry of both archives when [paths] is empty. An unpack of
/// every entry deletes the archives and leaves a folder overlay. Returns
/// the count of files written.
int unpackOverlay(String dir, {List<String> paths = const []}) {
  dir = slashed(dir);
  final zips = [
    for (final z in [PackedLayer.archivePath(dir), PackedLayer.cookedPath(dir)])
      if (File(z).existsSync()) z,
  ];
  if (zips.isEmpty) {
    throw StateError('unpack $dir: no archive there. The overlay is a folder.');
  }
  overlayLooseFiles(dir, step: 'unpack');
  final archives = [for (final z in zips) Archive.open(z)];
  var n = 0;
  try {
    final entries = <(Archive, int)>[];
    if (paths.isEmpty) {
      for (final a in archives) {
        for (var i = 0; i < a.count; i++) {
          entries.add((a, i));
        }
      }
    } else {
      for (final p in paths) {
        final found = [
          for (final a in archives)
            if (a.find(p) case final i?) (a, i),
        ];
        if (found.isEmpty) {
          throw StateError('unpack $dir: no archive has an entry $p.');
        }
        entries.add(found.first);
      }
    }
    final names = {for (final a in archives) a: a.names()};
    for (final (a, i) in entries) {
      final e = a.entry(i);
      final to = '$dir/${names[a]![i]}';
      // A new file renamed over the path replaces a link or a hard link
      // there and leaves the file it shared untouched.
      File('$to.unpack')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(a.read(i))
        ..setLastModifiedSync(
          DateTime.fromMillisecondsSinceEpoch(e.time * 1000, isUtc: true),
        );
      replaceFile('$to.unpack', to);
      n++;
    }
  } finally {
    for (final a in archives) {
      a.close();
    }
    PackedLayer.forget(dir);
  }
  if (paths.isEmpty) {
    for (final z in zips) {
      PackedLayer.closeArchive(z);
      File(z).deleteSync();
    }
  }
  return n;
}

/// A new packed overlay in the folder [dir], written entry by entry. Each
/// file goes into `<name>.zip` in the order it comes and is compressed on
/// [threads] threads while the caller goes on. A path that [staged] accepts
/// is written as a loose file of the
/// folder, for a later step that reads it or writes it again, and goes into
/// the archives at [finish]. A path written again after it went into the
/// archive is kept as a loose file and folded in at [finish] too.
final class OverlayWriter {
  OverlayWriter._(this.dir, this.staged, this._store, this._w);

  // alloc-cold: once per overlay that a tool writes.
  /// Starts the overlay in [dir], which must hold no files yet.
  factory OverlayWriter(
    String dir, {
    bool Function(String rel) staged = _none,
    int level = 9,
    bool Function(String rel) store = storedEntry,
    int? threads,
  }) {
    dir = slashed(dir);
    final d = Directory(dir)..createSync(recursive: true);
    if (d.listSync().isNotEmpty) {
      throw StateError(
        'write $dir: the folder is not empty. Delete it first or write a '
        'folder with --into=folder.',
      );
    }
    return OverlayWriter._(
      dir,
      staged,
      store,
      ArchiveWriter(
        PackedLayer.archivePath(dir),
        level: level,
        queued: true,
        threads: threads,
      ),
    );
  }

  final String dir;

  /// Whether the path [rel] is written as a loose file until [finish].
  final bool Function(String rel) staged;
  final bool Function(String rel) _store;
  final ArchiveWriter _w;

  /// The entries in the archive, lower-cased to their names.
  final _names = <String, String>{};

  /// The lower-cased paths written again after they went into the archive.
  final _again = <String>{};

  static bool _none(String rel) => false;

  // alloc-cold: a tool's write of one file.
  /// Writes [bytes] as the file [rel] of the overlay.
  void write(String rel, List<int> bytes) {
    final key = rel.toLowerCase();
    final had = _names[key];
    if (had == null && !staged(rel)) {
      _names[key] = rel;
      _w.addBytes(
        rel,
        bytes,
        time: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        store: _store(rel),
      );
      return;
    }
    if (had != null) _again.add(key);
    File('$dir/${had ?? rel}')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  }

  // alloc-cold: a tool's write of one file.
  /// Writes the game file [f] as the file [rel] of the overlay, an entry of
  /// an archive copied with its packed bytes when it has the name [rel].
  void copy(String rel, GameFile f) {
    final key = rel.toLowerCase();
    if (!f.packed || f.name != rel || _names.containsKey(key) || staged(rel)) {
      write(rel, f.bytes());
      return;
    }
    _names[key] = rel;
    _w.copy(Archive.ofHandle(f.path, f.handle), f.entry);
  }

  /// Whether the overlay holds the file [rel] so far.
  bool exists(String rel) =>
      _names.containsKey(rel.toLowerCase()) || File('$dir/$rel').existsSync();

  // alloc-cold: once per overlay that a tool writes.
  /// Puts the loose files into the archives, `manifest.json` last, and
  /// finishes them.
  void finish() {
    final own = {
      PackedLayer.metadataFile,
      '${PackedLayer.archivePath(dir).substring(dir.length + 1)}.new',
    };
    final loose = [
      for (final rel in overlayLooseFiles(dir, step: 'write'))
        if (!own.contains(rel)) rel,
    ]..sort();
    final last = loose.indexWhere((r) => r.toLowerCase() == 'manifest.json');
    if (last >= 0) loose.add(loose.removeAt(last));
    var later = false;
    for (final rel in loose) {
      final key = rel.toLowerCase();
      if (_again.contains(key) || PackedLayer.isCooked(rel)) {
        later = true;
        continue;
      }
      _w.addFile(rel, '$dir/$rel', store: _store(rel));
      _names[key] = rel;
      File('$dir/$rel').deleteSync();
    }
    _w.finish();
    _dropEmptyFolders(Directory(dir));
    PackedLayer.forget(dir);
    if (later) {
      packOverlay(dir, order: [..._names.values], reorder: false);
    }
  }

  /// Deletes the archive written so far. The loose files stay.
  void abort() => _w.abort();
}

/// Whether [a] and [b] hold the same bytes, compared eight at a time where
/// both are aligned for it: the read-back of a season's archive compares
/// gigabytes.
bool sameBytes(Uint8List a, List<int> b) {
  final n = a.length;
  if (n != b.length) return false;
  var k = 0;
  if (b is Uint8List && a.offsetInBytes % 8 == 0 && b.offsetInBytes % 8 == 0) {
    final words = n ~/ 8;
    final x = a.buffer.asUint64List(a.offsetInBytes, words);
    final y = b.buffer.asUint64List(b.offsetInBytes, words);
    for (var w = 0; w < words; w++) {
      if (x[w] != y[w]) return false;
    }
    k = words * 8;
  }
  for (; k < n; k++) {
    if (a[k] != b[k]) return false;
  }
  return true;
}

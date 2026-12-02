import 'dart:io';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'packed_layer.dart';

/// Returns true for an entry [rel] that is stored without compression. The
/// mixer reads the audio by range and the manifest and the cooked agents
/// are mapped.
bool storedEntry(String rel) {
  final r = rel.toLowerCase();
  return r.startsWith('audio/') ||
      r == 'manifest.json' ||
      r == 'cooked/agents.json';
}

// alloc-cold: a tool's pack of one overlay.
/// Packs the overlay folder [dir] into `<name>.zip`. A folder overlay is
/// packed whole. A packed overlay's loose files replace the archive's
/// entries at their paths, the paths in [remove] are left out and every
/// other entry is copied with its packed bytes. The entries come in the
/// order of [order], then by path. With [check] every entry is read back
/// and compared with its file. The folded loose files are deleted after
/// the archive is in place. Returns the count of entries.
int packOverlay(
  String dir, {
  List<String> order = const [],
  Set<String> remove = const {},
  int level = 9,
  bool check = false,
  bool Function(String rel) store = storedEntry,
}) {
  final zip = PackedLayer.archivePath(dir);
  final old = File(zip).existsSync() ? Archive.open(zip) : null;
  try {
    final loose = <String, String>{};
    for (final e in Directory(dir).listSync(recursive: true)) {
      if (e is! File || e.path == zip || e.path == '$zip.new') continue;
      final rel = e.path.substring(dir.length + 1);
      if (rel == PackedLayer.metadataFile) continue;
      if (loose.putIfAbsent(rel.toLowerCase(), () => rel) != rel) {
        throw StateError(
          'pack $dir: $rel and ${loose[rel.toLowerCase()]} differ only in '
          'case. Rename or delete one of them.',
        );
      }
    }
    final removed = {for (final r in remove) r.toLowerCase()};
    // Each path once, lower-cased, to its source: a loose file's path or an
    // entry of the old archive.
    final sources = <String, Object>{};
    final names = old?.names() ?? const <String>[];
    for (var i = 0; i < names.length; i++) {
      final key = names[i].toLowerCase();
      if (!removed.contains(key)) sources[key] = i;
    }
    for (final MapEntry(:key, :value) in loose.entries) {
      if (!removed.contains(key)) sources[key] = value;
    }
    final keys = <String>[];
    final placed = <String>{};
    for (final o in order) {
      final key = o.toLowerCase();
      if (sources.containsKey(key) && placed.add(key)) keys.add(key);
    }
    final rest = [
      for (final k in sources.keys)
        if (!placed.contains(k)) k,
    ]..sort();
    keys.addAll(rest);

    final w = ArchiveWriter(zip, level: level, ordered: true);
    try {
      for (final key in keys) {
        switch (sources[key]!) {
          case final int i:
            w.copy(old!, i);
          case final String rel:
            w.addFile(rel, '$dir/$rel', store: store(rel));
        }
      }
      w.finish();
    } on Object {
      w.abort();
      rethrow;
    }
    if (check) _check(zip, dir, loose);
    for (final rel in loose.values) {
      File('$dir/$rel').deleteSync();
    }
    _dropEmptyFolders(Directory(dir));
    return keys.length;
  } finally {
    old?.close();
    PackedLayer.forget(dir);
  }
}

// alloc-cold: a tool's check of one archive.
void _check(String zip, String dir, Map<String, String> loose) {
  final a = Archive.open(zip);
  try {
    final names = a.names();
    for (var i = 0; i < names.length; i++) {
      final got = a.read(i);
      final rel = loose[names[i].toLowerCase()];
      if (rel == null) continue;
      final want = File('$dir/$rel').readAsBytesSync();
      var same = got.length == want.length;
      for (var k = 0; same && k < want.length; k++) {
        same = got[k] == want[k];
      }
      if (!same) {
        throw StateError(
          'pack $dir: the entry ${names[i]} differs from its file. The '
          'loose file is kept.',
        );
      }
    }
  } finally {
    a.close();
  }
}

void _dropEmptyFolders(Directory d) {
  for (final e in d.listSync()) {
    if (e is! Directory) continue;
    _dropEmptyFolders(e);
    if (e.listSync().isEmpty) e.deleteSync();
  }
}

// alloc-cold: a tool's unpack of one overlay.
/// Writes the entries of the packed overlay [dir] at [paths] as loose files,
/// or every entry when [paths] is empty. An unpack of every entry deletes
/// the archive and leaves a folder overlay. Returns the count of files
/// written.
int unpackOverlay(String dir, {List<String> paths = const []}) {
  final zip = PackedLayer.archivePath(dir);
  if (!File(zip).existsSync()) {
    throw StateError('unpack $dir: no archive $zip. The overlay is a folder.');
  }
  final a = Archive.open(zip);
  var n = 0;
  try {
    final names = a.names();
    final List<int> entries;
    if (paths.isEmpty) {
      entries = [for (var i = 0; i < names.length; i++) i];
    } else {
      entries = [
        for (final p in paths)
          a.find(p) ??
              (throw StateError('unpack $dir: the archive has no entry $p.')),
      ];
    }
    for (final i in entries) {
      final e = a.entry(i);
      final f = File('$dir/${names[i]}')..parent.createSync(recursive: true);
      f
        ..writeAsBytesSync(a.read(i))
        ..setLastModifiedSync(
          DateTime.fromMillisecondsSinceEpoch(e.time * 1000, isUtc: true),
        );
      n++;
    }
  } finally {
    a.close();
    PackedLayer.forget(dir);
  }
  if (paths.isEmpty) File(zip).deleteSync();
  return n;
}

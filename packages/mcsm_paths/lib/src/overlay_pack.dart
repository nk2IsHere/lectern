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
/// Packs the overlay folder [dir] into `<name>.zip` and its `cooked/`
/// folder into `cooked.zip`. A folder overlay is packed whole. A packed
/// overlay's loose files replace the archives' entries at their paths, the
/// paths in [remove] are left out and every other entry is copied with its
/// packed bytes. An archive whose entries all stay as they are, in the same
/// order, is not written again. The entries come in the order of [order],
/// then by path. With [check] every entry of a written archive is read back
/// and compared with its file. The folded loose files are deleted after the
/// archives are in place. Returns the count of entries.
int packOverlay(
  String dir, {
  List<String> order = const [],
  Set<String> remove = const {},
  int level = 9,
  bool check = false,
  bool Function(String rel) store = storedEntry,
}) {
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
      ],
    };
    final loose = <String, String>{};
    for (final e in Directory(dir).listSync(recursive: true)) {
      if (e is! File) continue;
      final rel = e.path.substring(dir.length + 1);
      if (own.contains(rel)) continue;
      if (loose.putIfAbsent(rel.toLowerCase(), () => rel) != rel) {
        throw StateError(
          'pack $dir: $rel and ${loose[rel.toLowerCase()]} differ only in '
          'case. Rename or delete one of them.',
        );
      }
    }
    final removed = {for (final r in remove) r.toLowerCase()};
    // Each path once, lower-cased, to its source: a loose file's path or an
    // entry of an old archive.
    final sources = <String, Object>{};
    for (final old in olds) {
      final names = old?.names() ?? const <String>[];
      for (var i = 0; i < names.length; i++) {
        final key = names[i].toLowerCase();
        if (!removed.contains(key)) sources[key] = (old!, i);
      }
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

    final parts = [
      [
        for (final k in keys)
          if (!PackedLayer.isCooked(k)) k,
      ],
      [
        for (final k in keys)
          if (PackedLayer.isCooked(k)) k,
      ],
    ];
    for (var z = 0; z < 2; z++) {
      final part = parts[z];
      if (part.isEmpty) {
        if (olds[z] case final old?) {
          old.close();
          olds[z] = null;
          File(zips[z]).deleteSync();
        }
        continue;
      }
      if (_unchanged(part, sources, olds[z])) continue;
      final w = ArchiveWriter(zips[z], level: level, ordered: true);
      try {
        for (final key in part) {
          switch (sources[key]!) {
            case (final Archive a, final int i):
              w.copy(a, i);
            case final String rel:
              w.addFile(rel, '$dir/$rel', store: store(rel));
          }
        }
        w.finish();
      } on Object {
        w.abort();
        rethrow;
      }
      if (check) _check(zips[z], dir, loose);
    }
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

/// Whether the archive [old] holds the entries [keys] in that order, each
/// from itself.
bool _unchanged(List<String> keys, Map<String, Object> sources, Archive? old) {
  if (old == null || old.count != keys.length) return false;
  for (var i = 0; i < keys.length; i++) {
    if (sources[keys[i]] case (
      final Archive a,
      final int at,
    ) when identical(a, old) && at == i) {
      continue;
    }
    return false;
  }
  return true;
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
/// or every entry of both archives when [paths] is empty. An unpack of
/// every entry deletes the archives and leaves a folder overlay. Returns
/// the count of files written.
int unpackOverlay(String dir, {List<String> paths = const []}) {
  final zips = [
    for (final z in [PackedLayer.archivePath(dir), PackedLayer.cookedPath(dir)])
      if (File(z).existsSync()) z,
  ];
  if (zips.isEmpty) {
    throw StateError('unpack $dir: no archive there. The overlay is a folder.');
  }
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
      final f = File('$dir/${names[a]![i]}')
        ..parent.createSync(recursive: true);
      f
        ..writeAsBytesSync(a.read(i))
        ..setLastModifiedSync(
          DateTime.fromMillisecondsSinceEpoch(e.time * 1000, isUtc: true),
        );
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
      File(z).deleteSync();
    }
  }
  return n;
}

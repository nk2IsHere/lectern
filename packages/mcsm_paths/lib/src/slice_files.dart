import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:yaml/yaml.dart';

/// The overlays a slice is read through (the game folder's: each overlay a
/// folder `<game>/<name>/` described by its `metadata.yml`, all side by
/// side), first first: the enabled mods on it or on its base, the overlay itself, then
/// the overlay it sits on (`on:`), whose files it sees only as `sees:`
/// lists them. A folder without `metadata.yml` is a slice of its own.
final class SliceOverlays {
  SliceOverlays._(this.mods, this.own, this.base, this._sees);

  /// The enabled mods' folders over [own], in their order.
  final List<String> mods;

  /// The slice's own folder.
  final String own;

  /// The folder of the overlay it sits on, or null.
  final String? base;
  final _ListedFiles? _sees;

  /// The file in an overlay's folder that describes it.
  static const metadataFile = 'metadata.yml';

  static final _cache = <String, SliceOverlays>{};

  /// [slice]'s overlays, read once.
  // alloc-cold: once per slice.
  static SliceOverlays of(String slice) {
    final s = slice.endsWith('/')
        ? slice.substring(0, slice.length - 1)
        : slice;
    return _cache[s] ??= _read(s);
  }

  /// Drops what was read of [slice]: its overlay was put in place anew
  /// (a remake), so the next lookup reads it again.
  static void forget(String slice) => _cache.remove(
    slice.endsWith('/') ? slice.substring(0, slice.length - 1) : slice,
  );

  // alloc-cold: once per slice.
  static SliceOverlays _read(String s) {
    final meta = _yaml('$s/$metadataFile');
    if (meta == null) return SliceOverlays._(const [], s, null, null);
    final i = s.lastIndexOf('/');
    final game = i < 0 ? '.' : s.substring(0, i);
    final name = s.substring(i + 1);
    final on = _names(meta['on']);
    final base = on.isEmpty ? null : '$game/${on.first}';
    final mods = <(int, String, String)>[];
    for (final d in Directory(game).listSync().whereType<Directory>()) {
      final m = _yaml('${d.path}/$metadataFile');
      if (m == null || m['kind'] != 'mod' || m['enabled'] == false) continue;
      final targets = _names(m['on']);
      if (!targets.contains(name) &&
          !(on.isNotEmpty && targets.contains(on.first))) {
        continue;
      }
      final modName = d.path.substring(d.path.lastIndexOf('/') + 1);
      mods.add(((m['order'] as num?)?.toInt() ?? 0, modName, d.path));
    }
    // The higher order first, then by name.
    mods.sort(
      (a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2),
    );
    final sees = meta['sees'] as String?;
    return SliceOverlays._(
      [for (final m in mods) m.$3],
      s,
      base,
      base == null || sees == null ? null : _ListedFiles.read('$s/$sees'),
    );
  }

  static Map? _yaml(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    final y = loadYaml(f.readAsStringSync());
    return y is Map ? y : null;
  }

  static List<String> _names(Object? v) => switch (v) {
    final String s => [s],
    final List l => [for (final e in l) '$e'],
    _ => const [],
  };

  /// Whether the base's [rel] (a file, or a folder with [folder]) is in
  /// this overlay's sight: all of it without a `sees` list.
  bool sees(String rel, {bool folder = false}) =>
      _sees == null || _sees.has(rel, folder: folder);
}

// alloc-cold: a path looked up once per file (callers keep the answer).
/// [rel] in [slice] (a file or a folder): the first of its overlays that
/// has it (SliceOverlays: mods, the slice, its base as far as it sees);
/// the slice's own path when none has it. A slice of its own is the plain
/// path.
String sliceFile(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  final own = '${o.own}/$rel';
  if (o.base == null && o.mods.isEmpty) return own;
  for (final m in o.mods) {
    final p = '$m/$rel';
    if (FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound) return p;
  }
  if (FileSystemEntity.typeSync(own) != FileSystemEntityType.notFound) {
    return own;
  }
  if (o.base case final base?) {
    if (o.sees(rel) || o.sees(rel, folder: true)) return '$base/$rel';
  }
  return own;
}

// alloc-cold: a folder looked up once.
/// The folders that hold [rel] in [slice]'s overlays, the first first. The
/// base's holds other overlays' files too: [sliceListing] keeps to what the
/// slice sees.
List<String> sliceFolders(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  return [
    for (final d in [...o.mods, o.own, ?o.base])
      if (Directory('$d/$rel').existsSync()) '$d/$rel',
  ];
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] in [slice]'s overlays (recursive with
/// [recursive]), an earlier overlay's entry hiding a later one's at the
/// same path, the base's kept to what the slice sees. Each entry keeps its
/// own path.
List<FileSystemEntity> sliceListing(
  String slice,
  String rel, {
  bool recursive = false,
}) {
  final o = SliceOverlays.of(slice);
  final seen = <String>{};
  final out = <FileSystemEntity>[];
  for (final root in [...o.mods, o.own, ?o.base]) {
    final d = Directory('$root/$rel');
    if (!d.existsSync()) continue;
    final isBase = identical(root, o.base);
    for (final e in d.listSync(recursive: recursive)) {
      final path = e.path.substring(root.length + 1);
      if (isBase && !o.sees(path, folder: e is Directory)) continue;
      if (seen.add(path)) out.add(e);
    }
  }
  return out;
}

/// A list of paths, one a line (an episode's `sees` list), as sorted 64-bit
/// hashes of the paths and of their folders: about 1 MB for S2's largest
/// episode, where the text would be several.
final class _ListedFiles {
  _ListedFiles(this.files, this.folders);
  final Int64List files, folders;

  // alloc-cold: once per overlay.
  static _ListedFiles read(String path) {
    final f = File(path);
    if (!f.existsSync()) return _ListedFiles(Int64List(0), Int64List(0));
    final files = <int>[], folders = <int>{};
    for (final line in const LineSplitter().convert(f.readAsStringSync())) {
      if (line.isEmpty) continue;
      files.add(_hash(line));
      for (var i = line.indexOf('/'); i > 0; i = line.indexOf('/', i + 1)) {
        folders.add(_hash(line.substring(0, i)));
      }
    }
    return _ListedFiles(
      Int64List.fromList(files..sort()),
      Int64List.fromList(folders.toList()..sort()),
    );
  }

  bool has(String rel, {bool folder = false}) =>
      _find(folder ? folders : files, _hash(rel));

  static bool _find(Int64List sorted, int h) {
    var lo = 0, hi = sorted.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = sorted[mid];
      if (v == h) return true;
      if (v < h) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return false;
  }

  /// FNV-1a over the path's UTF-16 code units (64 bits).
  static int _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (var i = 0; i < s.length; i++) {
      h = (h ^ s.codeUnitAt(i)) * 0x100000001b3;
    }
    return h;
  }
}

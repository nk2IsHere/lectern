import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The season folder of [slice] when it is an episode of the game folder
/// (`converted/game/<season>/episodes/<episode>`): two levels up when its
/// parent is `episodes`; null for a slice folder of its own.
String? sliceSeason(String slice) {
  final s = slice.endsWith('/') ? slice.substring(0, slice.length - 1) : slice;
  final i = s.lastIndexOf('/');
  if (i < 0) return null;
  final parent = s.substring(0, i);
  final j = parent.lastIndexOf('/');
  if (parent.substring(j + 1) != 'episodes') return null;
  return j < 0 ? '.' : parent.substring(0, j);
}

// alloc-cold: a path looked up once per file (callers keep the answer).
/// [rel] in [slice] (a file or a folder): the episode's own where it has
/// one, else the season's when the episode's `files.txt` lists it (or a
/// file under it) (the episode's resource
/// sets over the shared ones, as the exe mounts them; a file of another
/// episode stays out of this one's sight). A slice folder of its own is the
/// plain path.
String sliceFile(String slice, String rel) {
  final season = sliceSeason(slice);
  if (season == null) return '$slice/$rel';
  final own = '$slice/$rel';
  if (FileSystemEntity.typeSync(own) != FileSystemEntityType.notFound) {
    return own;
  }
  final files = _EpisodeFiles.of(slice);
  return files.has(rel) || files.hasEntry(rel, folder: true)
      ? '$season/$rel'
      : own;
}

// alloc-cold: a folder looked up once.
/// The folders that hold [rel] of [slice], the episode's first: both an
/// episode's and its season's where they exist; the plain one otherwise.
/// The season's holds other episodes' files too: [sliceListing] keeps to
/// the episode's.
List<String> sliceFolders(String slice, String rel) {
  final season = sliceSeason(slice);
  if (season == null) return ['$slice/$rel'];
  return [
    for (final d in ['$slice/$rel', '$season/$rel'])
      if (Directory(d).existsSync()) d,
  ];
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] of [slice] (recursive with [recursive]): an
/// episode's own and the season's it lists, an entry of its own hiding the
/// season's at the same path. Each entry keeps its own path.
List<FileSystemEntity> sliceListing(
  String slice,
  String rel, {
  bool recursive = false,
}) {
  final season = sliceSeason(slice);
  if (season == null) {
    final d = Directory('$slice/$rel');
    return d.existsSync() ? d.listSync(recursive: recursive) : const [];
  }
  final files = _EpisodeFiles.of(slice);
  final seen = <String>{};
  final out = <FileSystemEntity>[];
  for (final (root, own) in [(slice, true), (season, false)]) {
    final d = Directory('$root/$rel');
    if (!d.existsSync()) continue;
    for (final e in d.listSync(recursive: recursive)) {
      final path = e.path.substring(root.length + 1);
      if (!own && !files.hasEntry(path, folder: e is Directory)) continue;
      if (seen.add(path)) out.add(e);
    }
  }
  return out;
}

/// An episode's `files.txt` (every path its slice holds, one a line) as
/// sorted 64-bit hashes of the paths and of their folders, read once.
final class _EpisodeFiles {
  _EpisodeFiles(this.files, this.folders);
  final Int64List files, folders;

  static final _cache = <String, _EpisodeFiles>{};

  static _EpisodeFiles of(String slice) =>
      _cache[slice] ??= _read('$slice/files.txt');

  // alloc-cold: once per episode.
  static _EpisodeFiles _read(String path) {
    final f = File(path);
    if (!f.existsSync()) return _EpisodeFiles(Int64List(0), Int64List(0));
    final files = <int>[], folders = <int>{};
    for (final line in const LineSplitter().convert(f.readAsStringSync())) {
      if (line.isEmpty) continue;
      files.add(_hash(line));
      for (var i = line.indexOf('/'); i > 0; i = line.indexOf('/', i + 1)) {
        folders.add(_hash(line.substring(0, i)));
      }
    }
    return _EpisodeFiles(
      Int64List.fromList(files..sort()),
      Int64List.fromList(folders.toList()..sort()),
    );
  }

  bool has(String rel) => _find(files, _hash(rel));

  bool hasEntry(String rel, {required bool folder}) =>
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

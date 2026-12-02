import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:yaml/yaml.dart';

import '../mcsm_paths.dart' show mcsmRepo;
import 'game_file.dart';
import 'packed_layer.dart';

/// The overlays a slice is read through, first first (the one-game-folder
/// spec in docs/superpowers/specs): the overlays applied on top of it (no
/// boot of their own, depending on anything in the stack, not turned off;
/// by `order`, then name), the overlay itself, then its `dependencies` to
/// any depth. A playable overlay (its own `manifest.json`) reads and lists
/// of its dependencies only the files its manifest says its slice holds:
/// GameApp.exe mounts only the episode's sets, and a season holds every
/// episode's files. A folder without `metadata.yml` is a slice of its own.
/// An overlay on top may be in another directory ([pointedFolder]); its
/// folder of an overlay's name applies on top of that overlay alone.
final class SliceOverlays {
  SliceOverlays._(this.own, this._layers, {required bool viewed})
    : _viewed = viewed;

  /// The slice's own folder.
  final String own;
  final List<_Layer> _layers;
  final bool _viewed;

  /// What the slice holds of its dependencies, read on the first lookup
  /// that needs it (an episode's asset list is several MB).
  late final _EpisodeView? _view = _viewed ? _EpisodeView.read(own) : null;

  /// The folders of the overlays applied on top, in their order.
  List<String> get mods => [
    for (final l in _layers)
      if (l.onTop) l.dir,
  ];

  /// The folders of the overlays the slice depends on, nearest first.
  List<String> get beneath => [
    for (final l in _layers)
      if (l.beneath) l.dir,
  ];

  /// The file in an overlay's folder that describes it.
  static const metadataFile = 'metadata.yml';

  /// The folder of a mod that holds its Dart packages, which are not files
  /// of the game.
  static const modPackages = 'packages';

  /// Whether the overlay [dir] has a boot of its own.
  static bool playable(String dir) =>
      File('$dir/manifest.json').existsSync() ||
      PackedLayer.holds(dir, 'manifest.json');

  static final _cache = <String, SliceOverlays>{};

  /// [slice]'s overlays, read once.
  // alloc-cold: once per slice.
  static SliceOverlays of(String slice) =>
      _cache[_trim(slice)] ??= _read(_trim(slice));

  /// Drops what was read of [slice]: its overlay was put in place anew
  /// (a remake), so the next lookup reads it again.
  static void forget(String slice) {
    _cache.remove(_trim(slice));
    PackedLayer.forget(_trim(slice));
  }

  static String _trim(String s) =>
      s.endsWith('/') ? s.substring(0, s.length - 1) : s;

  // alloc-cold: once per slice.
  static SliceOverlays _read(String s) {
    if (!File('$s/$metadataFile').existsSync()) {
      return SliceOverlays._(s, [_Layer(s, _Place.own)], viewed: false);
    }
    final i = s.lastIndexOf('/');
    final game = i < 0 ? '.' : s.substring(0, i);
    final layers = <_Layer>[];
    final names = <String>{};
    void walk(String dir, _Place place) {
      if (!names.add(_nameOf(dir))) return;
      layers.add(_Layer(dir, place));
      for (final d in dependenciesOf(_yaml('$dir/$metadataFile'))) {
        walk('$game/$d', _Place.beneath);
      }
    }

    walk(s, _Place.own);
    final onTop = <(int, String, String)>[];
    // A mod's folders with the name of an overlay of the game folder or of
    // one of its dependencies apply to that overlay alone. The mod's own
    // layer does not read them, nor its Dart packages.
    final lower = {modPackages, for (final n in names) n.toLowerCase()};
    for (final (name, dir) in _candidates(game)) {
      lower.add(name.toLowerCase());
      if (names.contains(name) || playable(dir)) continue;
      final m = _yaml('$dir/$metadataFile');
      if (m == null || m['enabled'] == false) continue;
      if (!dependenciesOf(m).any(names.contains)) continue;
      lower.addAll([for (final d in dependenciesOf(m)) d.toLowerCase()]);
      onTop.add(((m['order'] as num?)?.toInt() ?? 0, name, dir));
    }
    onTop.sort(
      (a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2),
    );
    return SliceOverlays._(s, [
      for (final m in onTop) ...[
        for (final n in names)
          if (Directory('${m.$3}/$n').existsSync())
            _Layer('${m.$3}/$n', _Place.onTop),
        _Layer(m.$3, _Place.onTop, hidden: lower),
      ],
      ...layers,
    ], viewed: layers.length > 1);
  }

  /// The repository that a pointer's relative `path:` starts from: the
  /// one of the running code, found from the working directory.
  static String? repo = mcsmRepo();

  /// Whether the game folder's pointers (`<name>.yml`, mods such as `ui`)
  /// apply. A test of the game as the slicer made it, without its mods,
  /// turns them off before it opens a slice.
  static bool pointers = true;

  /// The overlays of the game folder [game] by name: its folders, and the
  /// folders its pointers (`<name>.yml`) name, when they exist and are not
  /// turned off.
  static Iterable<(String, String)> _candidates(String game) sync* {
    for (final e in Directory(game).listSync()) {
      final name = _nameOf(e.path);
      if (e is Directory) {
        yield (name, e.path);
      } else if (pointers && e is File && name.endsWith('.yml')) {
        final dir = pointedFolder(e.path);
        if (dir != null) yield (name.substring(0, name.length - 4), dir);
      }
    }
  }

  // alloc-cold: once, when the About page reads the game folder.
  /// The overlays of the game folder [game] as the About page lists them:
  /// each one's name, whether a pointer names it (a mod of the repository),
  /// the commit of its last provenance step (an episode's) and the first
  /// line of its `metadata.yml`'s description and, for a packed overlay,
  /// the count of its loose files, by name.
  static List<({String name, bool mod, String? at, String note, int? loose})>
  listed(String game) {
    if (!Directory(game).existsSync()) return const [];
    final out = [
      for (final (name, dir) in _candidates(game))
        if (File('$dir/$metadataFile').existsSync())
          _listed(name, dir, mod: !dir.startsWith('$game/')),
    ];
    return out..sort((a, b) => a.name.compareTo(b.name));
  }

  static ({String name, bool mod, String? at, String note, int? loose}) _listed(
    String name,
    String dir, {
    required bool mod,
  }) {
    final f = File('$dir/$metadataFile');
    final steps = _yaml(f.path)?['provenance'];
    final at = steps is List && steps.isNotEmpty && steps.last is Map
        ? '${(steps.last as Map)['at'] ?? ''}'
        : null;
    // The description's first sentence, over the comment lines it takes,
    // without the name it starts with.
    final text = [
      for (final l in f.readAsLinesSync().takeWhile((l) => l.startsWith('#')))
        l.substring(1).trim(),
    ].join(' ').replaceFirst(RegExp(r'^[\w-]+:\s*'), '');
    final end = text.indexOf('. ');
    final note = end < 0 ? text : text.substring(0, end + 1);
    return (
      name: name,
      mod: mod,
      at: at == '' ? null : at,
      note: note,
      loose: _looseCount(dir),
    );
  }

  /// The count of loose files of the packed overlay [dir], null for a
  /// folder overlay. The archives are not opened.
  static int? _looseCount(String dir) {
    if (!PackedLayer.packedAt(dir)) return null;
    final own = {
      metadataFile,
      for (final z in [
        PackedLayer.archivePath(dir),
        PackedLayer.cookedPath(dir),
      ])
        z.substring(dir.length + 1),
    };
    return Directory(dir)
        .listSync(recursive: true)
        .where(
          (e) => e is File && !own.contains(e.path.substring(dir.length + 1)),
        )
        .length;
  }

  /// The folder that the pointer file [pointer] (`<name>.yml` in the game
  /// folder) names with `path:`, relative to [repo] or absolute. Null when
  /// the pointer says `enabled: false`, names none or names a missing one.
  static String? pointedFolder(String pointer) {
    final m = _yaml(pointer);
    if (m == null || m['enabled'] == false) return null;
    final p = m['path'];
    if (p is! String || p.isEmpty) return null;
    final base = repo;
    final dir = p.startsWith('/') || RegExp(r'^[A-Za-z]:[/\\]').hasMatch(p)
        ? p
        : base == null
        ? null
        : '$base/$p';
    return dir != null && Directory(dir).existsSync() ? dir : null;
  }

  /// The overlays a `metadata.yml` names under `dependencies:`.
  static List<String> dependenciesOf(Map? meta) =>
      switch (meta?['dependencies']) {
        final String s => [s],
        final List l => [for (final e in l) '$e'],
        _ => const [],
      };

  static String _nameOf(String dir) => dir.substring(dir.lastIndexOf('/') + 1);

  static Map? _yaml(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    final y = loadYaml(f.readAsStringSync());
    return y is Map ? y : null;
  }

  /// Whether an entry found at [rel] in [l] is the slice's: its own and
  /// what lies on top always, a dependency's as far as the slice holds it.
  bool _reads(_Layer l, String rel, {required bool folder}) {
    if (l.hidden case final h? when h.contains(_top(rel))) return false;
    return !l.beneath || _view == null || _view.holds(rel, folder: folder);
  }

  static String _top(String rel) {
    final i = rel.indexOf('/');
    return (i < 0 ? rel : rel.substring(0, i)).toLowerCase();
  }

  /// Whether an entry at [rel] of [l] belongs in the slice's listings: an
  /// overlay's description never does, a dependency's entry as the slice
  /// holds it.
  bool _lists(_Layer l, String rel, {required bool folder}) {
    if (rel == metadataFile) return false;
    return _reads(l, rel, folder: folder);
  }
}

enum _Place { onTop, own, beneath }

/// One overlay of a slice's stack.
final class _Layer {
  const _Layer(this.dir, this.place, {this.hidden});
  final String dir;
  final _Place place;

  /// The lower-cased first folders of paths this layer does not read: a
  /// mod's folders that apply to one overlay of the stack.
  final Set<String>? hidden;
  bool get onTop => place == _Place.onTop;
  PackedLayer? get packed => PackedLayer.at(dir);
  bool get beneath => place == _Place.beneath;
}

/// What a playable overlay's manifest says of its view: the paths its slice
/// holds (its assets' outputs).
final class _EpisodeView {
  _EpisodeView(this._held);
  final _PathSet _held;

  // alloc-cold: once per slice.
  static _EpisodeView? read(String slice) {
    // An episode of the game folder lists its assets in assets.json; a
    // slice's manifest holds them (its last keys).
    final List assets;
    final listed = overlayGameFile(slice, 'assets.json');
    if (listed != null) {
      assets = jsonDecode(listed.readAsString()) as List;
    } else {
      final f = overlayGameFile(slice, 'manifest.json');
      if (f == null) return null;
      assets = _tail(f.bytes())['assets'] as List? ?? const [];
    }
    return _EpisodeView(
      _PathSet([
        for (final a in assets.cast<Map>())
          for (final o in (a['outputs'] as List? ?? const [])) '$o',
      ]),
    );
  }

  /// The manifest's last keys (`assets`, `references`, `unresolved`; the
  /// slicer writes them last), decoded without the agents and scenes before
  /// them: a third of S2's largest, 0.1 s where the whole takes 0.4 s.
  static Map _tail(Uint8List bytes) {
    const key = '\n "assets": ';
    final at = _indexOf(bytes, utf8.encode(key));
    if (at < 0) return jsonDecode(utf8.decode(bytes)) as Map;
    return jsonDecode('{${utf8.decode(Uint8List.sublistView(bytes, at + 1))}')
        as Map;
  }

  static int _indexOf(Uint8List hay, List<int> needle) {
    outer:
    for (var i = 0; i + needle.length <= hay.length; i++) {
      for (var k = 0; k < needle.length; k++) {
        if (hay[i + k] != needle[k]) continue outer;
      }
      return i;
    }
    return -1;
  }

  /// Whether the slice holds [rel] (a file, or with [folder] a folder of
  /// one).
  bool holds(String rel, {required bool folder}) =>
      _held.has(rel, folder: folder);
}

// alloc-cold: a path looked up once per file (callers keep the answer).
/// [rel] in [slice] (a file or a folder): the first of its overlays that
/// has it for the slice (SliceOverlays); the slice's own path when none
/// has it. A slice of its own is the plain path.
String sliceFile(String slice, String rel) => _slicePath(slice, rel, false);

// alloc-cold: a path looked up once per file (callers keep the answer).
/// [rel] in [slice] as [sliceFile] finds it, of either form: the path that
/// a file or a folder of a packed overlay would have in the overlay's
/// folder. A reader that reads by path finds an archive's entry at that
/// path through [diskGameFile].
String sliceDiskPath(String slice, String rel) => _slicePath(slice, rel, true);

String _slicePath(String slice, String rel, bool packed) {
  final o = SliceOverlays.of(slice);
  final own = '${o.own}/$rel';
  if (o._layers.length == 1) return own;
  for (final l in o._layers) {
    if (l.packed case final pk?) {
      final f = pk.file(rel);
      if (f != null) {
        if (!o._reads(l, rel, folder: false)) continue;
        if (!f.packed) return f.path;
        if (packed) return f.diskPath;
        throw _packedError(rel, l.dir);
      }
      if (pk.hasFolder(rel) && o._reads(l, rel, folder: true)) {
        if (packed) return '${l.dir}/$rel';
        throw _packedError(rel, l.dir);
      }
      continue;
    }
    final p = l.dir == o.own ? own : '${l.dir}/$rel';
    final t = FileSystemEntity.typeSync(p);
    if (t == FileSystemEntityType.notFound) continue;
    if (o._reads(l, rel, folder: t == FileSystemEntityType.directory)) {
      return p;
    }
  }
  // Telltale's resource names ignore case, and a few of the game's names
  // spell a file otherwise (Ep103's `obj_TNTSuper` for `obj_TNTsuper.glb`,
  // S2's `obj_bannerJesseConBig`): a volume that keeps case (Linux) finds
  // them by the folder's listing, as macOS and Windows find them by name.
  if (_namesKeepCase) return sliceFileByCase(slice, rel) ?? own;
  return own;
}

final _namesKeepCase = !Platform.isMacOS && !Platform.isWindows;

// alloc-cold: a name that missed, on a volume that keeps case.
/// [rel] in [slice]'s overlays by a name that differs from its file's only
/// in case, or null; each folder listed once.
String? sliceFileByCase(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  for (final l in o._layers) {
    if (l.packed != null) continue;
    if (_byCaseIn(o, l, rel) case final p?) return p;
  }
  return null;
}

/// [rel] in the folder layer [l] by a name that differs only in case, or
/// null.
String? _byCaseIn(SliceOverlays o, _Layer l, String rel) {
  final cut = rel.lastIndexOf('/');
  final folder = cut < 0 ? '' : rel.substring(0, cut);
  final name = rel.substring(cut + 1).toLowerCase();
  final dir = folder.isEmpty ? l.dir : '${l.dir}/$folder';
  final byLower = _folderNames[dir] ??= _namesOf(dir);
  final found = byLower[name];
  if (found == null) return null;
  final actual = folder.isEmpty ? found : '$folder/$found';
  final p = '${l.dir}/$actual';
  final t = FileSystemEntity.typeSync(p);
  return o._reads(l, actual, folder: t == FileSystemEntityType.directory)
      ? p
      : null;
}

// alloc-cold: once per name that a caller keeps.
/// The path [rel] of a file in [slice]'s overlays as its overlay spells it,
/// which may differ from [rel] in case, or null when none holds it.
String? sliceSpelling(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  final cut = rel.lastIndexOf('/');
  final folder = cut < 0 ? '' : rel.substring(0, cut);
  final lower = rel.toLowerCase();
  for (final l in o._layers) {
    final pk = l.packed;
    if (pk == null) {
      final p = _byCaseIn(o, l, rel);
      if (p != null) return p.substring(l.dir.length + 1);
      continue;
    }
    for (final (path, file) in pk.list(folder)) {
      if (file == null || path.toLowerCase() != lower) continue;
      if (o._reads(l, path, folder: false)) return path;
    }
  }
  return null;
}

final _folderNames = <String, Map<String, String>>{};

// alloc-cold: once per folder that a name missed in.
Map<String, String> _namesOf(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const {};
  return {
    for (final e in d.listSync())
      if (e.path.substring(e.path.lastIndexOf('/') + 1) case final n)
        n.toLowerCase(): n,
  };
}

StateError _packedError(String rel, String dir) => StateError(
  '$rel is in the archive of $dir and has no path of its own. Read it with '
  'sliceGameFile or list it with sliceEntries.',
);

// alloc-cold: a path looked up once.
/// The file [rel] of the overlay folder [dir] itself, of either form, or
/// null.
GameFile? overlayGameFile(String dir, String rel) {
  if (PackedLayer.at(dir) case final pk?) return pk.file(rel);
  final f = File('$dir/$rel');
  return f.existsSync() ? GameFile.file(f.path) : null;
}

// alloc-cold: a path looked up once.
/// The file at [path] on disk, or the entry of a packed overlay's archive
/// at the path it would have in the overlay's folder ([GameFile.diskPath]),
/// or null.
GameFile? diskGameFile(String path) {
  if (FileSystemEntity.typeSync(path) == FileSystemEntityType.file) {
    return GameFile.file(path);
  }
  for (var cut = path.lastIndexOf('/'); cut > 0;) {
    final dir = path.substring(0, cut);
    if (PackedLayer.at(dir) case final pk?) {
      return pk.file(path.substring(cut + 1));
    }
    if (File('$dir/${SliceOverlays.metadataFile}').existsSync()) return null;
    cut = path.lastIndexOf('/', cut - 1);
  }
  return null;
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] of the overlay folder [dir] itself, of
/// either form, as [sliceEntries] gives them. A packed overlay lists its
/// loose files first, then its archive's entries in the archive's order.
List<({String rel, GameFile? file})> overlayEntries(
  String dir,
  String rel, {
  bool recursive = false,
}) {
  if (PackedLayer.at(dir) case final pk?) {
    return [
      for (final (path, file) in pk.list(rel, recursive: recursive))
        (rel: path, file: file),
    ];
  }
  final d = Directory(rel.isEmpty ? dir : '$dir/$rel');
  if (!d.existsSync()) return const [];
  return [
    for (final e in d.listSync(recursive: recursive))
      (
        rel: e.path.substring(dir.length + 1),
        file: e is File ? GameFile.file(e.path) : null,
      ),
  ];
}

// alloc-cold: a path looked up once per file (callers keep the answer).
/// The file [rel] of [slice] in the first of its overlays that has it for
/// the slice (SliceOverlays), a loose file of a packed overlay before its
/// archive's entry. Null when none has it.
GameFile? sliceGameFile(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  for (final l in o._layers) {
    if (l.packed case final pk?) {
      final f = pk.file(rel);
      if (f != null && o._reads(l, rel, folder: false)) return f;
      continue;
    }
    final p = '${l.dir}/$rel';
    if (FileSystemEntity.typeSync(p) != FileSystemEntityType.file) continue;
    if (o._reads(l, rel, folder: false)) return GameFile.file(p);
  }
  if (_namesKeepCase) {
    final p = sliceFileByCase(slice, rel);
    if (p != null && File(p).existsSync()) return GameFile.file(p);
  }
  return null;
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] in [slice]'s overlays of either form, as
/// [sliceListing] gives them. Each has its path in the overlay and its
/// file, a folder a null file.
List<({String rel, GameFile? file})> sliceEntries(
  String slice,
  String rel, {
  bool recursive = false,
  bool mods = true,
}) {
  final o = SliceOverlays.of(slice);
  final seen = <String>{};
  final out = <({String rel, GameFile? file})>[];
  for (final l in o._layers) {
    if (!mods && l.onTop) continue;
    final Iterable<(String, GameFile?)> found;
    if (l.packed case final pk?) {
      found = pk.list(rel, recursive: recursive);
    } else {
      final d = Directory('${l.dir}/$rel');
      if (!d.existsSync()) continue;
      found = [
        for (final e in d.listSync(recursive: recursive))
          (
            e.path.substring(l.dir.length + 1),
            e is File ? GameFile.file(e.path) : null,
          ),
      ];
    }
    for (final (path, file) in found) {
      if (!o._lists(l, path, folder: file == null)) continue;
      if (seen.add(path.toLowerCase())) out.add((rel: path, file: file));
    }
  }
  return out;
}

// alloc-cold: a folder looked up once.
/// Returns true when a folder [rel] of one of [slice]'s overlays holds a
/// file of the slice.
bool sliceHasFolder(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  for (final l in o._layers) {
    final has =
        l.packed?.hasFolder(rel) ?? Directory('${l.dir}/$rel').existsSync();
    if (has && o._reads(l, rel, folder: true)) return true;
  }
  return false;
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The files of folder [rel] in [slice]'s overlays as [sliceEntries] gives
/// them, without the folders.
List<GameFile> sliceFiles(
  String slice,
  String rel, {
  bool recursive = false,
  bool mods = true,
}) => [
  for (final e in sliceEntries(slice, rel, recursive: recursive, mods: mods))
    ?e.file,
];

// alloc-cold: a folder looked up once.
/// The folders that hold [rel] in [slice]'s overlays, the first first. A
/// dependency's holds other overlays' files too: [sliceListing] keeps to
/// the slice's.
List<String> sliceFolders(String slice, String rel) => [
  for (final l in SliceOverlays.of(slice)._layers)
    if (l.packed?.hasFolder(rel) ?? false)
      throw _packedError(rel, l.dir)
    else if (Directory('${l.dir}/$rel').existsSync())
      '${l.dir}/$rel',
];

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] in [slice]'s overlays (recursive with
/// [recursive]), an earlier overlay's entry hiding a later one's at the
/// same path, a dependency's kept to what the slice holds
/// (SliceOverlays). Each entry keeps its own path. Without [mods] the
/// overlays on top are left out: the files as the game shipped them.
List<FileSystemEntity> sliceListing(
  String slice,
  String rel, {
  bool recursive = false,
  bool mods = true,
}) {
  final o = SliceOverlays.of(slice);
  final seen = <String>{};
  final out = <FileSystemEntity>[];
  for (final l in o._layers) {
    if (!mods && l.onTop) continue;
    if (l.packed?.hasFolder(rel) ?? false) throw _packedError(rel, l.dir);
    final d = Directory('${l.dir}/$rel');
    if (!d.existsSync()) continue;
    for (final e in d.listSync(recursive: recursive)) {
      final path = e.path.substring(l.dir.length + 1);
      if (!o._lists(l, path, folder: e is Directory)) continue;
      if (seen.add(path.toLowerCase())) out.add(e);
    }
  }
  return out;
}

/// A set of paths and their folders, compared without case, as sorted
/// 64-bit hashes: about 1 MB for S2's largest episode, where the text
/// would be several.
final class _PathSet {
  // alloc-cold: once per slice.
  factory _PathSet(Iterable<String> paths) {
    final files = <int>[], folders = <int>{};
    for (final raw in paths) {
      final p = raw.toLowerCase();
      files.add(_hash(p));
      for (var i = p.indexOf('/'); i > 0; i = p.indexOf('/', i + 1)) {
        folders.add(_hash(p.substring(0, i)));
      }
    }
    return _PathSet._(
      Int64List.fromList(files..sort()),
      Int64List.fromList(folders.toList()..sort()),
    );
  }
  _PathSet._(this.files, this.folders);
  final Int64List files, folders;

  bool has(String rel, {bool folder = false}) =>
      _find(folder ? folders : files, _hash(rel.toLowerCase()));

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

// alloc-cold: once per tool run.
/// Every file [slice] holds (its whole view: [sliceListing] of every
/// folder), as paths under it, sorted.
List<String> slicePaths(String slice) {
  final o = SliceOverlays.of(slice);
  final seen = <String, String>{};
  for (final l in o._layers) {
    if (l.packed case final pk?) {
      for (final path in pk.paths()) {
        if (!o._lists(l, path, folder: false)) continue;
        seen.putIfAbsent(path.toLowerCase(), () => path);
      }
      continue;
    }
    if (!Directory(l.dir).existsSync()) continue;
    for (final e in Directory(l.dir).listSync(recursive: true)) {
      if (e is! File) continue;
      final path = e.path.substring(l.dir.length + 1);
      if (!o._lists(l, path, folder: false)) continue;
      seen.putIfAbsent(path.toLowerCase(), () => path);
    }
  }
  return seen.values.toList()..sort();
}

/// The slicer's records that live in an episode's `manifest.json`, by the
/// file the slicer first writes each to and the manifest key that holds it:
/// the resource sets as this boot mounts them, the exe's Lua engine names,
/// the names of the symbols the records hold, and the clip census. An
/// episode's folder holds its manifest and its assets (the one-game-folder
/// spec in docs/superpowers/specs).
const manifestRecords = {
  'resource_sets.json': 'resourceSets',
  'engine_api.json': 'engineApi',
  'symbols.json': 'symbols',
  'audit.json': 'audit',
};

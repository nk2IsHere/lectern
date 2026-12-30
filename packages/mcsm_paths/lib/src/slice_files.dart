import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:yaml/yaml.dart';

import '../mcsm_paths.dart' show mcsmRoot;
import 'asset_outputs.dart';
import 'declaration_files.dart' show declarationSubjects;
import 'game_file.dart';
import 'game_format.dart' show baseRecordFile;
import 'list_slashed.dart';
import 'mod_borrows.dart';
import 'mod_restores.dart';
import 'packed_layer.dart';
import 'player_mods.dart';
import 'slashed.dart';

part 'slice_seed.dart';

/// The overlays a slice is read through, first first (the one-game-folder
/// spec in docs/superpowers/specs): the overlays applied on top of it (no
/// boot of their own, depending on anything in the stack, not turned off;
/// by `order`, then name), the overlay itself, then its `dependencies` to
/// any depth. A playable overlay (its own `manifest.json`) reads and lists
/// of its dependencies only the files its manifest says its slice holds:
/// GameApp.exe mounts only the episode's sets, and a season holds every
/// episode's files. A folder without `metadata.yml` is a slice of its own.
/// An overlay on top may be in another directory ([pointedFolder]); its
/// folder of an overlay's name applies on top of that overlay alone. The
/// prepared textures of the player's mods ([PlayerMods]) go on top of all
/// others, the files that they restore or borrow beneath all others.
final class SliceOverlays {
  SliceOverlays._(
    this.own,
    this._layers, {
    required bool viewed,
    _EpisodeView? view,
  }) : _viewed = viewed,
       _viewRead = view;

  /// The slice's own folder.
  final String own;
  final List<_Layer> _layers;
  final bool _viewed;
  _EpisodeView? _viewRead;
  SliceSeed? _seed;

  /// What the slice holds of its dependencies, read on the first lookup
  /// that needs it (an episode's asset list is several MB).
  _EpisodeView? get _view =>
      _viewRead ??= _viewed ? _EpisodeView.read(own) : null;

  /// The folders of the overlays applied on top, in their order.
  List<String> get mods => [
    for (final l in _layers)
      if (l.onTop) l.dir,
  ];

  /// The folders of the prepared textures of the player's texture packs, the
  /// first winning.
  List<String> get packs => [
    for (final l in _layers)
      if (l.onTop && l.only != null) l.dir,
  ];

  // alloc-cold: once per session.
  /// The textures of other episodes that the player's mods put in the place of
  /// the slice's own, each with its name in the slice and its file. One with
  /// the bytes of the slice's own is left out.
  Iterable<(String, GameFile)> get lentTextures sync* {
    final seen = <String>{};
    for (final l in _layers) {
      if (l.place != _Place.over) continue;
      for (final rel in l.only!) {
        final file = _anyCase(l.dir, rel);
        if (file == null || !seen.add(rel)) continue;
        for (final own in _layers) {
          if (own.place != _Place.own && !own.dependency) continue;
          final had = _anyCase(own.dir, rel);
          if (had == null || !_reads(own, rel, folder: false)) continue;
          final same =
              had == file ||
              had.crc != null &&
                  had.crc == file.crc &&
                  had.length == file.length;
          if (!same) {
            final name = baseNameOf(own.packed?.spelling(rel) ?? had.path);
            yield (name.substring(0, name.lastIndexOf('.')), file);
          }
          break;
        }
      }
    }
  }

  /// The folders of the overlays the slice depends on, nearest first.
  List<String> get beneath => [
    for (final l in _layers)
      if (l.dependency) l.dir,
  ];

  /// The names of the slice and of the overlays it depends on, nearest
  /// first. Empty for a slice of its own, which takes no mods.
  Set<String> get stackNames => {
    if (_viewed || File('$own/$metadataFile').existsSync())
      for (final l in _layers)
        if (l.place == _Place.own || l.dependency) _nameOf(l.dir),
  };

  // alloc-cold: once per slice.
  /// What the player's mods borrow for the slice from other episodes, each
  /// with the folders of that episode's overlays, nearest first.
  List<(Borrow, List<String>)> get borrows {
    final names = stackNames;
    return [
      for (final b in PlayerMods.borrowsOver(names))
        (b, _lenders(own, names, b.from)),
    ];
  }

  /// The folders of the overlays of the episode [from], nearest first, for a
  /// slice [own] with the stack [names]. The half for the slice's Jesse comes
  /// first. Empty for an episode that the game folder lacks.
  static List<String> _lenders(String own, Set<String> names, String from) {
    final game = folderOf(own), name = _nameOf(own);
    final base = names.where((n) => name.startsWith('${n}_')).firstOrNull;
    final half = base == null ? '' : name.substring(base.length);
    final out = <String>[];
    void walk(String dir) {
      if (out.contains(dir) || !File('$dir/$metadataFile').existsSync()) return;
      out.add(dir);
      for (final d in dependenciesOf(metadataOf(dir))) {
        walk('$game/$d');
      }
    }

    walk('$game/$from$half');
    if (half.isNotEmpty) walk('$game/$from');
    return out;
  }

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
    final s = _trim(slice);
    _cache.remove(s);
    _views.remove(s);
    PackedLayer.forget(s);
    _folderNames.removeWhere((dir, _) => dir == s || dir.startsWith('$s/'));
  }

  /// Drops what was read of every slice and closes every archive that this
  /// isolate's layers opened ([PackedLayer.forgetAll]).
  static void forgetAll() {
    _cache.clear();
    _views.clear();
    _folderNames.clear();
    PackedLayer.forgetAll();
  }

  /// The views of the slices that [forgetMods] dropped. A mod does not
  /// change them.
  static final _views = <String, _EpisodeView>{};

  /// Drops the stack of every slice after a change of the player's mods.
  /// The next lookup reads the mods again.
  static void forgetMods() {
    for (final o in _cache.values) {
      if (o._viewRead case final v?) _views[o.own] = v;
    }
    _cache.clear();
    _folderNames.clear();
  }

  static String _trim(String s) => slashed(s);

  // alloc-cold: once per slice.
  static SliceOverlays _read(String s) {
    if (!File('$s/$metadataFile').existsSync()) {
      return SliceOverlays._(s, [_Layer(s, _Place.own)], viewed: false);
    }
    final game = folderOf(s);
    final layers = <_Layer>[];
    final names = <String>{};
    void walk(String dir, _Place place) {
      if (!names.add(_nameOf(dir))) return;
      layers.add(_Layer(dir, place));
      for (final d in dependenciesOf(_yaml('$dir/$metadataFile'))) {
        // The base that the slice's layer was split from holds a part of
        // the slice's own files.
        final split = place == _Place.own && isBase('$game/$d');
        walk('$game/$d', split ? _Place.base : _Place.beneath);
      }
    }

    walk(s, _Place.own);
    final onTop = <(int, String, String)>[];
    // A mod's folders with the name of an overlay of the game folder or of
    // one of its dependencies apply to that overlay alone. The mod's own
    // layer does not read them, nor its Dart packages and its declarations.
    final lower = {
      modPackages,
      ...declarationSubjects.keys,
      for (final n in names) n.toLowerCase(),
    };
    for (final (name, dir) in _candidates(game)) {
      lower.add(name.toLowerCase());
      if (names.contains(name) || playable(dir)) continue;
      final m = _yaml('$dir/$metadataFile');
      // An overlay that the tools made, such as an episode's base, is no
      // mod.
      if (m == null || m['enabled'] == false || m['format'] != null) continue;
      if (!dependenciesOf(m).any(names.contains)) continue;
      lower.addAll([for (final d in dependenciesOf(m)) d.toLowerCase()]);
      onTop.add(((m['order'] as num?)?.toInt() ?? 0, name, dir));
    }
    onTop.sort(
      (a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2),
    );
    return SliceOverlays._(
      s,
      [
        for (final m in PlayerMods.activeOver(names).reversed)
          for (final dir in [
            for (final n in names) '${m.prepared}/$n',
            m.prepared,
          ])
            if (Directory('$dir/textures').existsSync())
              _Layer(dir, _Place.onTop, only: const {'textures'}),
        for (final m in onTop) ...[
          for (final n in names)
            if (Directory('${m.$3}/$n').existsSync())
              _Layer('${m.$3}/$n', _Place.onTop),
          _Layer(m.$3, _Place.onTop, hidden: lower),
        ],
        for (final b in PlayerMods.borrowsOver(names))
          if (b.textures.isNotEmpty)
            for (final dir in _lenders(s, names, b.from))
              _Layer(
                dir,
                _Place.over,
                only: {for (final t in b.textures) 'textures/$t.ktx2'},
              ),
        ...layers,
        for (final m in PlayerMods.activeOver(names).reversed)
          if (ModRestores.restoredFor(m, _nameOf(s)) case final files
              when files.isNotEmpty)
            _Layer('${m.restored}/${_nameOf(s)}', _Place.lent, only: files),
        for (final b in PlayerMods.borrowsOver(names))
          if (b.files.isNotEmpty && b.lines.isEmpty)
            for (final dir in _lenders(s, names, b.from))
              _Layer(dir, _Place.lent, only: b.files),
      ],
      viewed: layers.length > 1,
      view: _views[s],
    );
  }

  /// The folder that a pointer's relative `path:` starts from, [mcsmRoot]:
  /// the running release's resources or the repository of the working
  /// directory.
  static String? repo = mcsmRoot();

  /// Whether the game folder's pointers (`<name>.yml`, mods such as `ui`)
  /// apply. A test of the game as the slicer made it, without its mods,
  /// turns them off before it opens a slice.
  static bool pointers = true;

  /// The overlays of the game folder [game] by name: its folders, and the
  /// folders its pointers (`<name>.yml`) name, when they exist and are not
  /// turned off. A folder whose name holds a dot, such as `ep202.next` of a
  /// tool's swap in work, is not an overlay.
  static Iterable<(String, String)> _candidates(String game) sync* {
    for (final e in listSlashed(Directory(game))) {
      final name = _nameOf(e.path);
      if (e is Directory) {
        if (!name.contains('.')) yield (name, e.path);
      } else if (pointers && e is File && name.endsWith('.yml')) {
        final dir = pointedFolder(e.path);
        if (dir != null) yield (name.substring(0, name.length - 4), dir);
      }
    }
  }

  // alloc-cold: once per read of the declarations.
  /// The mods of the game folder [game] by name and folder, in the order in
  /// which their files apply, the first winning: by `order:` from the
  /// highest, then by name. A mod is an overlay that the tools did not make,
  /// with no boot of its own and no `format:`, and that is not turned off.
  static List<(String, String)> modsOf(String game) {
    game = slashed(game);
    if (!Directory(game).existsSync()) return const [];
    final mods = <(int, String, String)>[];
    for (final (name, dir) in _candidates(game)) {
      // The metadata comes first: an episode's `format:` spares the look
      // into its archive for a manifest.
      final m = _yaml('$dir/$metadataFile');
      if (m == null || m['enabled'] == false || m['format'] != null) continue;
      if (playable(dir)) continue;
      mods.add(((m['order'] as num?)?.toInt() ?? 0, name, dir));
    }
    mods.sort(
      (a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2),
    );
    return [for (final m in mods) (m.$2, m.$3)];
  }

  // alloc-cold: once, when the About page reads the game folder.
  /// The overlays of the game folder [game] as the About page lists them:
  /// each one's name, whether a pointer names it (a mod of the repository),
  /// the commit of its last provenance step (an episode's) and the first
  /// line of its `metadata.yml`'s description and, for a packed overlay,
  /// the count of its loose files, by name.
  static List<({String name, bool mod, String? at, String note, int? loose})>
  listed(String game) {
    game = slashed(game);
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
    return listSlashed(Directory(dir), recursive: true)
        .where(
          (e) =>
              e is File &&
              !own.contains(e.path.substring(dir.length + 1)) &&
              e.path.substring(dir.length + 1) != baseRecordFile,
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
        ? slashed(p)
        : base == null
        ? null
        : '$base/${slashed(p)}';
    return dir != null && Directory(dir).existsSync() ? dir : null;
  }

  /// The overlays a `metadata.yml` names under `dependencies:`.
  static List<String> dependenciesOf(Map? meta) =>
      switch (meta?['dependencies']) {
        final String s => [s],
        final List l => [for (final e in l) '$e'],
        _ => const [],
      };

  /// The `metadata.yml` of the overlay [dir], or null without one.
  static Map? metadataOf(String dir) => _yaml('$dir/$metadataFile');

  /// Whether the overlay [dir] is an episode's base, which its options'
  /// layers lie on: its `metadata.yml` gives the options it was split from.
  static bool isBase(String dir) =>
      _yaml('$dir/$metadataFile')?['options'] != null;

  static String _nameOf(String dir) => baseNameOf(dir);

  static Map? _yaml(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    final y = loadYaml(f.readAsStringSync());
    return y is Map ? y : null;
  }

  /// Whether an entry found at [rel] in [l] is the slice's: its own and
  /// what lies on top always, a dependency's as far as the slice holds it.
  bool _reads(_Layer l, String rel, {required bool folder}) {
    if (l.place == _Place.lent || l.place == _Place.over) {
      final key = rel.toLowerCase();
      return folder
          ? l.only!.any((f) => f.startsWith('$key/'))
          : l.only!.contains(key);
    }
    if (l.hidden case final h? when h.contains(_top(rel))) return false;
    if (l.only case final o? when !o.contains(_top(rel))) return false;
    return !l.beneath || (_view?.holds(rel, folder: folder) ?? true);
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

/// The place of an overlay in a stack: a mod on top, the slice itself, the
/// base that the slice's layer was split from, which reads whole as the
/// slice's own, a dependency, which reads as far as the slice holds it, or
/// a folder beneath all others, of another episode or of the files that a mod
/// restored, which reads the files that the mod uses. One of another episode is
/// over the slice for the textures that a mod puts in the place of its own.
enum _Place { onTop, own, base, beneath, lent, over }

/// One overlay of a slice's stack.
final class _Layer {
  const _Layer(this.dir, this.place, {this.hidden, this.only});
  final String dir;
  final _Place place;

  /// The lower-cased first folders of paths this layer does not read: a
  /// mod's folders that apply to one overlay of the stack.
  final Set<String>? hidden;

  /// The lower-cased first parts of the only paths that this layer reads, or
  /// null when it reads every path. A layer of another episode has the whole
  /// paths.
  final Set<String>? only;
  bool get onTop => place == _Place.onTop;
  PackedLayer? get packed => PackedLayer.at(dir);
  bool get beneath => place == _Place.beneath;
  bool get dependency => place == _Place.base || place == _Place.beneath;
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
    final listed = overlayGameFile(slice, 'assets.json');
    // Only the list's outputs are made, not its several MB of JSON. A
    // worker gets the paths with a SliceSeed.
    if (listed != null) {
      return _EpisodeView(_PathSet(assetOutputs(listed.view())));
    }
    final f = overlayGameFile(slice, 'manifest.json');
    if (f == null) return null;
    final assets = _tail(f.bytes())['assets'] as List? ?? const [];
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
// alloc-cold: a path looked up once per file (callers keep the answer).
/// [rel] in [slice] (a file or a folder) in the first of its overlays that
/// has it for the slice (SliceOverlays), the slice's own path when none
/// has it. A file or a folder of a packed overlay gives the path it would
/// have in the overlay's folder. A reader that reads by path finds an
/// archive's entry at that path through [diskGameFile] and lists a folder
/// through [diskFiles].
String sliceDiskPath(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  final own = '${o.own}/$rel';
  if (o._layers.length == 1) return own;
  for (final l in o._layers) {
    if (l.packed case final pk?) {
      final f = pk.file(rel);
      if (f != null) {
        if (!o._reads(l, rel, folder: false)) continue;
        return f.diskPath;
      }
      if (pk.hasFolder(rel) && o._reads(l, rel, folder: true)) {
        return '${l.dir}/$rel';
      }
      continue;
    }
    var p = l.dir == o.own ? own : '${l.dir}/$rel';
    var t = FileSystemEntity.typeSync(p);
    var at = rel;
    if (t == FileSystemEntityType.notFound) {
      if (!_namesKeepCase) continue;
      final folded = _folded(l.dir, rel);
      if (folded == null) continue;
      (p, at) = ('${l.dir}/$folded', folded);
      t = FileSystemEntity.typeSync(p);
      if (t == FileSystemEntityType.notFound) continue;
    }
    if (o._reads(l, at, folder: t == FileSystemEntityType.directory)) {
      return p;
    }
  }
  return own;
}

// Telltale's resource names ignore case. A handle is the CRC-64 of the
// lower-cased name (docs/formats/telltale/archives.md). A few of the
// game's names spell a file otherwise (Ep103's `obj_TNTSuper` for
// `obj_TNTsuper.glb`, S2's `obj_bannerJesseConBig`). A packed overlay and
// the volumes of macOS and Windows ignore case. On a volume that keeps case
// (Linux) a folder overlay finds such a name by its folders' listings.
final _namesKeepCase = !Platform.isMacOS && !Platform.isWindows;

// alloc-cold: a name that missed, on a volume that keeps case.
/// [rel] in [slice]'s folder overlays by a path whose folders and name
/// differ from its file's only in case, or null. Each folder is listed once.
String? sliceFileByCase(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  for (final l in o._layers) {
    if (l.packed != null) continue;
    if (_byCaseIn(o, l, rel) case final p?) return p;
  }
  return null;
}

/// [rel] in the folder layer [l] by a path that differs only in case, or
/// null.
String? _byCaseIn(SliceOverlays o, _Layer l, String rel) {
  final actual = _folded(l.dir, rel);
  if (actual == null) return null;
  final p = '${l.dir}/$actual';
  final t = FileSystemEntity.typeSync(p);
  return o._reads(l, actual, folder: t == FileSystemEntityType.directory)
      ? p
      : null;
}

/// The folder [rel] of the folder layer [l], by a path that differs only in
/// case on a volume that keeps case, or null.
Directory? _folderIn(_Layer l, String rel) {
  final d = Directory('${l.dir}/$rel');
  if (d.existsSync()) return d;
  if (!_namesKeepCase || rel.isEmpty) return null;
  final folded = _folded(l.dir, rel);
  if (folded == null) return null;
  final f = Directory('${l.dir}/$folded');
  return f.existsSync() ? f : null;
}

/// The path under [root] whose folders and name match [rel]'s without
/// case, as the folder spells them, or null. Each folder is listed once.
String? _folded(String root, String rel) {
  var dir = root;
  for (var start = 0; ;) {
    final cut = rel.indexOf('/', start);
    final part = rel.substring(start, cut < 0 ? rel.length : cut);
    final found = (_folderNames[dir] ??= _namesOf(dir))[part.toLowerCase()];
    if (found == null) return null;
    dir = '$dir/$found';
    if (cut < 0) return dir.substring(root.length + 1);
    start = cut + 1;
  }
}

// alloc-cold: once per name that a caller keeps.
/// The path [rel] of a file in [slice]'s overlays as its overlay spells it,
/// which may differ from [rel] in case, or null when none holds it.
String? sliceSpelling(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  for (final l in o._layers) {
    final pk = l.packed;
    if (pk == null) {
      final p = _byCaseIn(o, l, rel);
      if (p != null) return p.substring(l.dir.length + 1);
      continue;
    }
    final path = pk.spelling(rel);
    if (path != null && o._reads(l, path, folder: false)) return path;
  }
  return null;
}

// alloc-cold: once per name that the slice lacks.
/// Whether a mod borrows the file [rel] for [slice] and the game folder has
/// the episode with it.
bool sliceBorrows(String slice, String rel) {
  final o = SliceOverlays.of(slice);
  final path = rel.toLowerCase();
  for (final l in o._layers) {
    if (l.place != _Place.lent || !l.only!.contains(path)) continue;
    final pk = l.packed;
    if ((pk == null ? _byCaseIn(o, l, rel) : pk.spelling(rel)) != null) {
      return true;
    }
  }
  return false;
}

// alloc-cold: once per file that a mod borrows.
/// The file [rel] of the overlay folder [dir], whose spelling on disk may
/// differ from [rel] in case, or null.
GameFile? _anyCase(String dir, String rel) {
  if (overlayGameFile(dir, rel) case final f?) return f;
  final path = _folded(slashed(dir), rel);
  return path == null ? null : overlayGameFile(dir, path);
}

final _folderNames = <String, Map<String, String>>{};

// alloc-cold: once per folder that a name missed in.
Map<String, String> _namesOf(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const {};
  return {
    for (final e in listSlashed(d))
      if (e.path.substring(e.path.lastIndexOf('/') + 1) case final n)
        n.toLowerCase(): n,
  };
}

// alloc-cold: once per overlay that a reader opens.
/// The overlay folder [dir] and the base of an episode that it lies on, as
/// a layer that a split made does, whose files are the layer's own too.
List<String> ownStack(String dir) {
  dir = slashed(dir);
  final game = folderOf(dir);
  return [
    dir,
    for (final d in SliceOverlays.dependenciesOf(SliceOverlays.metadataOf(dir)))
      if (SliceOverlays.isBase('$game/$d')) '$game/$d',
  ];
}

// alloc-cold: a path looked up once.
/// The file [rel] of the overlay folder [dir] itself, of either form, or
/// null.
GameFile? overlayGameFile(String dir, String rel) {
  dir = slashed(dir);
  if (PackedLayer.at(dir) case final pk?) return pk.file(rel);
  final f = File('$dir/$rel');
  return f.existsSync() ? GameFile.file(f.path) : null;
}

// alloc-cold: a path looked up once.
/// The file at [path] on disk, or the entry of a packed overlay's archive
/// at the path it would have in the overlay's folder ([GameFile.diskPath]),
/// or null.
GameFile? diskGameFile(String path) {
  path = slashed(path);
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
/// The files of the folder at [path] on disk, or the entries of a packed
/// overlay's archive under the path that the folder would have in the
/// overlay's folder ([sliceDiskPath]), with the overlay's loose files
/// there. Empty when neither is there.
List<GameFile> diskFiles(String path, {bool recursive = false}) {
  path = slashed(path);
  for (var cut = path.lastIndexOf('/'); cut > 0;) {
    final dir = path.substring(0, cut);
    if (PackedLayer.at(dir) != null) {
      return [
        for (final e in overlayEntries(
          dir,
          path.substring(cut + 1),
          recursive: recursive,
        ))
          ?e.file,
      ];
    }
    if (File('$dir/${SliceOverlays.metadataFile}').existsSync()) break;
    cut = path.lastIndexOf('/', cut - 1);
  }
  final d = Directory(path);
  if (!d.existsSync()) return const [];
  return [
    for (final e in listSlashed(d, recursive: recursive))
      if (e is File) GameFile.file(e.path),
  ];
}

/// The folders that [sliceEntries] listed so far in this isolate. The listing of a
/// large folder takes longer than a frame, and tests see by this that a step of the
/// game reads none.
int sliceListings = 0;

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] of the overlay folder [dir] itself, of
/// either form, as [sliceEntries] gives them. A packed overlay lists its
/// loose files first, then its archive's entries in the archive's order.
List<({String rel, GameFile? file})> overlayEntries(
  String dir,
  String rel, {
  bool recursive = false,
}) {
  dir = slashed(dir);
  if (PackedLayer.at(dir) case final pk?) {
    return [
      for (final (path, file) in pk.list(rel, recursive: recursive))
        (rel: path, file: file),
    ];
  }
  final d = Directory(rel.isEmpty ? dir : '$dir/$rel');
  if (!d.existsSync()) return const [];
  return [
    for (final e in listSlashed(d, recursive: recursive))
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
    if (FileSystemEntity.typeSync(p) == FileSystemEntityType.file) {
      if (o._reads(l, rel, folder: false)) return GameFile.file(p);
      continue;
    }
    if (!_namesKeepCase) continue;
    final folded = _folded(l.dir, rel);
    if (folded == null) continue;
    final q = '${l.dir}/$folded';
    if (File(q).existsSync() && o._reads(l, folded, folder: false)) {
      return GameFile.file(q);
    }
  }
  return null;
}

// alloc-cold: a folder listed once (callers keep the listing).
/// The entries of folder [rel] in [slice]'s overlays (recursive with
/// [recursive]), of either form, an earlier overlay's entry hiding a later
/// one's at the same path, a dependency's kept to what the slice holds
/// (SliceOverlays). Each has its path in the overlay and its file, a
/// folder a null file. Without [mods] the overlays on top are left out,
/// which gives the files as the game shipped them.
List<({String rel, GameFile? file})> sliceEntries(
  String slice,
  String rel, {
  bool recursive = false,
  bool mods = true,
}) {
  sliceListings++;
  final o = SliceOverlays.of(slice);
  final seen = <String>{};
  final out = <({String rel, GameFile? file})>[];
  for (final l in o._layers) {
    if (!mods && l.place != _Place.own && !l.dependency) continue;
    final Iterable<(String, GameFile?)> found;
    if (l.packed case final pk?) {
      found = pk.list(rel, recursive: recursive);
    } else {
      final d = _folderIn(l, rel);
      if (d == null) continue;
      found = [
        for (final e in listSlashed(d, recursive: recursive))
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
    final has = l.packed?.hasFolder(rel) ?? _folderIn(l, rel) != null;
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

  /// The native copy of [files] then [folders] that a [SliceSeed] gives
  /// worker isolates, 0 until a seed is made.
  int _block = 0;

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
/// Every file [slice] holds (its whole view: [sliceEntries] of every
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
    for (final e in listSlashed(Directory(l.dir), recursive: true)) {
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

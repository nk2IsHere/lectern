// An episode's preload schedule, cooked from the game's own preload packages
// (formats/s2/data-files.md "Preload packages"): for each scene the files its
// package lists, for each dialog the files of each start node's run with the
// seconds each is first and last needed, and each node's place in a run.
// Names resolve to the slice's own files; the runtime reads the schedule once
// per episode (the streaming spec in docs/superpowers/specs, "The schedule").

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// The schedule's version. The runtime ignores a file of another version.
const scheduleVersion = 1;

/// The schedule of the episode [slice] (empty for a slice without preload
/// packages, as S1's are).
///
/// The form: `files` lists the slice-relative paths. `scenes` maps a scene
/// (lower case) to its file indices. `dialogs` maps a dialog (lower case)
/// to `runs`, a start node's id to flat triples of a file index and its
/// first and last second, and to `nodes`, a node's id to its run's start
/// node, its second in that run and its minimum preload seconds.
Map<String, Object?> cookSchedule(String slice) {
  final files = _Files(slice);
  final scenes = <String, List<int>>{};
  for (final f in _packages(slice, 'json/preloadpackagerts', '.scene')) {
    final root = _root(f);
    final list = <int>[];
    final seen = <int>{};
    for (final r in (root['mResources'] as List? ?? const []).cast<Map>()) {
      final i = files.index(r);
      if (i != null && seen.add(i)) list.add(i);
    }
    scenes[_stem(f, '.preloadpackagerts.json')] = list;
  }
  final dialogs = <String, Object?>{};
  for (final f in _packages(slice, 'json/preloadpackagertd', '.dlog')) {
    final root = _root(f);
    final runs = <String, List<num>>{};
    for (final v in (root['mDialogResourceVectors'] as List).cast<Map>()) {
      final out = <num>[];
      for (final e in (v['mVector'] as List).cast<Map>()) {
        final i = files.index(e['mResourceKey'] as Map);
        if (i == null) continue;
        final t = e['mResourceSeenTimes'] as Map;
        out.addAll([i, _sec(t['mfEarliest']), _sec(t['mfLatest'])]);
      }
      if (out.isNotEmpty) runs[_id(v['mID'])] = out;
    }
    final nodes = <String, List<Object>>{};
    for (final o in (root['mStartNodeOffsets'] as List).cast<Map>()) {
      final off = o['mOffset'] as Map;
      nodes[_id(o['mID'])] = [
        _id(off['mStartNodeChain']),
        _sec(off['fStartTimeSeconds']),
        _sec(off['mfMinDurationToPreload']),
      ];
    }
    dialogs[_stem(f, '.preloadpackagertd.json')] = {
      'runs': runs,
      'nodes': nodes,
    };
  }
  return {
    'version': scheduleVersion,
    'files': files.paths,
    'unresolved': files.unresolved,
    'scenes': scenes,
    'dialogs': dialogs,
  };
}

/// The packages of [slice] in folder [rel] for resources of [kind]
/// (`.scene` or `.dlog`), by file name, the low-end copies left out.
List<File> _packages(String slice, String rel, String kind) =>
    sliceListing(slice, rel).whereType<File>().where((f) {
      final n = f.uri.pathSegments.last;
      return n.contains('$kind.preloadpackage');
    }).toList()..sort(
      (a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last),
    );

Map _root(File f) => (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;

String _stem(File f, String suffix) {
  final n = f.uri.pathSegments.last;
  return n.substring(0, n.length - suffix.length).toLowerCase();
}

String _id(Object? dlgObjId) =>
    (((dlgObjId as Map)['mID'] as Map)[r'$sym'] as String).toLowerCase();

/// Seconds to the hundredth, the schedule's precision.
num _sec(Object? v) {
  final s = ((v as num).toDouble() * 100).round() / 100;
  return s == s.truncateToDouble() ? s.toInt() : s;
}

/// The slice's files that a package's resource names resolve to, each kept
/// once with its index.
class _Files {
  _Files(this.slice);
  final String slice;
  final paths = <String>[];
  final _index = <String, int>{};
  final _byKind = <String, Map<String, String>>{};

  /// Resource names of a kind the runtime reads that have no file in the
  /// slice, by extension.
  final unresolved = <String, int>{};

  int? index(Map key) {
    final name = (key['mResourceName'] as Map?)?['name'];
    if (name is! String) return null;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    final stem = name.substring(0, dot).toLowerCase();
    final kind = _kinds[ext];
    if (kind == null) return null;
    final path = (_byKind[ext] ??= _list(kind))[stem];
    if (path == null) {
      unresolved[ext] = (unresolved[ext] ?? 0) + 1;
      return null;
    }
    return _index.putIfAbsent(path, () {
      paths.add(path);
      return paths.length - 1;
    });
  }

  /// The files of [kind] by lower-case stem, the slice-relative path each.
  Map<String, String> _list(_Kind kind) {
    final out = <String, String>{};
    final base = Directory(sliceFile(slice, kind.folder)).absolute.path;
    for (final e in sliceListing(slice, kind.folder, recursive: kind.deep)) {
      if (e is! File) continue;
      final n = e.uri.pathSegments.last;
      final suffix = kind.suffixes
          .where((x) => n.toLowerCase().endsWith(x))
          .firstOrNull;
      if (suffix == null) continue;
      final stem = n.substring(0, n.length - suffix.length).toLowerCase();
      // A clip's folder is its skeleton's. The first skeleton's form is kept.
      final abs = e.absolute.path;
      final under = abs.startsWith('$base/')
          ? abs.substring(base.length + 1)
          : _tail(abs, kind.folder);
      final path = '${kind.folder}/$under';
      // A clip's mesh form wins over its sidecar; a prop's clip has only
      // its JSON form (`animations/_props`).
      final had = out[stem];
      if (had == null || _rank(kind, path) < _rank(kind, had)) {
        out[stem] = path;
      }
    }
    return out;
  }

  static int _rank(_Kind kind, String path) =>
      kind.suffixes.indexWhere((x) => path.toLowerCase().endsWith(x));

  /// [path]'s part after its folder [folder], for a file of another overlay.
  static String _tail(String path, String folder) {
    final i = path.lastIndexOf('/$folder/');
    return path.substring(i + folder.length + 2);
  }
}

typedef _Kind = ({String folder, List<String> suffixes, bool deep});

/// The kinds of resource the schedule keeps, by the extension of the name.
const _kinds = <String, _Kind>{
  'd3dmesh': (folder: 'meshes', suffixes: ['.glb'], deep: false),
  'd3dtx': (folder: 'textures', suffixes: ['.ktx2'], deep: false),
  'chore': (folder: 'json/chore', suffixes: ['.chore.json'], deep: false),
  'anm': (folder: 'animations', suffixes: ['.glb', '.json'], deep: true),
  'skl': (folder: 'skeletons', suffixes: ['.json'], deep: false),
};

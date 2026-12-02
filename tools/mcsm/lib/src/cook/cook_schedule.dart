// An episode's preload schedule, cooked from the game's own preload packages
// (formats/s2/data-files.md "Preload packages"): for each scene the files its
// package lists, for each dialog the files of each start node's run with the
// seconds each is first and last needed, and each node's place in a run.
// Names resolve to the slice's own files; the runtime reads the schedule once
// per episode (the streaming spec in docs/superpowers/specs, "The schedule").

import 'dart:convert';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'cook_schedule_flow.dart';

/// The schedule's version. The runtime ignores a file of another version.
const scheduleVersion = 1;

/// Returns the schedule of the episode [slice], its preload packages'
/// entries with the parts that cook_schedule_flow.dart derives.
///
/// `files` lists the slice-relative paths and `common` the indices of the
/// files that every scene reads. `scenes` maps a scene (lower case) to its
/// file indices, in the order of [sceneOrder]. `next` maps it to the
/// scenes of [sceneFlow]. `dialogs` maps a dialog (lower case) to `runs`,
/// a start node's id to flat triples of a file index and its first and
/// last second, and to `nodes`, a node's id to its run's start node, its
/// second in that run and its minimum preload seconds.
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
  // The files of each scene's agents that its package leaves out come after
  // the package's own.
  for (final MapEntry(:key, :value) in sceneInputs(slice).entries) {
    final list = scenes[key] ??= [];
    final seen = list.toSet();
    for (final p in value) {
      if (seen.add(files.add(p))) list.add(files.add(p));
    }
  }
  final flow = sceneFlow(slice, dialogs);
  // Textures that a dialog's script node gives as a string (a character's
  // armour set by Lua) join its scene's list.
  for (final MapEntry(:key, :value) in flow.sceneNames.entries) {
    final list = scenes[key] ??= [];
    final seen = list.toSet();
    for (final n in value.toList()..sort()) {
      if (files.texture(n) case final i? when seen.add(i)) list.add(i);
    }
  }
  final common = <int>{
    for (final t in engineTextures)
      ?files.index({
        'mResourceName': {'name': t},
      }),
    for (final e in sliceEntries(slice, 'fonts', recursive: true))
      if (e.file != null && !e.rel.endsWith('.json')) files.add(e.rel),
    // S2's font pages are textures that carry their font's name
    // (`GameplayBodySmall_page0`).
    for (final f in _fontNames(slice))
      for (final stem in files.textureStems())
        if (stem.startsWith('${f}_page')) ?files.texture(stem),
    // Textures that the scripts give as a string (S1's inventory icons in
    // Episode.lua's InitItem).
    for (final n in flow.scriptNames.toList()..sort()) ?files.texture(n),
  };
  final order = sceneOrder(slice, flow.next);
  final first = {for (final s in order) s.toLowerCase()};
  return {
    'version': scheduleVersion,
    'files': files.paths,
    'unresolved': files.unresolved,
    'common': [...common],
    'scenes': {
      for (final s in first) s: ?scenes[s],
      for (final MapEntry(:key, :value) in scenes.entries)
        if (!first.contains(key)) key: value,
    },
    'next': {
      for (final MapEntry(:key, :value) in flow.next.entries)
        if (value.isNotEmpty) key: value,
    },
    'dialogs': dialogs,
  };
}

/// The lower-case names of the fonts of [slice] (`fonts/<name>.json`).
Set<String> _fontNames(String slice) => {
  for (final f in sliceFiles(slice, 'fonts'))
    if (f.baseName.endsWith('.json'))
      f.baseName.substring(0, f.baseName.length - 5).toLowerCase(),
};

/// The packages of [slice] in folder [rel] for resources of [kind]
/// (`.scene` or `.dlog`), by file name, the low-end copies left out.
List<GameFile> _packages(String slice, String rel, String kind) =>
    sliceFiles(slice, rel).where((f) {
      return f.baseName.contains('$kind.preloadpackage');
    }).toList()..sort((a, b) => a.baseName.compareTo(b.baseName));

Map _root(GameFile f) => (jsonDecode(f.readAsString()) as Map)['root'] as Map;

String _stem(GameFile f, String suffix) {
  final n = f.baseName;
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

  /// The index of the texture of the lower-case stem [stem], added once,
  /// or null when the slice has none.
  int? texture(String stem) => switch (_textures[stem]) {
    final path? => add(path),
    null => null,
  };

  /// The lower-case stems of the slice's textures, in order.
  List<String> textureStems() => _textures.keys.toList()..sort();

  Map<String, String> get _textures =>
      _byKind['d3dtx'] ??= _list(_kinds['d3dtx']!);

  /// The index of the slice's file [path], added once.
  int add(String path) => _index.putIfAbsent(path, () {
    paths.add(path);
    return paths.length - 1;
  });

  int? index(Map key) {
    final name = (key['mResourceName'] as Map?)?['name'];
    if (name is! String) return null;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    final stem = name.substring(0, dot).toLowerCase();
    final kind = _kinds[ext];
    if (kind == null) return null;
    final path = (_byKind[ext] ??= kind == _rigs
        ? _rigFiles()
        : _list(kind))[stem];
    // Most property sets are no agent's rig.
    if (path == null && kind == _rigs) return null;
    if (path == null) {
      unresolved[ext] = (unresolved[ext] ?? 0) + 1;
      return null;
    }
    return add(path);
  }

  /// The files of [kind] by lower-case stem, the slice-relative path each.
  Map<String, String> _list(_Kind kind) {
    final out = <String, String>{};
    final entries = sliceEntries(slice, kind.folder, recursive: kind.deep)
      ..sort((a, b) => a.rel.compareTo(b.rel));
    for (final e in entries) {
      final f = e.file;
      if (f == null) continue;
      final n = f.baseName;
      final suffix = kind.suffixes
          .where((x) => n.toLowerCase().endsWith(x))
          .firstOrNull;
      if (suffix == null) continue;
      final stem = n.substring(0, n.length - suffix.length).toLowerCase();
      // A clip's folder is its skeleton's. The first skeleton by path is kept,
      // the same in either form and on every file system.
      final path = e.rel;
      // A clip's mesh form wins over its sidecar; a prop's clip has only
      // its JSON form (`animations/_props`).
      final had = out[stem];
      if (had == null || _rank(kind, path) < _rank(kind, had)) {
        out[stem] = path;
      }
    }
    return out;
  }

  /// The rigs of the slice by the lower-case stem of their property set.
  /// A rig holds an agent's skinned parts in one file. The packages list it
  /// by the agent's prop (S1's `skM1_axel.prop` for `rigs/skM1_axel.glb`).
  Map<String, String> _rigFiles() => {
    for (final a in sliceAssets(slice))
      if (a['kind'] == 'rig' && a['source'] is String)
        if ((a['outputs'] as List?)?.firstOrNull case final String out)
          _stemOf(a['source']! as String): out,
  };

  static String _stemOf(String name) {
    final dot = name.lastIndexOf('.');
    return (dot < 0 ? name : name.substring(0, dot)).toLowerCase();
  }

  static int _rank(_Kind kind, String path) =>
      kind.suffixes.indexWhere((x) => path.toLowerCase().endsWith(x));
}

typedef _Kind = ({String folder, List<String> suffixes, bool deep});

/// The kinds of resource the schedule keeps, by the extension of the name.
const _kinds = <String, _Kind>{
  'd3dmesh': (folder: 'meshes', suffixes: ['.glb'], deep: false),
  'd3dtx': (folder: 'textures', suffixes: ['.ktx2'], deep: false),
  'chore': (folder: 'json/chore', suffixes: ['.chore.json'], deep: false),
  'anm': (folder: 'animations', suffixes: ['.glb', '.json'], deep: true),
  'skl': (folder: 'skeletons', suffixes: ['.json'], deep: false),
  'prop': _rigs,
};

/// A property set that the schedule keeps only as its agent's rig.
const _Kind _rigs = (folder: 'rigs', suffixes: ['.glb'], deep: false);

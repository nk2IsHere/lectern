// The part of an episode's preload schedule that the cook derives from the
// episode's own files, in both seasons. It gives the scenes that can follow
// each scene with the seconds from its open, the order in which a new game
// first reaches the scenes, each scene's cooked render files and the
// engine's textures that every frame reads (the streaming spec in
// docs/superpowers/specs, "The schedule derived from the flow").

import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart' show crc64OfName;

/// The engine's textures that the look samples in every scene, whatever
/// the scene references. They are the shadow apply's sRandomLookup and the
/// SMAA lookups (formats/port/slice.md "Textures, fonts, probes, skeletons,
/// particles").
const engineTextures = [
  'random_lookup.d3dtx',
  'smaa_area_lookup.d3dtx',
  'smaa_search_lookup.d3dtx',
];

/// The scenes that can follow each scene of an episode (lower case), each
/// with the seconds from the scene's open to the follower's need.
typedef SceneFlow = Map<String, Map<String, num>>;

/// The episode's [SceneFlow] and the string literals that may refer to files,
/// lower case and without a `.d3dtx` extension, those of each scene's
/// dialogs' script nodes by scene (lower case) and those of the scripts.
typedef FlowParts = ({
  SceneFlow next,
  Map<String, Set<String>> sceneNames,
  Set<String> scriptNames,
});

/// Returns the scenes of the episode [slice] that can follow each scene,
/// from its dialogs' start and script nodes, `logic_game_locations.prop`
/// and its script views, by the rules of the streaming spec's "The
/// schedule derived from the flow". [dialogs] are the schedule's cooked
/// dialogs, whose runs give the seconds.
FlowParts sceneFlow(String slice, Map<String, Object?> dialogs) {
  final locations = _locations(slice);
  final byScript = {
    for (final e in locations('Script to Scene Map')) e.$1.toLowerCase(): e.$2,
  };
  final scenes3d = _scenes3d(slice);
  final scripts = _scriptNames(slice, scenes3d);
  final out = SceneFlow();
  final sceneNames = <String, Set<String>>{};
  void add(String from, String to, num seconds) {
    if (from.toLowerCase() == to.toLowerCase()) return;
    final next = out.putIfAbsent(from.toLowerCase(), () => {});
    final was = next[to];
    if (was == null || seconds < was) next[to] = seconds;
  }

  for (final (dlog, scene) in locations('Dialog to Scene Map')) {
    final doc = _flow(slice, dlog);
    if (doc == null) continue;
    final timing = _Timing(dialogs[dlog.toLowerCase()]);
    for (final n in doc.nodes) {
      final script = n.props.user?[_loadScriptKey]?.value;
      if (script is String && script.isNotEmpty) {
        if (byScript[_stem(script, '.lua')] case final next?) {
          add(scene, next, timing.runLength(n.id));
        }
      }
      if (n is! ScriptNode) continue;
      for (final m in _quoted.allMatches(n.script)) {
        sceneNames
            .putIfAbsent(scene.toLowerCase(), () => {})
            .add(_stem(m[1]!, '.d3dtx'));
        final named = _stem(m[1]!, '.lua');
        final at = timing.at(n.id);
        if (byScript[named] case final next?) add(scene, next, at);
        for (final next in scripts[named]?.scenes ?? const <String>[]) {
          add(scene, next, at);
        }
      }
    }
  }
  for (final s in scripts.values) {
    final own = s.owns;
    if (own == null) continue;
    // An owner gives its scene with or without its extension.
    final from =
        scenes3d[_stem(own, '.scene')] ?? '${_stem(own, '.scene')}.scene';
    for (final next in [
      ...s.scenes,
      for (final named in s.scripts) ...?scripts[named]?.scenes,
    ]) {
      add(from, next, 0);
    }
  }
  return (
    next: out,
    sceneNames: sceneNames,
    scriptNames: {for (final s in scripts.values) ...s.literals},
  );
}

/// Returns the scenes of [flow] in the order in which a new game of the
/// episode [slice] first reaches them. The scene of the episode's first
/// script (`Episode - First Script` of its episode set) comes first, then
/// the scenes that follow it, the nearest first. The scenes that it does
/// not reach are left out.
List<String> sceneOrder(String slice, SceneFlow flow) {
  final first = _firstScene(slice);
  if (first == null) return const [];
  final order = [first];
  final seen = {first.toLowerCase()};
  for (var i = 0; i < order.length; i++) {
    final next = flow[order[i].toLowerCase()];
    if (next == null) continue;
    final byTime = next.entries.toList()
      ..sort((a, b) {
        final t = a.value.compareTo(b.value);
        return t != 0 ? t : a.key.compareTo(b.key);
      });
    for (final e in byTime) {
      if (seen.add(e.key.toLowerCase())) order.add(e.key);
    }
  }
  return order;
}

/// Returns the meshes, rigs and textures that the cook of each scene's
/// draws read, the inputs of its `cooked/<scene>/cooked.json`, by
/// lower-case scene name. They hold every agent of the scene, which its
/// package may leave out.
Map<String, List<String>> sceneInputs(String slice) {
  final out = <String, List<String>>{};
  for (final e in sliceEntries(slice, 'cooked')) {
    if (e.file != null) continue;
    final f = sliceGameFile(slice, '${e.rel}/cooked.json');
    if (f == null) continue;
    final j = jsonDecode(f.readAsString());
    if (j case {'scene': final String scene, 'inputs': final Map inputs}) {
      out['${_stem(scene, '.fscene')}.scene'] = [
        for (final p in inputs.keys.cast<String>())
          if (_renderFolders.any(p.startsWith)) p,
      ]..sort();
    }
  }
  return out;
}

const _renderFolders = ['meshes/', 'rigs/', 'textures/'];

String? _firstScene(String slice) {
  final m =
      overlayGameFile(slice, 'manifest.json') ??
      sliceGameFile(slice, 'manifest.json');
  if (m == null) return null;
  final set = _episodeSet(jsonDecode(m.readAsString()));
  if (set == null) return null;
  final script = _propString(slice, '$set.prop', 'Episode - First Script');
  if (script == null) return null;
  for (final (s, scene) in _locations(slice)('Script to Scene Map')) {
    if (s.toLowerCase() == _stem(script, '.lua')) return scene;
  }
  return null;
}

/// The episode set of the manifest [j], the `episodeSet` at any depth.
String? _episodeSet(Object? j) => switch (j) {
  {'episodeSet': final String s} => s,
  final Map m => m.values.map(_episodeSet).nonNulls.firstOrNull,
  final List l => l.map(_episodeSet).nonNulls.firstOrNull,
  _ => null,
};

/// The seconds of a dialog's nodes from its cooked runs, a run's length by
/// its start node and a node's second in its run.
class _Timing {
  _Timing(Object? dialog) {
    if (dialog is! Map) return;
    for (final MapEntry(:key, :value) in (dialog['runs'] as Map).entries) {
      final flat = (value as List).cast<num>();
      // A last second of 10,000 marks a file needed to the dialog's end
      // [LOCAL S1 and S2 preload packages].
      var end = 0.0;
      for (var i = 1; i < flat.length; i++) {
        if (i % 3 != 0 && flat[i] < _toTheEnd && flat[i] > end) {
          end = flat[i].toDouble();
        }
      }
      _lengths['$key'] = end;
    }
    for (final MapEntry(:key, :value) in (dialog['nodes'] as Map).entries) {
      _at['$key'] = (value as List)[1] as num;
    }
  }

  final _lengths = <String, num>{};
  final _at = <String, num>{};

  static const _toTheEnd = 10000;

  num runLength(int node) => _lengths[hex64(node)] ?? at(node);

  num at(int node) => _at[hex64(node)] ?? 0;
}

/// Returns the entries of a map of `logic_game_locations.prop` by its key
/// as pairs of strings.
List<(String, String)> Function(String key) _locations(String slice) {
  final props = _props(slice, 'logic_game_locations.prop');
  return (key) => [
    if (props[hex64(crc64OfName(key))] case {r'$map': final List m})
      for (final e in m)
        if (e case [final String a, final String b]) (a, b),
  ];
}

String? _propString(String slice, String prop, String key) =>
    switch (_props(slice, prop)[hex64(crc64OfName(key))]) {
      final String s => s,
      _ => null,
    };

/// The own values of the property set record [prop] of [slice] by the hex
/// of their key.
Map<String, Object?> _props(String slice, String prop) {
  final f = sliceGameFile(slice, 'json/prop/$prop.json');
  if (f == null) return const {};
  final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
  return {
    for (final p in (root['props'] as List).cast<Map>())
      if (p['key'] case {r'$sym': final String k}) k: p['value'],
  };
}

FlowDoc? _flow(String slice, String dlog) {
  final f = sliceGameFile(slice, 'flows/${_stem(dlog, '.dlog')}.flow.json');
  if (f == null) return null;
  return FlowDoc.fromJson(
    (jsonDecode(f.readAsString()) as Map).cast<String, Object?>(),
  );
}

/// The 3D scenes of [slice] by lower-case stem, each as the game gives its
/// name (`adv_keyArt101.scene`).
Map<String, String> _scenes3d(String slice) {
  final m =
      overlayGameFile(slice, 'manifest.json') ??
      sliceGameFile(slice, 'manifest.json');
  if (m == null) return const {};
  final scenes = (jsonDecode(m.readAsString()) as Map)['scenes'];
  return {
    for (final s in (scenes as List? ?? const []).cast<Map>())
      if (s['kind'] == '3d' && s['name'] is String)
        _stem(s['name'] as String, '.scene'): s['name'] as String,
  };
}

typedef _Script = ({
  String? owns,
  List<String> scenes,
  List<String> scripts,
  Set<String> literals,
});

/// Each script view of [slice] (`scripts/view/*.lua`) by lower-case stem,
/// with the scene it owns, the 3D scenes of [scenes] it mentions, the other
/// scripts it mentions and its string literals (lower case, without a
/// `.d3dtx` extension).
Map<String, _Script> _scriptNames(String slice, Map<String, String> scenes) {
  final files = {
    for (final f in sliceFiles(slice, 'scripts/view'))
      if (f.baseName.endsWith('.lua')) _stem(f.baseName, '.lua'): f,
  };
  return {
    for (final MapEntry(key: stem, value: f) in files.entries)
      stem: () {
        final text = f.readAsString();
        final named = <String>{}, others = <String>{}, literals = <String>{};
        for (final m in _quoted.allMatches(text)) {
          literals.add(_stem(m[1]!, '.d3dtx'));
          if (scenes[_stem(m[1]!, '.scene')] case final s?) named.add(s);
          final other = _stem(m[1]!, '.lua');
          if (other != stem && files.containsKey(other)) others.add(other);
        }
        final own = _owner.firstMatch(text)?[1];
        return (
          owns: own,
          scenes: [...named]..sort(),
          scripts: [...others]..sort(),
          literals: literals,
        );
      }(),
  };
}

String _stem(String name, String ext) => name.toLowerCase().endsWith(ext)
    ? name.substring(0, name.length - ext.length).toLowerCase()
    : name.toLowerCase();

final _loadScriptKey = crc64OfName('Game - Load Script On End');

/// A Lua string literal in double quotes.
final _quoted = RegExp(r'"([^"\\]+)"');

/// A script's own scene (`local kScene = "ui_menuPause.scene"`).
final _owner = RegExp(r'local kScene = "([^"]+)"');

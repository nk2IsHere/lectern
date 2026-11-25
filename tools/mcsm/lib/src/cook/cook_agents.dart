// An episode's scene agents, cooked from its own records: the slicer's walk
// over each scene's agents (sceneAgent) with the prop chain read from
// json/prop, and each agent's manifest entry as the slicer writes it
// (manifestAgent). The one-game-folder spec in docs/superpowers/specs,
// "Applying the verdicts" step 4: an edit of a prop or a scene record
// reaches the agents.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import '../slice/manifest_agent.dart';
import '../slice/slice_job.dart' show altMeshes, luaFamilies;
import '../util.dart' show safeFileName;

/// The scene agents of the episode [slice], as its manifest's `agents`.
List<Map<String, Object?>> cookAgents(String slice) {
  final m = jsonDecode(File('$slice/manifest.json').readAsStringSync()) as Map;
  final assets = (m['assets'] as List? ?? const []).cast<Map>();
  // File names the boot resolves (the slicer's, as GameApp.exe loads only
  // what the episode's sets mount): the resource sets' props and scripts,
  // then the episode's own files as its walk found them. The records' values
  // name their handles from every archive, as the converter did.
  final records = _Records(slice);
  final files = <int, String>{};
  void file(String n) => files.putIfAbsent(crc64OfName(n), () => n);
  for (final set in (m['resourceSets'] as List? ?? const []).cast<Map>()) {
    (set['files'] as List? ?? const []).cast<String>().forEach(file);
  }
  for (final a in assets) {
    file('${a['source']}');
  }
  for (final l in (m['files'] as Map? ?? const {}).values) {
    (l as List).cast<String>().forEach(file);
  }
  String? nameOf(int crc) => files[crc];

  final chain = PropChain(
    (crc) => switch (nameOf(crc)) {
      final String n => records.root('prop', n) as MetaPropertySet?,
      null => null,
    },
  );
  final names = _Names(records.symbolNames, {...files, ...records.handleNames});

  // The scenes as the walk takes them: the boot's 3D scenes (the main
  // scene first when the set lacks it), the UI overlay, the added scenes.
  final main = '${m['scene']}';
  final scenes = (m['scenes'] as List? ?? const []).cast<Map>();
  final sceneSet = [
    for (final s in scenes)
      if (s['kind'] == '3d') '${s['name']}',
  ];
  final tagged = sceneSet.isNotEmpty;
  bool same(String a, String b) => a.toLowerCase() == b.toLowerCase();
  final threeD = [
    if (tagged && !sceneSet.any((s) => same(s, main))) main,
    if (tagged) ...sceneSet else main,
  ];
  final added = [
    for (final (i, s) in scenes.indexed)
      if (tagged ? s['kind'] == 'ui' || s['kind'] == 'logic' : i > 0)
        '${s['name']}',
  ];
  final overlays = [
    if (records.has('scene', 'ui_overlay.scene') &&
        !added.any((a) => same(a, 'ui_overlay.scene')))
      'ui_overlay.scene',
  ];
  List<MetaObject> agentsOf(String scene) =>
      switch (records.root('scene', scene)) {
        final MetaObject s =>
          (s.extra['agents'] as List? ?? const []).cast<MetaObject>(),
        _ => const [],
      };
  final unresolved = <Unresolved>[];
  final agents = [
    for (final sc in threeD)
      for (final a in agentsOf(sc))
        sceneAgent(
          a,
          chain,
          sc,
          nameOf,
          unresolved,
          overlay: tagged ? sc : null,
        ),
    for (final o in overlays)
      for (final a in agentsOf(o))
        if (!same(a['mAgentName'] as String, o))
          sceneAgent(a, chain, o, nameOf, unresolved, overlay: o),
    for (final o in added)
      for (final a in agentsOf(o))
        sceneAgent(a, chain, o, nameOf, unresolved, overlay: o),
  ];

  // Outputs: a character's rig, named as the slicer names it (after the
  // prop that sets its meshes, the skeleton added when an earlier agent's
  // rig of that name has another), else its meshes' files and their
  // Lua-built families'.
  String key(SliceAgent a) => a.scene == null ? a.name : '${a.name}@${a.scene}';
  String stem(String n) =>
      n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;
  final rigOf = <String, String>{};
  final rigs = <String, SliceAgent>{};
  for (final a in agents) {
    if (a.kind != AgentKind.character) continue;
    var k = safeFileName(stem(a.meshProp ?? 'agent_${a.name}'));
    final first = rigs[k];
    if (first != null && first.skeleton != a.skeleton) {
      k = '${k}__${safeFileName(stem(a.skeleton!))}';
    }
    rigs.putIfAbsent(k, () => a);
    rigOf[key(a)] = 'rigs/$k.glb';
  }
  // A mesh's file as the folder spells it (a name the boot spells otherwise
  // still finds it on a volume that keeps case).
  final meshFiles = <String, String>{
    for (final f in sliceListing(slice, 'meshes').whereType<File>())
      'meshes/${f.uri.pathSegments.last}'.toLowerCase():
          'meshes/${f.uri.pathSegments.last}',
  };
  String meshFile(String mesh) {
    final dot = mesh.lastIndexOf('.');
    final p =
        'meshes/${safeFileName(dot < 0 ? mesh : mesh.substring(0, dot))}.glb';
    return meshFiles[p.toLowerCase()] ?? p;
  }

  final families = [
    for (final f in luaFamilies(records.luaConstants(), files.values).values)
      if (f.any((n) => n.toLowerCase().endsWith('.d3dmesh')))
        {
          for (final n in f)
            if (n.toLowerCase().endsWith('.d3dmesh')) n,
        },
  ];
  return [
    for (final a in agents)
      manifestAgent(
        a,
        chain: chain,
        names: names,
        nameOf: nameOf,
        rig: rigOf[key(a)],
        meshOutputs: [for (final (mesh, _) in a.meshes) meshFile(mesh)],
        altMeshOutputs: [
          for (final mesh in altMeshes(a.meshes.map((x) => x.$1), families))
            meshFile(mesh),
        ],
      ),
  ];
}

/// The names the records give their symbols, then the file names.
final class _Names implements SymbolNames {
  _Names(this.symbols, this.files);
  final Map<int, String> symbols, files;
  @override
  String? nameOf(int crc) => symbols[crc] ?? files[crc];
}

/// An episode's typed records (`json/<kind>/<name>.json`), read back
/// ([metaFromJson]) once each, by name without case.
final class _Records {
  _Records(this.slice);
  final String slice;
  final _roots = <String, Object?>{};
  late final _index = <String, Map<String, File>>{};

  Map<String, File> _kind(String kind) => _index[kind] ??= {
    for (final f in sliceListing(slice, 'json/$kind').whereType<File>())
      f.uri.pathSegments.last.toLowerCase(): f,
  };

  bool has(String kind, String name) =>
      _kind(kind).containsKey('${name.toLowerCase()}.json');

  Object? root(String kind, String name) =>
      _roots.putIfAbsent('$kind/${name.toLowerCase()}', () {
        final f = _kind(kind)['${name.toLowerCase()}.json'];
        if (f == null) return null;
        final j = jsonDecode(f.readAsStringSync()) as Map;
        return metaFromJson(j.containsKey('root') ? j['root'] : j);
      });

  /// The names the props' and scenes' records give their symbols and
  /// handles (`name`, `file`), as the converter wrote them.
  late final (Map<int, String>, Map<int, String>) _named = () {
    final syms = <int, String>{}, handles = <int, String>{};
    void walk(Object? v) {
      switch (v) {
        case final Map m:
          if (m[r'$sym'] case final String h when m['name'] is String) {
            syms.putIfAbsent(_hex(h), () => m['name'] as String);
          }
          if (m[r'$handle'] case final String h when m['file'] is String) {
            handles.putIfAbsent(_hex(h), () => m['file'] as String);
          }
          m.values.forEach(walk);
        case final List l:
          l.forEach(walk);
      }
    }

    for (final kind in const ['prop', 'scene']) {
      for (final f in _kind(kind).values) {
        walk(jsonDecode(f.readAsStringSync()));
      }
    }
    return (syms, handles);
  }();

  Map<int, String> get symbolNames => _named.$1;
  Map<int, String> get handleNames => _named.$2;

  /// Every string constant of the episode's compiled scripts.
  Iterable<String> luaConstants() sync* {
    for (final f in sliceListing(slice, 'scripts').whereType<File>()) {
      if (!f.path.endsWith('.luac')) continue;
      final LuaChunk chunk;
      try {
        chunk = LuaChunk.parse(f.readAsBytesSync(), source: f.path);
      } on TelltaleFormatError {
        continue;
      }
      yield* _strings(chunk.main);
    }
  }

  static Iterable<String> _strings(LuaProto p) sync* {
    for (final k in p.constants) {
      if (k is String) yield k;
    }
    for (final q in p.protos) {
      yield* _strings(q);
    }
  }

  static int _hex(String h) => BigInt.parse(h, radix: 16).toSigned(64).toInt();
}

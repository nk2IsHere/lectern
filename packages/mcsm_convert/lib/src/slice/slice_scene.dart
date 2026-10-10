import 'dart:typed_data';

import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';
import 'package:vector_math/vector_math.dart';

/// flutter_scene's glTF importer mints prefab-local ids `LocalId(0x5ce4e5, nodeIndex)`.
const _gltfSession = 0x5ce4e5;

/// Our id session ("mcsm"): fixed, so rebuilding a slice gives identical documents.
const _session = 0x6d63736d;

String _stem(String n) {
  final base = n.substring(n.lastIndexOf('/') + 1);
  return base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;
}

/// A slice manifest (plan 2d-1, decoded JSON) → its `.fscene` document (plan 2d-2).
///
/// [rigNodes]: rig output path → node name → glTF node index (joints, then mesh nodes).
/// [skeletonJoints]: lowercased skeleton file name → joint name CRC → joint index.
SceneDocument buildSliceScene(
  Map<String, Object?> manifest, {
  required Map<String, Map<String, int>> rigNodes,
  required Map<String, Map<int, int>> skeletonJoints,
}) {
  final sceneName = manifest['scene'] as String;
  final idBytes = Uint8List(16);
  idBytes.buffer.asByteData()
    ..setUint64(0, crc64OfName(sceneName), Endian.little)
    ..setUint64(8, crc64OfName('mcsm-slice'), Endian.little);
  final doc = SceneDocument(
    documentId: DocumentId(idBytes),
    allocator: IdAllocator(session: _session),
  )..generator = 'mcsm slice (2d-2)';

  final agents = (manifest['agents'] as List).cast<Map<String, Object?>>();
  final names = {for (final a in agents) (a['name'] as String).toLowerCase()};
  final clips = _clipsByAgent(manifest);
  final byName = <String, NodeSpec>{};
  final nodeOf = <Map<String, Object?>, NodeSpec>{};

  // 1. One node per agent, in manifest order.
  for (final (i, a) in agents.indexed) {
    final name = a['name'] as String;
    final attach = a['attachAgent'] as String?;
    final attachMissing =
        attach != null && !names.contains(attach.toLowerCase());
    final node = NodeSpec(
      id: doc.newId(),
      name: name,
      transform: _trs(a),
      visible: a['startVisible'] as bool? ?? true,
      components: [
        ComponentSpec(
          'telltale.agent',
          properties: {
            'kind': StringValue(a['kind'] as String),
            'index': IntValue(i),
            'record': StringValue('../json/scene/$sceneName.json'),
            'props': ListValue([
              for (final p in (a['props'] as List? ?? const []))
                StringValue(p as String),
            ]),
            'meshes': ListValue([
              for (final m in (a['meshes'] as List? ?? const []).cast<Map>())
                StringValue(m['mesh'] as String),
            ]),
            if (a['skeleton'] != null)
              'skeleton': StringValue(a['skeleton'] as String),
            if (attach != null) ...{
              'attachAgent': StringValue(attach),
              'attachNode': StringValue(a['attachNode'] as String),
            },
            if (attachMissing) 'attachMissing': const BoolValue(true),
          },
        ),
        if (a['keys'] case final Map<String, Object?> keys)
          ComponentSpec(
            switch (a['kind']) {
              'light' => 'telltale.light',
              'camera' => 'telltale.camera',
              'scene' => 'telltale.scene',
              _ => 'telltale.keys',
            },
            properties: {'keys': _value(keys)!},
          ),
        if (clips[name.toLowerCase()] case final List<String> list)
          ComponentSpec(
            'telltale.clips',
            properties: {
              'clips': ListValue([for (final c in list) StringValue(c)]),
            },
          ),
      ],
    );
    doc.addNode(node, root: attach == null || attachMissing);
    byName.putIfAbsent(name.toLowerCase(), () => node);
    nodeOf[a] = node;
  }

  // 2. Instances: rigs with explicit per-mesh visibility; meshes (one or one child each).
  for (final a in agents) {
    final node = nodeOf[a]!;
    final meshes = (a['meshes'] as List? ?? const []).cast<Map>();
    final outputs = a['outputs'] as Map? ?? const {};
    final rig = outputs['rig'] as String?;
    if (rig != null) {
      final targets = rigNodes[rig] ?? const {};
      node.instance = PrefabInstanceSpec(
        source: AssetRef('../$rig'),
        overrides: [
          for (final m in meshes)
            if (targets[_stem(m['mesh'] as String)] case final int index)
              PropertyOverride(
                target: LocalId(_gltfSession, index),
                path: 'visible',
                value: BoolValue(m['visible'] as bool? ?? true),
              ),
        ],
      );
      continue;
    }
    final paths = (outputs['meshes'] as List? ?? const []).cast<String>();
    if (paths.length == 1) {
      final visible =
          meshes.isEmpty || (meshes.first['visible'] as bool? ?? true);
      node.instance = PrefabInstanceSpec(
        source: AssetRef('../${paths.first}'),
        overrides: [
          if (!visible)
            PropertyOverride(
              target: const LocalId(_gltfSession, 0),
              path: 'visible',
              value: const BoolValue(false),
            ),
        ],
      );
    } else {
      for (final (i, p) in paths.indexed) {
        final child = NodeSpec(
          id: doc.newId(),
          name: '${a['name']}/${_stem(p)}',
          visible: i < meshes.length
              ? meshes[i]['visible'] as bool? ?? true
              : true,
          instance: PrefabInstanceSpec(source: AssetRef('../$p')),
        );
        doc.addNode(child);
        node.children.add(child.id);
      }
    }
  }

  // 3. Parents, and bone attachments grafted into the target's rig instance.
  for (final a in agents) {
    final attach = a['attachAgent'] as String?;
    if (attach == null) continue;
    final target = byName[attach.toLowerCase()];
    final node = nodeOf[a]!;
    if (target == null || identical(target, node)) continue;
    target.children.add(node.id);
    final attachNode = a['attachNode'] as String;
    if (attachNode == hex64(crc64OfName(attach))) continue; // the target's root
    final targetAgent = agents.firstWhere((x) => identical(nodeOf[x], target));
    final joints =
        skeletonJoints[(targetAgent['skeleton'] as String?)?.toLowerCase()];
    final joint = joints?.entries
        .where((e) => hex64(e.key) == attachNode)
        .map((e) => e.value)
        .firstOrNull;
    if (joint != null && target.instance != null) {
      target.instance!.attachments.add(
        Attachment(node.id, parent: LocalId(_gltfSession, joint)),
      );
    }
  }
  return doc;
}

/// Telltale (right-handed) → .fscene (left-handed): z mirrored.
TrsTransform _trs(Map<String, Object?> a) {
  final t = (a['translation'] as List).cast<num>();
  final r = (a['rotation'] as List).cast<num>();
  return TrsTransform(
    translation: Vector3(t[0].toDouble(), t[1].toDouble(), -t[2].toDouble()),
    rotation: Quaternion(
      -r[0].toDouble(),
      -r[1].toDouble(),
      r[2].toDouble(),
      r[3].toDouble(),
    ),
  );
}

/// Agent (lowercased) → sorted clip paths, from converted animation assets' `via`.
Map<String, List<String>> _clipsByAgent(Map<String, Object?> manifest) {
  final out = <String, Set<String>>{};
  for (final a in (manifest['assets'] as List? ?? const []).cast<Map>()) {
    if (a['kind'] != 'animation' || a['status'] != 'converted') continue;
    final glb = (a['outputs'] as List).cast<String>().firstWhere(
      (o) => o.endsWith('.glb'),
    );
    for (final v in (a['via'] as List? ?? const []).cast<String>()) {
      final agent = v.substring(v.lastIndexOf('@') + 1).toLowerCase();
      (out[agent] ??= {}).add('../$glb');
    }
  }
  return {for (final e in out.entries) e.key: e.value.toList()..sort()};
}

/// Decoded JSON → a .fscene property value (null for null). Non-finite numbers
/// become strings: `writeFscene` refuses NaN and infinities.
PropertyValue? _value(Object? v) => switch (v) {
  null => null,
  bool b => BoolValue(b),
  int i => IntValue(i),
  double d => d.isFinite ? DoubleValue(d) : StringValue('$d'),
  String s => StringValue(s),
  List l => ListValue([
    for (final e in l)
      if (_value(e) case final PropertyValue p) p,
  ]),
  Map m => MapValue({
    for (final e in m.entries)
      if (_value(e.value) case final PropertyValue p) '${e.key}': p,
  }),
  _ => StringValue('$v'),
};

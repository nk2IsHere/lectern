import 'dart:typed_data';

import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';
import 'package:vector_math/vector_math.dart';

/// The session of the prefab-local ids flutter_scene's glTF importer mints
/// (`LocalId(_gltfSession, nodeIndex)`).
const _gltfSession = 0x5ce4e5;

/// Our id session ("mcsm"): fixed, so rebuilding a slice gives identical documents.
const _session = 0x6d63736d;

String _stem(String n) {
  final base = n.substring(n.lastIndexOf('/') + 1);
  return base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;
}

/// A slice manifest (decoded JSON) → its `.fscene` document (see
/// formats/port/slice.md "The .fscene").
///
/// [rigNodes]: rig output path → node name → glTF node index (joints, then mesh nodes).
/// [skeletonJoints]: lowercased skeleton file name → joint name CRC → joint index.
/// [scene]: the 3D scene to build (an episode slice has one per scene);
/// default the manifest's main scene, whose agents may be untagged.
SceneDocument buildSliceScene(
  Map<String, Object?> manifest, {
  required Map<String, Map<String, int>> rigNodes,
  required Map<String, Map<int, int>> skeletonJoints,
  String? scene,
  SliceSceneIndex? index,
}) {
  index ??= SliceSceneIndex(manifest);
  final main = manifest['scene'] as String;
  final sceneName = scene ?? main;
  final idBytes = Uint8List(16);
  idBytes.buffer.asByteData()
    ..setUint64(0, crc64OfName(sceneName), Endian.little)
    ..setUint64(8, crc64OfName('mcsm-slice'), Endian.little);
  final doc = SceneDocument(
    documentId: DocumentId(idBytes),
    allocator: IdAllocator(session: _session),
  )..generator = 'mcsm slice (2d-2)';

  // This scene's agents only: other 3D scenes have their own document, and
  // overlay and UI agents (tagged with their scene) are 2D.
  final agents = [
    for (final a in (manifest['agents'] as List).cast<Map<String, Object?>>())
      if (((a['scene'] as String?) ?? main).toLowerCase() ==
          sceneName.toLowerCase())
        a,
  ];
  final names = {for (final a in agents) (a['name'] as String).toLowerCase()};
  final clips = index.clips;
  final byName = <String, NodeSpec>{};
  final nodeOf = <Map<String, Object?>, NodeSpec>{};

  // Attachments that can't be honoured make the agent a flagged root, never an orphan.
  final attachOf = {
    for (final a in agents)
      (a['name'] as String).toLowerCase(): (a['attachAgent'] as String?)
          ?.toLowerCase(),
  };
  String? invalid(String name) {
    final target = attachOf[name];
    if (target == null) return null;
    if (!names.contains(target)) return 'missing';
    if (target == name) return 'self';
    final seen = {name};
    for (String? cur = target; cur != null; cur = attachOf[cur]) {
      if (!seen.add(cur)) return cur == name ? 'cycle' : null;
    }
    return null;
  }

  final converted = index.converted;

  // 1. One node per agent, in manifest order.
  for (final (i, a) in agents.indexed) {
    final name = a['name'] as String;
    final attach = a['attachAgent'] as String?;
    final attachInvalid = invalid(name.toLowerCase());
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
            if (attachInvalid == 'missing')
              'attachMissing': const BoolValue(true),
            if (attachInvalid != null)
              'attachInvalid': StringValue(attachInvalid),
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
        if (clips[_clipKey(name, a['scene'] as String?)]
            case final List<String> list)
          ComponentSpec(
            'telltale.clips',
            properties: {
              'clips': ListValue([for (final c in list) StringValue(c)]),
            },
          ),
      ],
    );
    doc.addNode(node, root: attach == null || attachInvalid != null);
    byName.putIfAbsent(name.toLowerCase(), () => node);
    nodeOf[a] = node;
  }

  // 2. Instances: rigs with explicit per-mesh visibility; every rigid mesh is a child
  // node of its agent. (A single-root GLB merges into its instance node on compose, so a
  // hidden mesh must never be the agent's own node.)
  for (final a in agents) {
    final node = nodeOf[a]!;
    final meshes = (a['meshes'] as List? ?? const []).cast<Map>();
    final outputs = a['outputs'] as Map? ?? const {};
    final missing = <String>[];
    final rig = outputs['rig'] as String?;
    if (rig != null) {
      if (!converted.contains(rig)) {
        missing.add(rig);
      } else {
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
      }
    } else {
      final paths = (outputs['meshes'] as List? ?? const []).cast<String>();
      for (final (i, p) in paths.indexed) {
        if (!converted.contains(p)) {
          missing.add(p);
          continue;
        }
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
      // Meshes its "D3D Mesh" can switch to at run time (a Lua-built
      // family): hidden; the player shows the one the property names.
      for (final p
          in (outputs['altMeshes'] as List? ?? const []).cast<String>()) {
        if (!converted.contains(p)) continue;
        final child = NodeSpec(
          id: doc.newId(),
          name: '${a['name']}/${_stem(p)}',
          visible: false,
          instance: PrefabInstanceSpec(source: AssetRef('../$p')),
          components: [
            ComponentSpec(
              'telltale.altMesh',
              properties: {'mesh': StringValue('${_stem(p)}.d3dmesh')},
            ),
          ],
        );
        doc.addNode(child);
        node.children.add(child.id);
      }
    }
    if (missing.isNotEmpty) {
      node.components
          .firstWhere((c) => c.type == 'telltale.agent')
          .properties['missingOutputs'] = ListValue([
        for (final m in missing) StringValue(m),
      ]);
    }
  }

  // 3. Parents, and bone attachments grafted into the target's rig instance.
  for (final a in agents) {
    final attach = a['attachAgent'] as String?;
    if (attach == null) continue;
    if (invalid((a['name'] as String).toLowerCase()) != null) continue;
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

/// The lookups of a manifest that [buildSliceScene] reads for each scene.
/// One index serves every scene of the manifest.
class SliceSceneIndex {
  SliceSceneIndex(Map<String, Object?> manifest)
    : clips = _clipsByAgent(manifest),
      // Only outputs that were actually written may be instanced.
      converted = {
        for (final a in (manifest['assets'] as List? ?? const []).cast<Map>())
          if (a['status'] == 'converted')
            for (final o in (a['outputs'] as List? ?? const [])) o as String,
      };
  final Map<String, List<String>> clips;
  final Set<String> converted;
}

/// [_clipsByAgent]'s key: the lowercased agent, `@<scene>` when tagged.
String _clipKey(String agent, String? scene) =>
    scene == null ? agent.toLowerCase() : '$agent@$scene'.toLowerCase();

/// Agent key ([_clipKey]) → sorted clip paths, from converted animation
/// assets' `via` (`…@<agent>`, or `…@<agent>@<scene>` in an episode slice).
Map<String, List<String>> _clipsByAgent(Map<String, Object?> manifest) {
  final out = <String, Set<String>>{};
  for (final a in (manifest['assets'] as List? ?? const []).cast<Map>()) {
    if (a['kind'] != 'animation' || a['status'] != 'converted') continue;
    // Prop clips (skeleton-less agents) are sidecars only: no glTF clip.
    final glb = (a['outputs'] as List)
        .cast<String>()
        .where((o) => o.endsWith('.glb'))
        .firstOrNull;
    if (glb == null) continue;
    for (final v in (a['via'] as List? ?? const []).cast<String>()) {
      final parts = v.split('@');
      final scoped = parts.length > 2 && parts.last.endsWith('.scene');
      final key = scoped
          ? _clipKey(parts[parts.length - 2], parts.last)
          : _clipKey(parts.last, null);
      (out[key] ??= {}).add('../$glb');
    }
  }
  return {for (final e in out.entries) e.key: e.value.toList()..sort()};
}

/// Decoded JSON → a .fscene property value (null for null). Non-finite numbers
/// become strings: `writeFscene` refuses NaN and infinities.
PropertyValue? _value(Object? v) => switch (v) {
  null => null,
  final bool b => BoolValue(b),
  final int i => IntValue(i),
  final double d => d.isFinite ? DoubleValue(d) : StringValue('$d'),
  final String s => StringValue(s),
  final List l => ListValue([
    for (final e in l)
      if (_value(e) case final PropertyValue p) p,
  ]),
  final Map m => MapValue({
    for (final e in m.entries)
      if (_value(e.value) case final PropertyValue p) '${e.key}': p,
  }),
  _ => StringValue('$v'),
};

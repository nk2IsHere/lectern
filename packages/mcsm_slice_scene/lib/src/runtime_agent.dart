import 'dart:typed_data';

import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/scene.dart';
import 'package:prismarine_scene/prismarine_scene.dart' show FileAssetBundle;
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'load.dart';
import 'paths.dart';

const _session = 0x6d63736e;
var _serial = 0;

/// An agent the game creates at run time (`AgentCreate` / `AgentDuplicate`
/// of a mesh or rig agent: S1's menus clone their list buttons) realized the
/// way the slice's scene documents realize their agents
/// (mcsm_convert `buildSliceScene`): a node named [name] with the
/// `telltale.agent` component, its rig as the node's prefab instance, or each
/// rigid mesh as a `<name>/<stem>` child instance. [json] is the agent's
/// manifest-shaped entry (`kind`, `props`, `meshes`, `skeleton`, `outputs`).
/// The node is placed at the origin: the binding writes its placement. An
/// agent with nothing to draw is a bare node (its attachments hang under it).
Future<Node?> loadRuntimeAgent(
  String sliceRoot,
  String name,
  Map<String, Object?> json,
) async {
  final outputs = json['outputs'] as Map? ?? const {};
  final rig = outputs['rig'] as String?;
  final meshPaths = (outputs['meshes'] as List? ?? const []).cast<String>();
  final meshes = (json['meshes'] as List? ?? const []).cast<Map>();
  final idBytes = Uint8List(16)
    ..buffer.asByteData().setUint64(0, ++_serial, Endian.little)
    ..buffer.asByteData().setUint64(8, name.hashCode, Endian.little);
  final doc = SceneDocument(
    documentId: DocumentId(idBytes),
    allocator: IdAllocator(session: _session),
  );
  final node = NodeSpec(
    id: doc.newId(),
    name: name,
    transform: TrsTransform(
      translation: Vector3.zero(),
      rotation: Quaternion.identity(),
    ),
    components: [
      ComponentSpec(
        'telltale.agent',
        properties: {
          'kind': StringValue(json['kind'] as String? ?? ''),
          'index': const IntValue(-1),
          'props': ListValue([
            for (final p in (json['props'] as List? ?? const []))
              StringValue('$p'),
          ]),
          'meshes': ListValue([
            for (final m in meshes) StringValue('${m['mesh']}'),
          ]),
          if (json['skeleton'] case final String sk)
            'skeleton': StringValue(sk),
        },
      ),
    ],
  );
  doc.addNode(node, root: true);
  if (rig != null) {
    node.instance = PrefabInstanceSpec(source: AssetRef(rig));
  } else {
    for (final (i, p) in meshPaths.indexed) {
      final dot = p.lastIndexOf('.'), slash = p.lastIndexOf('/');
      final child = NodeSpec(
        id: doc.newId(),
        name: '$name/${p.substring(slash + 1, dot < 0 ? p.length : dot)}',
        visible: i < meshes.length
            ? meshes[i]['visible'] as bool? ?? true
            : true,
        instance: PrefabInstanceSpec(source: AssetRef(p)),
      );
      doc.addNode(child);
      node.children.add(child.id);
    }
  }
  final composed = await composeSceneAsync(
    doc,
    load: (ref) async => glbDocument(joinPath(sliceRoot, ref.key)),
  );
  final root = await realizeSceneAsync(
    composed,
    registry: telltaleRegistry(),
    bundle: FileAssetBundle(),
  );
  forceNearestSampling(root);
  Node? find(Node n) {
    if (n.name == name) return n;
    for (final c in n.children) {
      if (find(c) case final f?) return f;
    }
    return null;
  }

  final agent = find(root);
  agent?.parent?.remove(agent);
  return agent;
}

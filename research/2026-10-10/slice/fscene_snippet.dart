// Throwaway spike: build a two-node .fscene with a custom component and an
// external .glb prefab reference, write .fscene + .fsceneb, read back, compose.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:scene/scene.dart';
import 'package:vector_math/vector_math.dart';

void main(List<String> args) {
  final outDir = Directory(args.isNotEmpty ? args[0] : 'out')
    ..createSync(recursive: true);

  // Deterministic identity so re-running the converter yields identical bytes.
  final doc = SceneDocument(
    documentId: DocumentId(Uint8List.fromList(List.generate(16, (i) => i))),
    allocator: IdAllocator(session: 0x7e11a1e),
  )..generator = 'mcsm convert (spike)';

  // Node 1: the scene agent as root, carrying scene-level links.
  final root = doc.createNode(
    name: 'adv_forestTreehouse.scene',
    root: true,
    components: [
      ComponentSpec(
        'telltale.agent',
        properties: {
          'record': const StringValue(
            '../json/scene/adv_forestTreehouse.scene.json#agents/0',
          ),
          'parents': ListValue([const StringValue('adv_forestTreehouse.prop')]),
        },
      ),
      ComponentSpec(
        'telltale.scene',
        properties: {
          'dialog': const StringValue('../json/dlog/env_forestTreehouse.dlog.json'),
          'entryNode': const StringValue('cs_treeHouse'),
          'fogColor': const ColorValue(0.694118, 0.607843, 1.0, 1.0),
        },
      ),
    ],
  );

  // Node 2: an agent placed by Scene: Location Info, instancing a mesh .glb.
  final chair = NodeSpec(
    id: doc.newId(),
    name: 'obj_chairTreehouseA',
    transform: TrsTransform(
      translation: Vector3(0.5, 7.0, -4.500004768371582),
      rotation: Quaternion(0.0, -0.707107, 0.0, 0.707107), // x, y, z, w
    ),
    instance: PrefabInstanceSpec(
      // Resolved relative to this document's directory by flutter_scene.
      source: const AssetRef('../meshes/obj_chairTreehouseA.glb'),
      // Example override: hide the prefab root (target = prefab-local id).
      overrides: [
        PropertyOverride(
          target: const LocalId(0x5ce4e5, 0),
          path: 'visible',
          value: const BoolValue(true),
        ),
      ],
    ),
    components: [
      ComponentSpec(
        'telltale.agent',
        properties: {
          'record': const StringValue(
            '../json/scene/adv_forestTreehouse.scene.json#agents/19',
          ),
          'attachAgent': const StringValue('group_treehouse'),
          'attachNode': const StringValue('c6c245b51de3a94e'),
          'startVisible': const BoolValue(true),
        },
      ),
    ],
  );
  doc.addNode(chair);
  root.children.add(chair.id);

  final text = writeFscene(doc);
  final bytes = writeFsceneb(doc);
  File('${outDir.path}/spike.fscene').writeAsStringSync(text);
  File('${outDir.path}/spike.fsceneb').writeAsBytesSync(bytes);

  final reread = readFscene(text);
  print('nodes: ${reread.nodes.length}, roots: ${reread.roots.length}');
  print('.fscene text: ${text.length} chars; .fsceneb: ${bytes.length} bytes');
  print('round-trip identical: ${writeFscene(reread) == text}');
  final rb = readFsceneb(bytes);
  print('fsceneb round-trip identical: ${writeFscene(rb) == text}');

  // Composition needs a resolver; flutter_scene supplies the .glb one (build
  // hook cooks .glb -> .fsceneb). Here a stub stands in for the cooked glb.
  final composed = composeScene(
    reread,
    resolve: (ref) {
      final p = SceneDocument(allocator: IdAllocator(session: 0x5ce4e5));
      p.createNode(name: 'obj_chairTreehouseA.d3dmesh', root: true);
      return p;
    },
  );
  final c = composed.nodes.values.firstWhere(
    (n) => n.name == 'obj_chairTreehouseA',
  );
  print(
    'composed: instance=${c.instance}, components=${c.components.map((x) => x.type).toList()}, '
    'transform=${c.transform.runtimeType}',
  );

  // Non-finite floats cannot be encoded (Telltale data has signaling NaNs).
  try {
    final bad = SceneDocument();
    bad.createNode(
      name: 'nan',
      root: true,
      components: [
        ComponentSpec('telltale.agent', properties: {'f': const DoubleValue(double.nan)}),
      ],
    );
    writeFscene(bad);
    print('NaN: encoded (unexpected)');
  } on FsceneEncodeException catch (e) {
    print('NaN: $e');
  }
}

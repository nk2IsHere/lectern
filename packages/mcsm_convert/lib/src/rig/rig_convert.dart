import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import '../gltf/gltf_builder.dart';
import '../gltf/gltf_validate.dart';
import '../mesh/mesh_convert.dart';
import '../skeleton_nodes.dart';

/// One mesh of a character rig, with its default visibility (`Mesh <stem> - Visible`).
class RigMesh {
  const RigMesh(this.name, this.mesh, {this.visible = true});
  final String name;
  final MeshS1 mesh;
  final bool visible;
}

/// A character (skeleton + its D3D Mesh List) → one GLB: a root node [name] holding the
/// joint tree and one node per mesh. Skinned meshes share one skin; meshes without a
/// bone palette stay unskinned under the root. Mesh nodes carry `extras.visible`.
Uint8List convertRigS1(
  SkeletonInfo skeleton,
  List<RigMesh> meshes, {
  required String name,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
}) {
  final b = GltfBuilder();
  final root = b.addNode({'name': name});
  final joints = addSkeletonNodes(b, skeleton, names);
  final skin = addSkinS1(b, skeleton, joints);
  final children = [joints.first];
  for (final m in meshes) {
    final added = addMeshS1(
      b,
      m.mesh,
      skeleton: skeleton,
      textures: textures,
      names: names,
    );
    children.add(
      b.addNode({
        'name': m.name,
        'mesh': ?added.mesh,
        if (added.skinned) 'skin': skin,
        'extras': {'visible': m.visible},
      }),
    );
  }
  ((b.json['nodes'] as List)[root] as Map)['children'] = children;
  b.setScene([root]);
  final glb = b.toGlb();
  final p = readGlb(glb);
  final problems = validateGltf(p.json, p.bin);
  if (problems.isNotEmpty) {
    throw TelltaleFormatError(
      'rig $name: invalid glTF: ${problems.take(3).join('; ')}',
    );
  }
  return glb;
}

import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

import '../mesh/mesh_convert.dart';
import '../mesh/t3_mesh_convert.dart';
import '../skeleton_nodes.dart';

/// One mesh of a character rig, with its default visibility (`Mesh <stem> - Visible`).
class RigMesh {
  const RigMesh(this.name, this.mesh, {this.visible = true});
  final String name;
  final D3dMesh mesh;
  final bool visible;
}

/// One S2 mesh of a character rig, with its default visibility.
class T3RigMesh {
  const T3RigMesh(this.name, this.mesh, {this.visible = true});
  final String name;
  final T3Mesh mesh;
  final bool visible;
}

/// A character (skeleton + its meshes) → one GLB whose scene [name] has the joint tree and
/// one node per mesh as roots (glTF wants skinned mesh nodes at the root). Skinned meshes
/// share one skin; meshes without a bone palette stay unskinned. Mesh nodes carry
/// `extras.visible`.
Uint8List convertD3dMeshRig(
  SkeletonInfo skeleton,
  List<RigMesh> meshes, {
  required String name,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
}) => _convertRig(skeleton, name, [
  for (final m in meshes)
    (
      m.name,
      m.visible,
      (GltfBuilder b) => addD3dMesh(
        b,
        m.mesh,
        skeleton: skeleton,
        textures: textures,
        names: names,
      ),
    ),
], names);

/// [convertD3dMeshRig] for S2 meshes: the same rig file.
Uint8List convertT3MeshRig(
  SkeletonInfo skeleton,
  List<T3RigMesh> meshes, {
  required String name,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
  int? Function(MetaPropertySet material)? blendMode,
}) => _convertRig(skeleton, name, [
  for (final m in meshes)
    (
      m.name,
      m.visible,
      (GltfBuilder b) => addT3Mesh(
        b,
        m.mesh,
        skeleton: skeleton,
        textures: textures,
        blendMode: blendMode,
        names: names,
      ),
    ),
], names);

Uint8List _convertRig(
  SkeletonInfo skeleton,
  String name,
  List<(String, bool, ({int? mesh, bool skinned}) Function(GltfBuilder))>
  meshes,
  SymbolNames? names,
) {
  final b = GltfBuilder(generator: 'mcsm_convert');
  final joints = addSkeletonNodes(b, skeleton, names);
  final skin = addD3dMeshSkin(b, skeleton, joints);
  final roots = [joints.first];
  for (final (meshName, visible, add) in meshes) {
    final added = add(b);
    roots.add(
      b.addNode({
        'name': meshName,
        'mesh': ?added.mesh,
        if (added.skinned) 'skin': skin,
        'extras': {'visible': visible},
      }),
    );
  }
  b.setScene(roots, name: name);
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

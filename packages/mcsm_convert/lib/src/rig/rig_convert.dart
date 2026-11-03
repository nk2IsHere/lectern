import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import '../gltf/gltf_builder.dart';
import '../gltf/gltf_validate.dart';
import '../mesh/mesh_convert.dart';
import '../mesh/mesh_convert_s2.dart';
import '../skeleton_nodes.dart';

/// One mesh of a character rig, with its default visibility (`Mesh <stem> - Visible`).
class RigMesh {
  const RigMesh(this.name, this.mesh, {this.visible = true});
  final String name;
  final MeshS1 mesh;
  final bool visible;
}

/// One S2 mesh of a character rig, with its default visibility.
class RigMeshS2 {
  const RigMeshS2(this.name, this.mesh, {this.visible = true});
  final String name;
  final MeshS2 mesh;
  final bool visible;
}

/// A character (skeleton + its meshes) → one GLB whose scene [name] has the joint tree and
/// one node per mesh as roots (glTF wants skinned mesh nodes at the root). Skinned meshes
/// share one skin; meshes without a bone palette stay unskinned. Mesh nodes carry
/// `extras.visible`.
Uint8List convertRigS1(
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
      (GltfBuilder b) => addMeshS1(
        b,
        m.mesh,
        skeleton: skeleton,
        textures: textures,
        names: names,
      ),
    ),
], names);

/// [convertRigS1] for S2 meshes: the same rig file.
Uint8List convertRigS2(
  SkeletonInfo skeleton,
  List<RigMeshS2> meshes, {
  required String name,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
  int? Function(MetaPropertySet material)? blendMode,
}) => _convertRig(skeleton, name, [
  for (final m in meshes)
    (
      m.name,
      m.visible,
      (GltfBuilder b) => addMeshS2(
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
  final b = GltfBuilder();
  final joints = addSkeletonNodes(b, skeleton, names);
  final skin = addSkinS1(b, skeleton, joints);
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

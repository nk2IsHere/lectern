import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

/// glTF node name for a joint symbol; mesh skins and animation clips must agree.
String jointName(int symbol, SymbolNames? names) =>
    names?.nameOf(symbol) ?? hex64(symbol);

/// Adds one node per joint (rest pose, hierarchy) and returns their node indices.
List<int> addSkeletonNodes(
  GltfBuilder b,
  SkeletonInfo skeleton,
  SymbolNames? names,
) {
  final first = (b.json['nodes'] as List?)?.length ?? 0;
  final joints = skeleton.joints;
  return [
    for (var i = 0; i < joints.length; i++)
      b.addNode({
        'name': jointName(joints[i].name, names),
        'translation': joints[i].localPos,
        'rotation': joints[i].localQuat,
        // glTF forbids empty arrays: leaf joints omit children.
        if (joints.any((c) => c.parentIndex == i))
          'children': [
            for (var c = 0; c < joints.length; c++)
              if (joints[c].parentIndex == i) first + c,
          ],
      }),
  ];
}

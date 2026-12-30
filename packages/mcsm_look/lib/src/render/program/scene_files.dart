// What the look of a mod learns from the files of a scene. A mod that is a
// program cannot read them itself, as the readers of the archives and of the
// textures are native code of Lectern.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look_host.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart' show readMeshParts;
import 'package:prismarine_assets/prismarine_assets.dart' show readKtx2;
import 'package:vector_math/vector_math_64.dart';

import '../texture_texels.dart';

// alloc-cold: once per scene.
/// Returns the bytes of the file of [scene] and of those of [meshes] in the game
/// data of [folder], 0 for one that is not there.
List<int> sceneFileSizes(String folder, String scene, List<LookMesh> meshes) =>
    [
      sliceGameFile(folder, 'scenes/$scene.fscene')?.length ?? 0,
      for (final m in meshes)
        sliceGameFile(folder, 'meshes/${m.stem}.glb')?.length ?? 0,
    ];

// alloc-cold: once per scene, in an isolate of its own.
/// Reads the meshes of a scene and gives them to the mail at an address.
void giveSceneGeometry((String, String, List<LookMesh>, int) from) {
  final (folder, scene, meshes, address) = from;
  final mail = NativeMail.at(address);
  try {
    mail.give(readSceneGeometry(folder, scene, meshes).toBytes());
  } on Object catch (e) {
    mail.fail(e);
  }
}

// alloc-cold: once per scene, off the frame.
/// Reads [meshes] with their textures and the places of the agents of [scene]
/// from the game data of [folder].
SceneGeometry readSceneGeometry(
  String folder,
  String scene,
  List<LookMesh> meshes,
) {
  final parts = <ScenePart>[], textures = <String, SceneTexture?>{};
  for (final m in meshes) {
    for (final p in readMeshParts(folder, m.stem, m.world)) {
      final stem = p.texture;
      if (stem != null) {
        textures.putIfAbsent(stem, () => _textureOf(folder, stem));
      }
      parts.add(
        ScenePart(
          positions: p.positions,
          indices: p.indices,
          normals: p.normals,
          uvs: p.uvs,
          texture: stem,
          color: p.color,
          alphaCutoff: p.alphaCutoff,
          blends: p.blends,
          doubleSided: p.doubleSided,
        ),
      );
    }
  }
  return SceneGeometry(
    parts: parts,
    textures: {
      for (final MapEntry(:key, :value) in textures.entries) key: ?value,
    },
    places: scenePlaces(folder, scene),
  );
}

// alloc-cold: once per scene.
/// Returns the places that the file of [scene] gives its agents, empty without
/// such a file. The agents of a running game stand elsewhere at each start and
/// the size of the cells would change with them.
List<ScenePlace> scenePlaces(String folder, String scene) {
  final file = sliceGameFile(folder, 'scenes/$scene.fscene');
  if (file == null) return const [];
  final json = jsonDecode(utf8.decode(file.bytes())) as Map;
  final nodes = (json['nodes'] as Map).cast<String, Map<Object?, Object?>>();
  final out = <ScenePlace>[];
  void walk(Object? id, Matrix4 parent) {
    final node = nodes[id];
    if (node == null) return;
    final world = parent * _placeOf(node['transform']) as Matrix4;
    final components = node['components'];
    if (components is List &&
        components.any((c) => (c as Map)['type'] == 'telltale.agent')) {
      final t = world.getTranslation();
      // The file has the z axis the other way round.
      out.add((name: '${node['name']}', at: [t.x, t.y, -t.z]));
    }
    for (final c in node['children'] as List? ?? const []) {
      walk(c, world);
    }
  }

  for (final id in json['roots'] as List) {
    walk(id, Matrix4.identity());
  }
  return out;
}

Matrix4 _placeOf(Object? transform) {
  final trs = transform is Map ? transform['trs'] : null;
  if (trs is! Map) return Matrix4.identity();
  List<double> of(String k) => [
    for (final v in trs[k] as List) (v as num).toDouble(),
  ];
  final t = of('t'), r = of('r'), s = of('s');
  return Matrix4.compose(
    Vector3(t[0], t[1], t[2]),
    Quaternion(r[0], r[1], r[2], r[3]),
    Vector3(s[0], s[1], s[2]),
  );
}

/// The texture [stem] at a small mip level, or null when the game data has
/// none that can be read.
SceneTexture? _textureOf(String folder, String stem) {
  final file = sliceTextureFile(folder, stem);
  if (file == null || !isKtx2Texture(file)) return null;
  final k = readKtx2(file.bytes());
  var level = 0, w = k.width, h = k.height;
  while (level + 1 < k.levels.length && math.max(w, h) > 64) {
    level++;
    w = math.max(1, w >> 1);
    h = math.max(1, h >> 1);
  }
  final texels = ktx2LevelRgba8(k, level);
  return texels.length < w * h * 4
      ? null
      : SceneTexture(w, h, Uint8List.sublistView(texels, 0, w * h * 4));
}

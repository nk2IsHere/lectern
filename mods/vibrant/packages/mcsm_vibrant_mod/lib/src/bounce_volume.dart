// The voxel copy of a scene for the bounce light, from the converted meshes
// and textures of the sets that the renderer draws.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart' show readKtx2;
import 'package:prismarine_gi/prismarine_gi.dart';
import 'package:vector_math/vector_math_64.dart';

import 'material_table.dart';

/// The parts that a volume is built from. An isolate can receive it.
typedef BounceSet = ({
  String folder,
  List<LookMesh> meshes,
  String materials,
  List<double>? box,
  int cells,
  int probes,
});

// alloc-cold: once per scene, in an isolate of its own.
/// Builds the volume of [set] or returns null for a scene without a mesh in
/// its box. The materials file `set.materials` gives the light that a block
/// emits. A see-through material lets the light through and has no cell.
GiVolume? buildBounceVolume(BounceSet set) {
  final table = MaterialTable.read(File(set.materials).readAsStringSync());
  final textures = <String, GiTexture?>{};
  final meshes = <GiMesh>[
    for (final m in set.meshes) ..._meshesOf(set.folder, m, table, textures),
  ];
  if (meshes.isEmpty) return null;
  final b = set.box;
  try {
    return buildGiVolumeOf(
      meshes,
      min: b == null ? null : Vector3(b[0], b[1], b[2]),
      max: b == null ? null : Vector3(b[3], b[4], b[5]),
      maxCells: set.cells,
      maxProbes: set.probes,
    );
  } on ArgumentError {
    return null;
  }
}

// alloc-cold: as above.
List<GiMesh> _meshesOf(
  String folder,
  LookMesh mesh,
  MaterialTable table,
  Map<String, GiTexture?> textures,
) {
  // A character moves and gives no light back.
  if (mesh.stem.startsWith('sk')) return const [];
  final file = sliceGameFile(folder, 'meshes/${mesh.stem}.glb');
  if (file == null) return const [];
  final glb = _Glb(file.bytes());
  final json = glb.json;
  // A moving part of a set.
  if (json['skins'] != null) return const [];
  final materials = _maps(json['materials']), images = _maps(json['images']);
  final sources = _maps(json['textures']);
  final positions = <int, Float32List>{}, normals = <int, Float32List>{};
  final out = <GiMesh>[];
  final world = Matrix4.fromList([for (final v in mesh.world) v.toDouble()]);
  final p = Vector3.zero();
  Float32List moved(int accessor, {required bool point}) {
    final v = Float32List.fromList(glb.floats(accessor));
    for (var i = 0; i + 2 < v.length; i += 3) {
      p.setValues(v[i], v[i + 1], v[i + 2]);
      point ? world.transform3(p) : world.rotate3(p);
      v
        ..[i] = p.x
        ..[i + 1] = p.y
        ..[i + 2] = p.z;
    }
    return v;
  }

  for (final prim in _maps(_maps(json['meshes']).firstOrNull?['primitives'])) {
    final attributes = (prim['attributes'] as Map).cast<String, Object?>();
    final position = attributes['POSITION'], indices = prim['indices'];
    if (position is! int || indices is! int) continue;
    final at = prim['material'];
    final m = at is int && at < materials.length
        ? materials[at]
        : const <String, Object?>{};
    if (m['alphaMode'] == 'BLEND') continue;
    final pbr = switch (m['pbrMetallicRoughness']) {
      final Map<Object?, Object?> v => v,
      _ => const <Object?, Object?>{},
    };
    final stem = _imageOf(pbr['baseColorTexture'], sources, images);
    final values = table.ofTexture(stem ?? '');
    // The sky and the painted backgrounds are no blocks.
    if (values.shipped || values.water != null) continue;
    final uv = attributes['TEXCOORD_0'], normal = attributes['NORMAL'];
    final factor = switch (pbr['baseColorFactor']) {
      final List<Object?> f => [for (final v in f) (v! as num).toDouble()],
      _ => const [1.0, 1.0, 1.0, 1.0],
    };
    out.add(
      GiMesh(
        positions: positions[position] ??= moved(position, point: true),
        normals: normal is int
            ? normals[normal] ??= moved(normal, point: false)
            : null,
        uvs: uv is int ? glb.floats(uv) : null,
        indices: glb.indices(indices),
        texture: stem == null
            ? null
            : textures.putIfAbsent(stem, () => _texture(folder, stem)),
        color: factor,
        alphaCutoff: m['alphaMode'] == 'MASK'
            ? ((m['alphaCutoff'] as num?) ?? 0.5).toDouble()
            : 0,
        doubleSided: m['doubleSided'] == true,
        emission: values.emissive > 0 ? _emissionOf(values) : null,
      ),
    );
  }
  return out;
}

double Function(double, double, double) _emissionOf(SurfaceValues v) =>
    (r, g, b) => math.sqrt(math.max(r, math.max(g, b))) > v.emissiveFrom
    ? v.emissive
    : 0;

String? _imageOf(
  Object? texture,
  List<Map<String, Object?>> sources,
  List<Map<String, Object?>> images,
) {
  final index = texture is Map ? texture['index'] : null;
  if (index is! int || index >= sources.length) return null;
  final s = sources[index], extensions = s['extensions'];
  final basis = extensions is Map ? extensions['KHR_texture_basisu'] : null;
  final source = s['source'] ?? (basis is Map ? basis['source'] : null);
  if (source is! int || source >= images.length) return null;
  final uri = images[source]['uri'];
  if (uri is! String) return null;
  final name = Uri.decodeComponent(uri.split('/').last);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? name : name.substring(0, dot);
}

/// The texture [stem] at a small mip level, or null when the game data has
/// none that can be read.
GiTexture? _texture(String folder, String stem) {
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
  return texels.length < w * h * 4 ? null : GiTexture.srgb(w, h, texels);
}

List<Map<String, Object?>> _maps(Object? list) => list is List
    ? [for (final m in list) (m! as Map).cast<String, Object?>()]
    : const [];

/// The JSON and the binary part of a glb with the reads of its accessors.
class _Glb {
  factory _Glb(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    final n = d.getUint32(12, Endian.little);
    final json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + n)),
    );
    return _Glb._(
      (json as Map).cast<String, Object?>(),
      ByteData.sublistView(bytes, 28 + n),
    );
  }
  _Glb._(this.json, this._data);
  final Map<String, Object?> json;
  final ByteData _data;
  late final _accessors = _maps(json['accessors']);
  late final _views = _maps(json['bufferViews']);

  (int, int, int, int) _place(int accessor, int bytes) {
    final a = _accessors[accessor], v = _views[a['bufferView']! as int];
    final width = switch (a['type']) {
      'SCALAR' => 1,
      'VEC2' => 2,
      'VEC3' => 3,
      _ => 4,
    };
    return (
      ((v['byteOffset'] as int?) ?? 0) + ((a['byteOffset'] as int?) ?? 0),
      (v['byteStride'] as int?) ?? width * bytes,
      a['count']! as int,
      width,
    );
  }

  Float32List floats(int accessor) {
    if (_accessors[accessor]['componentType'] != 5126) {
      throw const FormatException('A converted mesh has no floats.');
    }
    final (at, stride, count, width) = _place(accessor, 4);
    final out = Float32List(count * width);
    for (var i = 0; i < count; i++) {
      for (var c = 0; c < width; c++) {
        out[i * width + c] = _data.getFloat32(
          at + i * stride + c * 4,
          Endian.little,
        );
      }
    }
    return out;
  }

  Uint32List indices(int accessor) {
    final wide = _accessors[accessor]['componentType'] == 5125;
    final (at, stride, count, _) = _place(accessor, wide ? 4 : 2);
    return Uint32List.fromList([
      for (var i = 0; i < count; i++)
        wide
            ? _data.getUint32(at + i * stride, Endian.little)
            : _data.getUint16(at + i * stride, Endian.little),
    ]);
  }
}

// The converted meshes of a scene as triangles in world units.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:vector_math/vector_math_64.dart';

/// The triangles of a mesh that share a material. Each list is read at its
/// first use.
final class MeshPart {
  MeshPart._(
    this._mesh,
    this._attributes,
    this._indices,
    this._material,
    this._sets,
  );
  final _MovedMesh _mesh;

  /// The numbers of the texture coordinates by what they are for.
  final Map<Object?, Object?> _sets;
  final Map<String, Object?> _attributes, _material;
  final int _indices;

  /// Three floats per vertex in world units, and the triangles.
  late final Float32List positions = _mesh.points(
    _attributes['POSITION']! as int,
  );
  late final Uint32List indices = _mesh.file.indices(_indices);

  /// The normal of each vertex in the world, or null.
  late final Float32List? normals = switch (_attributes['NORMAL']) {
    final int n => _mesh.normals(n),
    _ => null,
  };

  /// Two floats per vertex for [texture], or null.
  late final Float32List? uvs = switch (_attributes['TEXCOORD_0']) {
    final int n => _mesh.file.floats(n),
    _ => null,
  };

  /// The base texture's file without its folder and extension, or null.
  late final String? texture = _mesh.file.imageOf(_pbr['baseColorTexture']);

  /// The file of the map with the baked light without its folder and extension,
  /// and two floats per vertex for it, or null.
  late final String? lightMap = switch (_material['extras']) {
    {'textures': {'lightmap': final String uri}} => _stemOf(uri),
    _ => null,
  };
  late final Float32List? lightUvs =
      switch (_attributes['TEXCOORD_${_sets['lightmap']}']) {
        final int n => _mesh.file.floats(n),
        _ => null,
      };

  /// The factor of the texture in linear light with its alpha.
  late final List<double> color = switch (_pbr['baseColorFactor']) {
    final List<Object?> f => [for (final v in f) (v! as num).toDouble()],
    _ => const [1.0, 1.0, 1.0, 1.0],
  };

  /// Whether what is behind the surface shows through it.
  bool get blends => _material['alphaMode'] == 'BLEND';

  /// The alpha under which a texel is a hole, 0 for none.
  double get alphaCutoff => _material['alphaMode'] == 'MASK'
      ? ((_material['alphaCutoff'] as num?) ?? 0.5).toDouble()
      : 0;

  bool get doubleSided => _material['doubleSided'] == true;

  late final Map<Object?, Object?> _pbr =
      switch (_material['pbrMetallicRoughness']) {
        final Map<Object?, Object?> v => v,
        _ => const <Object?, Object?>{},
      };
}

// alloc-cold: once per scene, off the frame.
/// Returns the parts of the mesh [stem] of the game data in [folder] at the
/// matrix [world]. A mesh with a skeleton moves and has none without [skinned],
/// which reads it as it was built, also from the file of a rig. One without a
/// file or a triangle has none.
List<MeshPart> readMeshParts(
  String folder,
  String stem,
  Float32List world, {
  bool skinned = false,
}) {
  final own = sliceGameFile(folder, 'meshes/$stem.glb');
  final file =
      own ?? (skinned ? sliceGameFile(folder, 'rigs/$stem.glb') : null);
  if (file == null) return const [];
  final glb = _Glb(file.bytes());
  final json = glb.json;
  if (json['skins'] != null && !skinned || !glb.hasData) return const [];
  final materials = _maps(json['materials']);
  final mesh = _MovedMesh(
    glb,
    Matrix4.fromList([for (final v in world) v.toDouble()]),
  );
  return [
    // The first mesh of a file is the one that draws, the others are copies of
    // it. A rig has a mesh for each of its parts.
    for (final m in _maps(json['meshes']).take(own == null ? 1 << 20 : 1))
      for (final p in _maps(m['primitives']))
        if ((p['attributes'], p['indices']) case (
          final Map<Object?, Object?> attributes,
          final int indices,
        ) when attributes['POSITION'] is int)
          MeshPart._(
            mesh,
            attributes.cast<String, Object?>(),
            indices,
            switch (p['material']) {
              final int at when at < materials.length => materials[at],
              _ => const {},
            },
            switch (m['extras']) {
              {'uvSets': final Map<Object?, Object?> sets} => sets,
              _ => const {},
            },
          ),
  ];
}

List<Map<String, Object?>> _maps(Object? list) => list is List
    ? [for (final m in list) (m! as Map).cast<String, Object?>()]
    : const [];

/// The name of the file at [uri] without its folder and extension.
String _stemOf(String uri) {
  final name = Uri.decodeComponent(uri.split('/').last);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? name : name.substring(0, dot);
}

/// A mesh file at a place of the world.
final class _MovedMesh {
  _MovedMesh(this.file, this.world);
  final _Glb file;
  final Matrix4 world;

  /// The lists by their accessor, which the parts of a mesh share.
  final _points = <int, Float32List>{}, _normals = <int, Float32List>{};

  Float32List points(int accessor) =>
      _points[accessor] ??= _moved(accessor, world.transform3);
  Float32List normals(int accessor) =>
      _normals[accessor] ??= _moved(accessor, world.rotate3);

  Float32List _moved(int accessor, Vector3 Function(Vector3) move) {
    final v = Float32List.fromList(file.floats(accessor)), p = Vector3.zero();
    for (var i = 0; i + 2 < v.length; i += 3) {
      p.setValues(v[i], v[i + 1], v[i + 2]);
      move(p);
      v
        ..[i] = p.x
        ..[i + 1] = p.y
        ..[i + 2] = p.z;
    }
    return v;
  }
}

/// The JSON and the binary part of a glb with the reads of its accessors.
final class _Glb {
  factory _Glb(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    final n = d.getUint32(12, Endian.little);
    final json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + n)),
    );
    return _Glb._(
      (json as Map).cast<String, Object?>(),
      ByteData.sublistView(bytes, math.min(28 + n, bytes.length)),
    );
  }
  _Glb._(this.json, this._data);
  final Map<String, Object?> json;
  final ByteData _data;
  bool get hasData => _data.lengthInBytes > 0;
  late final _accessors = _maps(json['accessors']);
  late final _views = _maps(json['bufferViews']);
  late final _textures = _maps(json['textures']);
  late final _images = _maps(json['images']);

  String? imageOf(Object? texture) {
    final index = texture is Map ? texture['index'] : null;
    if (index is! int || index >= _textures.length) return null;
    final s = _textures[index], extensions = s['extensions'];
    final basis = extensions is Map ? extensions['KHR_texture_basisu'] : null;
    final source = s['source'] ?? (basis is Map ? basis['source'] : null);
    if (source is! int || source >= _images.length) return null;
    final uri = _images[source]['uri'];
    return uri is String ? _stemOf(uri) : null;
  }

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

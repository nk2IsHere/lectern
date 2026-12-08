import 'dart:math';
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

import '../skeleton_nodes.dart';
import 'mesh_convert.dart';
import 't3_material_keys.dart';

/// S2 D3DMesh → GLB, the same kind of file as S1's meshes (see
/// formats/telltale/visual/meshes.md "D3DMesh, S2"): the attributes glTF names, every other one as a `_<SEMANTIC><set>`
/// attribute, one primitive per default batch, the shadow batches as index
/// accessors in the mesh extras, and each material's properties in its
/// extras.
///
/// [blendMode] gives a material's `Material - Blend Mode` through its prop
/// chain (the parents are other files); without it every material stays
/// glTF's default, opaque.
Uint8List convertT3Mesh(
  T3Mesh mesh, {
  SkeletonInfo? skeleton,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
  int? Function(MetaPropertySet material)? blendMode,
}) {
  final b = GltfBuilder(generator: 'mcsm_convert');
  final added = addT3Mesh(
    b,
    mesh,
    skeleton: skeleton,
    textures: textures,
    names: names,
    blendMode: blendMode,
  );
  if (added.mesh == null) {
    // glTF meshes need >= 1 primitive: an empty source mesh becomes a named empty node.
    b.setScene([
      b.addNode({'name': mesh.name}),
    ]);
    return b.toGlb();
  }
  final jointNodes = added.skinned
      ? addSkeletonNodes(b, skeleton!, names)
      : const <int>[];
  final skin = added.skinned ? addD3dMeshSkin(b, skeleton!, jointNodes) : null;
  final meshNode = b.addNode({
    'name': mesh.name,
    'mesh': added.mesh,
    'skin': ?skin,
  });
  b.setScene([meshNode, if (jointNodes.isNotEmpty) jointNodes.first]);
  return b.toGlb();
}

/// Adds [mesh] to [b] (no nodes). JOINTS_0 index [skeleton]'s joints in
/// order, as [addD3dMesh]'s do, so one skin serves a rig's meshes.
({int? mesh, bool skinned}) addT3Mesh(
  GltfBuilder b,
  T3Mesh mesh, {
  SkeletonInfo? skeleton,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
  int? Function(MetaPropertySet material)? blendMode,
}) {
  final defaults = [
    for (final x in mesh.batches)
      if (!x.shadow) x,
  ];
  final position = mesh.attribute(T3VertexSemantic.position);
  if (mesh.vertexCount == 0 || defaults.isEmpty || position == null) {
    return (mesh: null, skinned: false);
  }
  final keyNames = CompositeSymbolNames([t3MaterialKeyNames, ?names]);
  final attrs = <String, int>{};
  final used = <T3VertexAttribute>{position};
  final pos = mesh.decode(position);
  attrs['POSITION'] = b.addFloatAccessor(pos, 'VEC3', minMax: true);
  final triangles = [for (final x in defaults) mesh.batchIndices(x)];
  final repaired = <String, int>{};
  Float32List? normals;
  if (mesh.attribute(T3VertexSemantic.normal) case final a?) {
    final (n, zero) = _unitXyz(mesh.decode(a), a.format.count);
    if (zero.isNotEmpty) {
      _repairZeroNormals(pos, triangles, n, zero);
      repaired['repairedZeroNormals'] = zero.length;
    }
    attrs['NORMAL'] = b.addFloatAccessor(n, 'VEC3');
    used.add(a);
    normals = n;
  }
  if (mesh.attribute(T3VertexSemantic.tangent) case final a?) {
    final t = mesh.decode(a);
    var fixed = 0;
    for (var v = 0; v < mesh.vertexCount; v++) {
      t[v * 4 + 3] = t[v * 4 + 3] < 0 ? -1 : 1;
      final x = t[v * 4], y = t[v * 4 + 1], z = t[v * 4 + 2];
      final l = sqrt(x * x + y * y + z * z);
      final (ox, oy, oz) = l > 0
          ? (x / l, y / l, z / l)
          : _orthogonalTo(
              normals?[v * 3] ?? 0,
              normals?[v * 3 + 1] ?? 0,
              normals?[v * 3 + 2] ?? 1,
            );
      if (l == 0) fixed++;
      t[v * 4] = ox;
      t[v * 4 + 1] = oy;
      t[v * 4 + 2] = oz;
    }
    if (fixed > 0) repaired['repairedZeroTangents'] = fixed;
    attrs['TANGENT'] = b.addFloatAccessor(t, 'VEC4');
    used.add(a);
  }
  // TEXCOORD_n numbered from 0 in set order; extras.uvSets names each
  // `uv<set>` (set 5 is the lightmap UV, 4 probably Enlighten's).
  final uvSets = <String, int>{};
  final uvs =
      mesh.attributes
          .where((a) => a.semantic == T3VertexSemantic.texCoord)
          .toList()
        ..sort((x, y) => x.set.compareTo(y.set));
  for (final a in uvs) {
    attrs['TEXCOORD_${uvSets.length}'] = b.addFloatAccessor(
      mesh.decode(a),
      'VEC2',
    );
    uvSets['uv${a.set}'] = uvSets.length;
    used.add(a);
  }
  // Vertex colour is data to S2's shaders (sway weights, a vertex alpha), not
  // a tint: glTF's COLOR_n multiplies base colour, and black data would draw
  // black, so it goes under a name of its own (`_COLOR_<set>`).
  for (final set in const [0, 1]) {
    if (mesh.attribute(T3VertexSemantic.color, set) case final a?
        when a.format == T3VertexFormat.un8x4) {
      attrs['_COLOR_$set'] = b.addUByte4Accessor(
        mesh.bytes(a),
        normalized: true,
      );
      used.add(a);
    }
  }
  final skinned = skeleton != null && _addSkin(b, mesh, skeleton, attrs, used);
  // Nothing is dropped: the rest (a second normal set, blend data of an
  // unskinned conversion) travels as float custom attributes.
  for (final a in mesh.attributes) {
    if (used.contains(a)) continue;
    attrs['_${a.semantic.name.toUpperCase()}${a.set}'] = b.addFloatAccessor(
      mesh.decode(a),
      const ['SCALAR', 'VEC2', 'VEC3', 'VEC4'][a.format.count - 1],
    );
  }

  final texCache = <int, int?>{};
  int? textureIndex(int crc) => texCache.putIfAbsent(crc, () {
    final tb = textures?.call(crc);
    if (tb == null) return null;
    return b.addTexture(
      addTextureImage(b, tb.uri),
      b.addSampler(nearest: tb.nearest, wrapS: tb.wrapS, wrapT: tb.wrapT),
    );
  });
  final materials = <int, int>{};
  int material(int i) => materials.putIfAbsent(i, () {
    final m = mesh.materials[i];
    final tex = m.textures;
    final diffuse = tex[materialDiffuseTextureKey];
    final props = m.properties;
    bool flag(int key) =>
        props?.groups.any(
          (g) => g.entries.any((e) => e.$1 == key && e.$2 == true),
        ) ??
        false;
    final mode = props == null ? null : blendMode?.call(props);
    return b.addMaterial({
      'name': '${mesh.name}#m$i',
      'pbrMetallicRoughness': {
        'metallicFactor': 0.0,
        'roughnessFactor': 1.0,
        if (diffuse != null &&
            uvSets['uv0'] != null &&
            textureIndex(diffuse) != null)
          'baseColorTexture': {
            'index': textureIndex(diffuse),
            if (uvSets['uv0'] != 0) 'texCoord': uvSets['uv0'],
          },
      },
      // The same BlendMode enum as S1's sets, mapped as S1's are
      // (formats/telltale/visual/materials.md "Blend states"): alpha-test
      // modes cut, the blending ones blend (glTF has no additive mode).
      if (mode != null) ...{
        'alphaMode': switch (mode) {
          <= 0 => 'OPAQUE',
          2 || 3 || 4 => 'MASK',
          _ => 'BLEND',
        },
        if (mode >= 2 && mode <= 4) 'alphaCutoff': 0.5,
      },
      'doubleSided': flag(materialDoubleSidedKey),
      'extras': {
        'telltale': metaToJson(m.raw, names: names),
        if (props != null) 'material': _properties(props, keyNames, names),
        'textures': {
          for (final MapEntry(:key, :value) in tex.entries)
            keyNames.nameOf(key) ?? hex64(key):
                textures?.call(value)?.uri ??
                names?.nameOf(value) ??
                hex64(value),
        },
      },
    });
  });

  final prims = [
    for (final x in defaults)
      {
        'attributes': attrs,
        'indices': b.addIndexAccessor(
          Uint16List.fromList(mesh.batchIndices(x)),
        ),
        'material': material(x.material),
        'extras': {'telltale': metaToJson(x.raw, names: names)},
      },
  ];
  final shadow = [
    for (final x in mesh.batches)
      if (x.shadow)
        {
          'indices': b.addIndexAccessor(
            Uint16List.fromList(mesh.batchIndices(x)),
          ),
          'material': material(x.material),
          'telltale': metaToJson(x.raw, names: names),
        },
  ];
  final meshIndex = b.addMesh(
    mesh.name,
    prims,
    extras: {
      'version': mesh.raw['mVersion'],
      if (uvSets.isNotEmpty) 'uvSets': uvSets,
      'attributes': [
        for (final a in mesh.attributes)
          {'semantic': a.semantic.name, 'set': a.set, 'format': a.format.name},
      ],
      'meshData': _meshDataExtras(mesh, names),
      'lightmap': {
        for (final k in const [
          'mLightmapUVGenerationType',
          'mLightmapTexelAreaPerSurfaceArea',
          'mLightmapGlobalScale',
          'mLightmapTexCoordVersion',
          'mLightmapTextureWidth',
          'mLightmapTextureHeight',
          'mLODParamCRC',
        ])
          if (mesh.raw.fields.containsKey(k)) k: metaToJson(mesh.raw[k]),
      },
      if (shadow.isNotEmpty) 'shadowBatches': shadow,
      ...repaired,
    },
  );
  return (mesh: meshIndex, skinned: skinned);
}

/// T3MeshData's members other than the batches and materials the GLB
/// already holds, as typed JSON (bounds, bone entries, palette, flags,
/// vertex streams, UV transforms).
Map<String, Object?> _meshDataExtras(T3Mesh mesh, SymbolNames? names) {
  final md = mesh.data;
  return {
    for (final MapEntry(:key, :value) in md.fields.entries)
      if (key != 'mLODs' && key != 'mMaterials')
        key: metaToJson(value, names: names),
    'lods': [
      for (final lod in (md['mLODs'] as List).cast<MetaObject>())
        {
          for (final MapEntry(:key, :value) in lod.fields.entries)
            if (!key.startsWith('mBatches'))
              key: metaToJson(value, names: names),
        },
    ],
    'texCoordTransforms': [
      for (final (set, t)
          in (md.extra['texCoordTransforms'] as List).cast<(int, MetaObject)>())
        {'set': set, 'scale': t['mScale'], 'offset': t['mOffset']},
    ],
  };
}

/// A material PropertySet as JSON: parents, then each property by key name
/// (or hex) with its type and typed value.
Map<String, Object?> _properties(
  MetaPropertySet p,
  SymbolNames keyNames,
  SymbolNames? names,
) => {
  'version': p.version,
  'flags': p.flags,
  'parents': [for (final x in p.parents) names?.nameOf(x) ?? hex64(x)],
  'properties': {
    for (final g in p.groups)
      for (final (k, v) in g.entries)
        keyNames.nameOf(k) ?? hex64(k): {
          'type': g.typeName,
          'value': metaToJson(v, names: names),
        },
  },
};

/// JOINTS_0 / WEIGHTS_0: blend index k names palette bone k (no ×3, unlike
/// S1), weights UN16 normalised; a vertex whose weights are all 0 takes its
/// first bone fully. Returns false when the mesh has no palette or blend data.
bool _addSkin(
  GltfBuilder b,
  T3Mesh mesh,
  SkeletonInfo skeleton,
  Map<String, int> attrs,
  Set<T3VertexAttribute> used,
) {
  final bi = mesh.attribute(T3VertexSemantic.blendIndex);
  final bw = mesh.attribute(T3VertexSemantic.blendWeight);
  if (!mesh.skinned || bi == null) return false;
  final palette = [
    for (final s in mesh.bones)
      skeleton.indexOf(s) ??
          (throw TelltaleFormatError(
            '${mesh.name}: palette bone ${hex64(s)} not in skeleton',
          )),
  ];
  final idx = mesh.bytes(bi);
  final w = bw == null ? null : mesh.decode(bw);
  final joints = Uint16List(mesh.vertexCount * 4);
  final weights = Float32List(mesh.vertexCount * 4);
  for (var v = 0; v < mesh.vertexCount; v++) {
    var sum = 0.0;
    for (var k = 0; k < 4; k++) {
      sum += w == null ? (k == 0 ? 1 : 0) : w[v * 4 + k];
    }
    for (var k = 0; k < 4; k++) {
      final raw = w == null ? (k == 0 ? 1.0 : 0.0) : w[v * 4 + k];
      final weight = sum > 0 ? raw / sum : (k == 0 ? 1.0 : 0.0);
      final local = idx[v * 4 + k];
      if (weight > 0 && local >= palette.length) {
        throw TelltaleFormatError(
          '${mesh.name}: blend index $local beyond the ${palette.length}-bone palette',
        );
      }
      // Zero-weight slots must not reference a joint (glTF validator warning otherwise).
      joints[v * 4 + k] = weight > 0 ? palette[local] : 0;
      weights[v * 4 + k] = weight;
    }
  }
  attrs['JOINTS_0'] = b.addUShort4Accessor(joints);
  attrs['WEIGHTS_0'] = b.addFloatAccessor(weights, 'VEC4');
  used.addAll([bi, ?bw]);
  return true;
}

/// The xyz of [count]-wide vectors made unit length, and the vertices whose
/// vector is zero.
(Float32List, List<int>) _unitXyz(Float32List d, int count) {
  final n = d.length ~/ count;
  final out = Float32List(n * 3);
  final zero = <int>[];
  for (var v = 0; v < n; v++) {
    final x = d[v * count], y = d[v * count + 1], z = d[v * count + 2];
    final l = x * x + y * y + z * z;
    if (l == 0) zero.add(v);
    final inv = l > 0 ? 1 / sqrt(l) : 0.0;
    out[v * 3] = x * inv;
    out[v * 3 + 1] = y * inv;
    out[v * 3 + 2] = z * inv;
  }
  return (out, zero);
}

/// glTF requires unit normals; a zero one takes the area-weighted normal of
/// the triangles using its vertex, else +Y (as S1's converter does).
void _repairZeroNormals(
  Float32List p,
  List<Uint16List> triangles,
  Float32List out,
  List<int> zero,
) {
  final acc = {for (final v in zero) v: Float64List(3)};
  for (final idx in triangles) {
    for (var i = 0; i + 2 < idx.length; i += 3) {
      final a = idx[i], b = idx[i + 1], c = idx[i + 2];
      if (!acc.containsKey(a) && !acc.containsKey(b) && !acc.containsKey(c)) {
        continue;
      }
      double d(int v, int k) => p[v * 3 + k] - p[a * 3 + k];
      final cx = d(b, 1) * d(c, 2) - d(b, 2) * d(c, 1);
      final cy = d(b, 2) * d(c, 0) - d(b, 0) * d(c, 2);
      final cz = d(b, 0) * d(c, 1) - d(b, 1) * d(c, 0);
      for (final v in {a, b, c}) {
        final s = acc[v];
        if (s == null) continue;
        s[0] += cx;
        s[1] += cy;
        s[2] += cz;
      }
    }
  }
  for (final MapEntry(key: v, value: s) in acc.entries) {
    final l = sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
    final (x, y, z) = l > 1e-12
        ? (s[0] / l, s[1] / l, s[2] / l)
        : (0.0, 1.0, 0.0);
    out[v * 3] = x;
    out[v * 3 + 1] = y;
    out[v * 3 + 2] = z;
  }
}

/// A unit vector perpendicular to unit vector (x, y, z).
(double, double, double) _orthogonalTo(double x, double y, double z) {
  final (ax, ay, az) = x.abs() < 0.9 ? (1.0, 0.0, 0.0) : (0.0, 1.0, 0.0);
  final d = ax * x + ay * y + az * z;
  final (ox, oy, oz) = (ax - d * x, ay - d * y, az - d * z);
  final l = sqrt(ox * ox + oy * oy + oz * oz);
  return (ox / l, oy / l, oz / l);
}

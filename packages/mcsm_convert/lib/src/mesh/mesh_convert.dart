import 'dart:math';
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

import '../skeleton_nodes.dart';

/// The URI of the converted texture [stem] in a mesh or material file of a
/// slice, relative to its folder.
String textureImageUri(String stem) => '../textures/$stem.ktx2';

/// The glTF image of a converted texture at [uri]. The file holds the
/// texels as the game stored them, BC blocks among them, which no glTF
/// extension describes (the KTX2-only design in docs/superpowers/specs).
Map<String, Object?> textureImage(String uri) => {
  'uri': uri,
  'mimeType': 'image/ktx2',
};

/// Adds the image of [uri] ([textureImage]) to [b]. Returns its index.
int addTextureImage(GltfBuilder b, String uri) {
  final i = b.addImage(uri);
  (b.json['images']! as List)[i] = textureImage(uri);
  return i;
}

class TextureBinding {
  const TextureBinding(
    this.uri, {
    required this.nearest,
    required this.wrapS,
    required this.wrapT,
  });
  final String uri;
  final bool nearest;
  final String wrapS, wrapT;
}

const _slotNames = {
  1: 'lightmap',
  2: 'normal',
  3: 'environment',
  4: 'detail',
  11: 'emissive',
};

Object? _plain(Object? v) => switch (v) {
  final MetaSymbol s => hex64(s.crc),
  final MetaHandle h => hex64(h.crc),
  final MetaObject o => {
    for (final e in o.fields.entries) e.key: _plain(e.value),
  },
  final List l => [for (final e in l) _plain(e)],
  final MetaF32Bits b => 'f32:${b.bits.toRadixString(16)}',
  _ => v,
};

List<double> _v3(Object? v) => switch (v) {
  final List l => [for (final x in l.take(3)) (x as num).toDouble()],
  final MetaObject o => [
    for (final k in const ['x', 'y', 'z']) (o[k] as num).toDouble(),
  ],
  _ => const [0.0, 0.0, 0.0],
};

List<double> _v4(Object? v) => switch (v) {
  final List l => [for (final x in l.take(4)) (x as num).toDouble()],
  final MetaObject o => [
    for (final k in const ['x', 'y', 'z', 'w']) (o[k] as num).toDouble(),
  ],
  _ => const [0.0, 0.0, 0.0, 1.0],
};

/// The mesh's local transform palettes (`mLocalTransformPalettes`,
/// D3DMesh::LocalTransformEntry {Transform, mCameraFacingType}): a set with
/// `mLocalTransformPaletteIndex` ≥ 0 is drawn through its palette's entries
/// instead of the agent's rotation (type 0 faces the camera; see
/// formats/telltale/visual/meshes.md "How the exe draws a local-transform
/// palette set"). S1 has three such meshes, all type 0: fx_haloWitherstormStageB,
/// fx_haloEndermanA (one entry) and fx_witherstormDamageLightBeam (39).
List<List<Map<String, Object?>>> _localTransformPalettes(D3dMesh mesh) => [
  for (final p
      in ((mesh.raw['mLocalTransformPalettes'] as List?) ?? const [])
          .cast<List>())
    [
      for (final e in p.cast<MetaObject>())
        {
          'rotation': _v4((e['mTransform'] as MetaObject)['mRot']),
          'translation': _v3((e['mTransform'] as MetaObject)['mTrans']),
          'cameraFacing': (e['mCameraFacingType'] as num).toInt(),
        },
    ],
];

Map<String, Object?> _bounds(D3dMesh mesh, SymbolNames? names) {
  final box = mesh.raw['mBoundingBox'];
  final sphere = mesh.raw['mBoundingSphere'];
  final palettes = (mesh.raw['mBonePalettes'] as List?) ?? const [];
  final local = _localTransformPalettes(mesh);
  return {
    if (local.isNotEmpty) 'localTransformPalettes': local,
    if (box is MetaObject)
      'boundingBox': {'min': _v3(box['mMin']), 'max': _v3(box['mMax'])},
    // The receiver sphere of the shadow passes' screen-tile grid, merged
    // from the object's meshes' spheres (see formats/telltale/visual/
    // shadows.md "Receivers mark cells").
    if (sphere is MetaObject)
      'boundingSphere': {
        'center': _v3(sphere['mCenter']),
        'radius': (sphere['mRadius'] as num).toDouble(),
      },
    if (palettes.isNotEmpty)
      'bonePalettes': [
        for (final p in palettes.cast<List>())
          for (final e in p.cast<MetaObject>())
            {
              'bone': switch (e['mBoneName']) {
                final MetaSymbol b => names?.nameOf(b.crc) ?? hex64(b.crc),
                _ => null,
              },
              'center': _v3((e['mBoundingSphere'] as MetaObject)['mCenter']),
              'radius': ((e['mBoundingSphere'] as MetaObject)['mRadius'] as num)
                  .toDouble(),
              'verts': (e['mNumVerts'] as num).toInt(),
            },
      ],
  };
}

/// glTF requires unit normals; some source vertices carry (0,0,0) (mostly on degenerate
/// triangles). Use the area-weighted normal of the triangles using the vertex, else +Y.
void _repairZeroNormals(D3dMesh mesh, Float32List out, List<int> zero) {
  final p = mesh.attribute(0);
  final pc = mesh.component(0)!.count;
  final acc = {for (final v in zero) v: Float64List(3)};
  for (final set in mesh.sets) {
    for (
      var i = set.startIndex;
      i < set.startIndex + 3 * set.numPrimitives;
      i += 3
    ) {
      final a = mesh.indices[i],
          b = mesh.indices[i + 1],
          c = mesh.indices[i + 2];
      if (!acc.containsKey(a) && !acc.containsKey(b) && !acc.containsKey(c)) {
        continue;
      }
      double d(int v, int k) => p[v * pc + k] - p[a * pc + k];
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

/// S1 D3DMesh → GLB (see formats/telltale/visual/meshes.md "D3DMesh, S1").
Uint8List convertD3dMesh(
  D3dMesh mesh, {
  SkeletonInfo? skeleton,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
}) {
  final b = GltfBuilder(generator: 'mcsm_convert');
  final added = addD3dMesh(
    b,
    mesh,
    skeleton: skeleton,
    textures: textures,
    names: names,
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

/// One skin over [jointNodes] (one per skeleton joint, in skeleton order) with inverse bind
/// matrices from the skeleton's global rest pose; returns the skin index.
int addD3dMeshSkin(GltfBuilder b, SkeletonInfo skeleton, List<int> jointNodes) {
  final globals = <Float64List>[];
  for (final j in skeleton.joints) {
    final local = mat4Compose(j.localPos, j.localQuat);
    globals.add(
      j.parentIndex < 0 ? local : mat4Mul(globals[j.parentIndex], local),
    );
  }
  final ibm = Float32List(16 * skeleton.joints.length);
  for (var i = 0; i < globals.length; i++) {
    ibm.setRange(i * 16, i * 16 + 16, mat4InvertAffine(globals[i]));
  }
  return b.addSkin({
    'joints': jointNodes,
    'inverseBindMatrices': b.addMatrixAccessor(ibm),
    'skeleton': jointNodes.first,
  });
}

/// Adds [mesh]'s attributes, materials and primitives to [b] (no nodes). Returns the glTF
/// mesh index (null for an empty source mesh) and whether JOINTS_0/WEIGHTS_0 were written:
/// they index [skeleton]'s joints in order, so the caller's skin must list joints that way.
({int? mesh, bool skinned}) addD3dMesh(
  GltfBuilder b,
  D3dMesh mesh, {
  SkeletonInfo? skeleton,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
}) {
  if (mesh.vertexCount == 0 || mesh.sets.isEmpty) {
    return (mesh: null, skinned: false);
  }
  final attrs = <String, int>{};
  final used = <int>{0}; // source slots that became a glTF attribute
  attrs['POSITION'] = b.addFloatAccessor(
    mesh.attribute(0),
    'VEC3',
    minMax: true,
  );
  var repairedNormals = 0, repairedTangents = 0;
  Float32List? normals;
  if (mesh.component(2) != null) {
    final n = mesh.attribute(2);
    final c = mesh.component(2)!.count;
    final out = Float32List(mesh.vertexCount * 3);
    final zero = <int>[];
    for (var v = 0; v < mesh.vertexCount; v++) {
      final x = n[v * c], y = n[v * c + 1], z = n[v * c + 2];
      final l = (x * x + y * y + z * z);
      if (l == 0) zero.add(v);
      final inv = l > 0 ? 1 / sqrt(l) : 0.0;
      out[v * 3] = x * inv;
      out[v * 3 + 1] = y * inv;
      out[v * 3 + 2] = z * inv;
    }
    if (zero.isNotEmpty) {
      _repairZeroNormals(mesh, out, zero);
      repairedNormals = zero.length;
    }
    attrs['NORMAL'] = b.addFloatAccessor(out, 'VEC3');
    used.add(2);
    normals = out;
  }
  if (mesh.component(7)?.count == 4) {
    final t = mesh.attribute(7);
    for (var v = 0; v < mesh.vertexCount; v++) {
      t[v * 4 + 3] = t[v * 4 + 3] < 0 ? -1 : 1;
      final x = t[v * 4], y = t[v * 4 + 1], z = t[v * 4 + 2];
      final l = sqrt(x * x + y * y + z * z);
      if (l > 0) {
        t[v * 4] = x / l;
        t[v * 4 + 1] = y / l;
        t[v * 4 + 2] = z / l;
      } else {
        // glTF needs unit tangents; some sources store (0,0,0). Any unit vector ⟂ normal keeps TBN valid.
        final (ox, oy, oz) = _orthogonalTo(
          normals == null ? 0.0 : normals[v * 3],
          normals == null ? 0.0 : normals[v * 3 + 1],
          normals == null ? 1.0 : normals[v * 3 + 2],
        );
        t[v * 4] = ox;
        t[v * 4 + 1] = oy;
        t[v * 4 + 2] = oz;
        repairedTangents++;
      }
    }
    attrs['TANGENT'] = b.addFloatAccessor(t, 'VEC4');
    used.add(7);
  }
  // glTF numbers TEXCOORD_n contiguously from 0; the source slot of each set goes to mesh extras.
  final uvSets = <String, int>{};
  for (final (slot, name) in const [
    (1, 'uv0'),
    (9, 'lightmap'),
    (10, 'detail'),
  ]) {
    if (mesh.component(slot)?.count == 2) {
      attrs['TEXCOORD_${uvSets.length}'] = b.addFloatAccessor(
        mesh.attribute(slot),
        'VEC2',
      );
      uvSets[name] = uvSets.length;
      used.add(slot);
    }
  }
  if (mesh.component(5)?.count == 4) {
    attrs['COLOR_0'] = b.addUByte4Accessor(
      mesh.attributeBytes(5),
      normalized: true,
    );
    used.add(5);
  }
  var repairedToonNormals = 0;
  if (mesh.component(8)?.count == 3) {
    // The outline hull's NORMAL (below): unit length, as glTF wants; the
    // outline VS normalises World3x3·NORMAL1, so only the direction counts.
    // A zero one takes the vertex normal, else +Y.
    final t = mesh.attribute(8);
    for (var v = 0; v < mesh.vertexCount; v++) {
      final x = t[v * 3], y = t[v * 3 + 1], z = t[v * 3 + 2];
      final l = sqrt(x * x + y * y + z * z);
      if (l > 0) {
        t[v * 3] = x / l;
        t[v * 3 + 1] = y / l;
        t[v * 3 + 2] = z / l;
      } else {
        t[v * 3] = normals == null ? 0.0 : normals[v * 3];
        t[v * 3 + 1] = normals == null ? 1.0 : normals[v * 3 + 1];
        t[v * 3 + 2] = normals == null ? 0.0 : normals[v * 3 + 2];
        repairedToonNormals++;
      }
    }
    attrs['_TOON_NORMAL'] = b.addFloatAccessor(t, 'VEC3');
    used.add(8);
  }

  var skinned = false;
  if (skeleton != null &&
      mesh.bonePalettes.isNotEmpty &&
      mesh.component(4) != null) {
    final blend = mesh.attributeBytes(4);
    final bc = mesh.component(4)!.count;
    final joints = Uint16List(mesh.vertexCount * 4);
    final weights = Float32List(mesh.vertexCount * 4);
    final w = mesh.component(3) != null ? mesh.attribute(3) : null;
    final wc = mesh.component(3)?.count ?? 0;
    // Each vertex takes its bones from the palette of the set that indexes it (not the set's
    // vertex range). A vertex indexed by sets that bind it differently can't share attributes.
    final assigned = List<bool>.filled(mesh.vertexCount, false);
    final js = Uint16List(4);
    // Same precision as WEIGHTS_0, so conflicting bindings compare exactly.
    final ws = Float32List(4);
    for (final set in mesh.sets) {
      if (set.bonePalette < 0) continue;
      final pal = mesh.bonePalettes[set.bonePalette];
      for (
        var i = set.startIndex;
        i < set.startIndex + 3 * set.numPrimitives;
        i++
      ) {
        final v = mesh.indices[i];
        js.fillRange(0, 4, 0);
        ws.fillRange(0, 4, 0);
        var sum = 0.0;
        for (var k = 0; k < (w == null ? 1 : 4); k++) {
          final local = blend[v * bc + k] ~/ 3;
          if (local >= pal.length) {
            throw TelltaleFormatError(
              '${mesh.name}: blend index ${blend[v * bc + k]} beyond palette ${set.bonePalette}',
            );
          }
          final sym = pal[local];
          js[k] =
              skeleton.indexOf(sym) ??
              (throw TelltaleFormatError(
                '${mesh.name}: palette bone ${hex64(sym)} not in skeleton',
              ));
          ws[k] = w == null ? 1.0 : w[v * wc + k].abs();
          sum += ws[k];
        }
        for (var k = 0; k < 4; k++) {
          if (sum > 0) ws[k] /= sum;
          // Zero-weight slots must not reference a joint (glTF validator warning otherwise).
          if (ws[k] == 0) js[k] = 0;
        }
        if (assigned[v]) {
          for (var k = 0; k < 4; k++) {
            if (joints[v * 4 + k] != js[k] || weights[v * 4 + k] != ws[k]) {
              throw TelltaleFormatError(
                '${mesh.name}: vertex $v is bound differently by two triangle sets',
              );
            }
          }
          continue;
        }
        assigned[v] = true;
        for (var k = 0; k < 4; k++) {
          joints[v * 4 + k] = js[k];
          weights[v * 4 + k] = ws[k];
        }
      }
    }
    attrs['JOINTS_0'] = b.addUShort4Accessor(joints);
    attrs['WEIGHTS_0'] = b.addFloatAccessor(weights, 'VEC4');
    used.addAll([3, 4]);
    skinned = true;
  }

  // Nothing is dropped: any other source slot (unknown 6/11/12, or blend data of an unskinned
  // conversion) travels as a float custom attribute _SLOT<n>.
  for (var slot = 0; slot < 13; slot++) {
    final c = mesh.component(slot);
    if (c == null || used.contains(slot)) continue;
    attrs['_SLOT$slot'] = b.addFloatAccessor(
      mesh.attribute(slot),
      const ['SCALAR', 'VEC2', 'VEC3', 'VEC4'][c.count - 1],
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

  final prims = <Map<String, Object?>>[];
  final warnings = <String>[];
  final localPalettes = _localTransformPalettes(mesh);
  for (var s = 0; s < mesh.sets.length; s++) {
    final set = mesh.sets[s];
    final idx = Uint16List.sublistView(
      mesh.indices,
      set.startIndex,
      set.startIndex + 3 * set.numPrimitives,
    );
    D3dTextureRef? ref(int slot) {
      final i = set.txIndex[slot];
      return i >= 0 && i < mesh.textures[slot].length
          ? mesh.textures[slot][i]
          : null;
    }

    final diffuse = ref(0);
    final alpha = set.raw['mAlphaMode'] as int;
    Map<String, Object?> material({bool hull = false, int? entry}) => {
      'name': hull
          ? '${mesh.name}#$s#hull'
          : entry != null
          ? '${mesh.name}#$s@$entry'
          : '${mesh.name}#$s',
      'pbrMetallicRoughness': {
        'metallicFactor': 0.0,
        'roughnessFactor': 1.0,
        if (diffuse != null &&
            uvSets['uv0'] != null &&
            textureIndex(diffuse.texture) != null)
          'baseColorTexture': {
            'index': textureIndex(diffuse.texture),
            if (uvSets['uv0'] != 0) 'texCoord': uvSets['uv0'],
          },
      },
      'alphaMode': switch (alpha) {
        0 => 'OPAQUE',
        2 || 3 || 4 => 'MASK',
        _ => 'BLEND',
      },
      if (alpha >= 2 && alpha <= 4) 'alphaCutoff': 0.5,
      'doubleSided': set.flags & 0x10 != 0,
      'extras': {
        'telltale': {
          ...?_plain(set.raw) as Map?,
          if (hull) 'outlineHull': true,
          'localTransformEntry': ?entry,
        },
        'textures': {
          for (final e in _slotNames.entries)
            if (ref(e.key) != null)
              e.value:
                  textures?.call(ref(e.key)!.texture)?.uri ??
                  hex64(ref(e.key)!.texture),
        },
      },
    };
    // A set drawn through a local transform palette of several entries
    // picks its entry per vertex (slot 4, the palette's register: 3 per
    // 4×3 matrix, one matrix uploaded per entry): one primitive per
    // entry, its material naming the entry, so each can be placed alone.
    final ltPalette =
        (set.raw['mLocalTransformPaletteIndex'] as num?)?.toInt() ?? -1;
    final ltSize = ltPalette >= 0 && ltPalette < localPalettes.length
        ? localPalettes[ltPalette].length
        : 0;
    if (ltSize > 1 && mesh.component(4) != null) {
      final reg = mesh.attribute(4);
      final rc = mesh.component(4)!.count;
      final byEntry = <int, List<int>>{};
      for (var t = 0; t < idx.length; t += 3) {
        final e = (reg[idx[t] * rc] / 3).round();
        if (e < 0 || e >= ltSize) {
          warnings.add(
            'set $s: palette register ${reg[idx[t] * rc]} beyond $ltSize entries',
          );
        }
        byEntry.putIfAbsent(e, () => []).addAll(idx.sublist(t, t + 3));
      }
      for (final e in byEntry.keys.toList()..sort()) {
        prims.add({
          'attributes': attrs,
          'indices': b.addIndexAccessor(Uint16List.fromList(byEntry[e]!)),
          'material': b.addMaterial(material(entry: e)),
        });
      }
      continue;
    }
    final indices = b.addIndexAccessor(Uint16List.fromList(idx));
    prims.add({
      'attributes': attrs,
      'indices': indices,
      'material': b.addMaterial(material()),
    });
    // SceneToonOutline2's inverted hull: with bits 20 and 21, the set again
    // on its own indices and positions (and skin), the toon normal as NORMAL
    // so the engine skins it like vs 4036/4040, UVs and vertex colour when
    // its program reads the diffuse alpha. The outline takes the set's
    // feature mask: ALPHA_TEST kills by diffuse.a × COLOR0.w (modes 2–4,
    // 11–14), and VAR_ALPHA (modes 1, 2, 8–10) writes that product as the
    // hull's alpha, through the set's sTextureMatrix (see formats/telltale/
    // visual/post.md "Toon outline" and "Blended sets").
    final readsAlpha =
        (alpha >= 1 && alpha <= 4) || (alpha >= 8 && alpha <= 14);
    if (set.flags & 0x300000 == 0x300000) {
      final toon = attrs['_TOON_NORMAL'];
      if (toon == null) {
        warnings.add('set $s: toon outline with no _TOON_NORMAL, no hull');
      } else {
        prims.add({
          'attributes': {
            'POSITION': attrs['POSITION'],
            'NORMAL': toon,
            'JOINTS_0': ?attrs['JOINTS_0'],
            'WEIGHTS_0': ?attrs['WEIGHTS_0'],
            if (readsAlpha) 'TEXCOORD_0': ?attrs['TEXCOORD_0'],
            if (readsAlpha) 'COLOR_0': ?attrs['COLOR_0'],
          },
          'indices': indices,
          'material': b.addMaterial(material(hull: true)),
        });
      }
    }
  }
  final meshIndex = b.addMesh(
    mesh.name,
    prims,
    extras: {
      if (uvSets.isNotEmpty) 'uvSets': uvSets,
      // The shadow caster bounds: the stored box (rigid agents) and each
      // bone-palette entry's bone, bind-pose sphere and vertex count (skinned;
      // see formats/telltale/visual/shadows.md "Type 3").
      ..._bounds(mesh, names),
      if (repairedNormals > 0) 'repairedZeroNormals': repairedNormals,
      if (repairedTangents > 0) 'repairedZeroTangents': repairedTangents,
      if (repairedToonNormals > 0)
        'repairedZeroToonNormals': repairedToonNormals,
      if (warnings.isNotEmpty) 'warnings': warnings,
    },
  );
  return (mesh: meshIndex, skinned: skinned);
}

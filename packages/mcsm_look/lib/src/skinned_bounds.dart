import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'glb_source.dart';

/// A skinned mesh's exact pose-independent bounds for culling: per skin
/// joint, the box (in that joint's space) of `inverseBind · v` over every
/// bind-pose vertex v the joint skins with a non-zero weight.
///
/// A linear-blend vertex is `Σ wᵢ·(Jᵢ·Bᵢ)·v` with Σ wᵢ = 1, so it lies in the
/// convex hull of the points `Jᵢ·(Bᵢ·v)`, each inside joint i's box placed
/// by its current world transform Jᵢ: the union of the placed boxes bounds
/// the posed mesh whatever the pose (joint scales included). The bone-palette
/// spheres the exe bounds an agent by don't: a vertex is often outside the
/// sphere of a bone it is weighted to (up to 0.29 in the S1 rigs, [LOCAL]).
class SkinnedMeshBounds {
  SkinnedMeshBounds._(this.boxes, this.inverseBinds);

  /// The inverse binds the boxes were taken with (a skin that skins with
  /// other ones can't use them).
  final List<Matrix4> inverseBinds;

  /// Per skin joint index: min x, y, z, max x, y, z in the joint's space;
  /// null for a joint that skins no vertex.
  final List<Float64List?> boxes;

  /// Bounds from a primitive set's vertex streams: [positions] (xyz per
  /// vertex), [joints] and [weights] (4 per vertex) and the skin's
  /// [inverseBinds]. Null when a vertex's weights don't sum to 1 (± 1e-3) or
  /// name a joint the skin doesn't have: the hull argument fails there.
  static SkinnedMeshBounds? fromVertices(
    Iterable<({List<double> positions, List<int> joints, List<double> weights})>
    primitives,
    List<Matrix4> inverseBinds,
  ) {
    final boxes = List<Float64List?>.filled(inverseBinds.length, null);
    for (final p in primitives) {
      final n = p.positions.length ~/ 3;
      if (p.joints.length < n * 4 || p.weights.length < n * 4) return null;
      for (var v = 0; v < n; v++) {
        final x = p.positions[v * 3],
            y = p.positions[v * 3 + 1],
            z = p.positions[v * 3 + 2];
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          final w = p.weights[v * 4 + k];
          if (w < 0) return null;
          sum += w;
          if (w == 0) continue;
          final j = p.joints[v * 4 + k];
          if (j < 0 || j >= inverseBinds.length) return null;
          final m = inverseBinds[j].storage;
          // Column-major: local = B · (x, y, z, 1).
          final lx = m[0] * x + m[4] * y + m[8] * z + m[12];
          final ly = m[1] * x + m[5] * y + m[9] * z + m[13];
          final lz = m[2] * x + m[6] * y + m[10] * z + m[14];
          final b = boxes[j] ??= Float64List.fromList([
            double.infinity,
            double.infinity,
            double.infinity,
            double.negativeInfinity,
            double.negativeInfinity,
            double.negativeInfinity,
          ]);
          if (lx < b[0]) b[0] = lx;
          if (ly < b[1]) b[1] = ly;
          if (lz < b[2]) b[2] = lz;
          if (lx > b[3]) b[3] = lx;
          if (ly > b[4]) b[4] = ly;
          if (lz > b[5]) b[5] = lz;
        }
        if ((sum - 1).abs() > 1e-3) return null;
      }
    }
    return SkinnedMeshBounds._(boxes, List.unmodifiable(inverseBinds));
  }

  /// F·[m]·F with F = diag(1, 1, −1): a matrix as flutter_scene's importer
  /// bakes a glTF into its native frame (GltfCoordinatePolicy.bakeNative,
  /// which also negates every position's z).
  static Matrix4 mirrorZ(Matrix4 m) {
    final r = m.clone();
    for (var c = 0; c < 4; c++) {
      for (var row = 0; row < 4; row++) {
        if ((c == 2) != (row == 2)) {
          r.storage[c * 4 + row] = -m.storage[c * 4 + row];
        }
      }
    }
    return r;
  }

  /// [b] (min x, y, z, max x, y, z) with z negated: a joint box in the frame
  /// [mirrorZ] bakes (B′·v′ = F·B·F·F·v = F·(B·v)).
  static Float64List mirrorBox(Float64List b) =>
      Float64List.fromList([b[0], b[1], -b[5], b[3], b[4], -b[2]]);

  /// Grows [out] (min x, y, z, max x, y, z; world) by joint [j]'s box placed
  /// by [world] (the joint's current world transform).
  void addPlaced(int j, Matrix4 world, Float64List out) {
    final b = boxes[j];
    if (b != null) placeBox(b, world, out);
  }

  /// Grows [out] (min x, y, z, max x, y, z) by the box [b] (same layout)
  /// through [world]: its centre moved, its half extents through |M|.
  static void placeBox(Float64List b, Matrix4 world, Float64List out) {
    final m = world.storage;
    final cx = (b[0] + b[3]) * 0.5, cy = (b[1] + b[4]) * 0.5;
    final cz = (b[2] + b[5]) * 0.5;
    final ex = (b[3] - b[0]) * 0.5, ey = (b[4] - b[1]) * 0.5;
    final ez = (b[5] - b[2]) * 0.5;
    for (var r = 0; r < 3; r++) {
      final c = m[r] * cx + m[4 + r] * cy + m[8 + r] * cz + m[12 + r];
      final e = m[r].abs() * ex + m[4 + r].abs() * ey + m[8 + r].abs() * ez;
      if (c - e < out[r]) out[r] = c - e;
      if (c + e > out[3 + r]) out[3 + r] = c + e;
    }
  }

  /// Every skinned glTF mesh in [glbPath] by name (`<mesh>.d3dmesh`), with
  /// the inverse binds of the skin its node uses; meshes whose bounds can't
  /// be had (no single skin, unnormalized weights) are left out.
  static Map<String, SkinnedMeshBounds> readGlb(String glbPath) =>
      fromGlb(GlbSource.read(glbPath));

  /// [readGlb] of a GLB already open (its bytes read only when it has
  /// skins).
  static Map<String, SkinnedMeshBounds> fromGlb(GlbSource glb) {
    final j = glb.json;
    final len = glb.jsonLength;
    final skins = (j['skins'] as List?)?.cast<Map>() ?? const [];
    if (skins.isEmpty) return const {};
    final data = ByteData.sublistView(glb.bytes);
    final binStart = 20 + len + 8;
    final views = (j['bufferViews'] as List).cast<Map>();
    final accessors = (j['accessors'] as List).cast<Map>();
    const comps = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16};

    /// An accessor's values as doubles (normalized integers scaled).
    List<double> floats(int i) {
      final a = accessors[i];
      final v = views[a['bufferView'] as int];
      final n = comps[a['type']]!;
      final type = a['componentType'] as int;
      final size = switch (type) {
        5126 || 5125 => 4,
        5123 || 5122 => 2,
        _ => 1,
      };
      final stride = (v['byteStride'] as int?) ?? size * n;
      final base =
          binStart +
          ((v['byteOffset'] as int?) ?? 0) +
          ((a['byteOffset'] as int?) ?? 0);
      final count = a['count'] as int;
      final norm = a['normalized'] == true;
      final out = List<double>.filled(count * n, 0);
      for (var k = 0; k < count; k++) {
        for (var c = 0; c < n; c++) {
          final o = base + k * stride + c * size;
          final x = switch (type) {
            5126 => data.getFloat32(o, Endian.little),
            5125 => data.getUint32(o, Endian.little).toDouble(),
            5123 => data.getUint16(o, Endian.little) / (norm ? 65535 : 1),
            5122 => data.getInt16(o, Endian.little) / (norm ? 32767 : 1),
            5121 => data.getUint8(o) / (norm ? 255 : 1),
            _ => data.getInt8(o) / (norm ? 127 : 1),
          };
          out[k * n + c] = x;
        }
      }
      return out;
    }

    final meshes = (j['meshes'] as List?)?.cast<Map>() ?? const [];
    final skinOf = <int, int?>{};
    for (final n in ((j['nodes'] as List?) ?? const []).cast<Map>()) {
      final m = n['mesh'], s = n['skin'];
      if (m is! int) continue;
      // A mesh drawn under two different skins has no single inverse bind.
      skinOf[m] = skinOf.containsKey(m) && skinOf[m] != s ? null : s as int?;
    }
    final out = <String, SkinnedMeshBounds>{};
    for (final MapEntry(key: mi, value: si) in skinOf.entries) {
      if (si == null) continue;
      final skin = skins[si];
      final ibm = skin['inverseBindMatrices'];
      final jointCount = (skin['joints'] as List).length;
      final inv = ibm is int
          ? () {
              final f = floats(ibm);
              return [
                for (var k = 0; k < jointCount; k++)
                  Matrix4.fromList(f.sublist(k * 16, k * 16 + 16)),
              ];
            }()
          : List.generate(jointCount, (_) => Matrix4.identity());
      final m = meshes[mi];
      final prims =
          <
            ({List<double> positions, List<int> joints, List<double> weights})
          >[];
      var skinned = true;
      for (final p in (m['primitives'] as List).cast<Map>()) {
        final at = (p['attributes'] as Map).cast<String, Object?>();
        if (at['JOINTS_0'] is! int || at['WEIGHTS_0'] is! int) {
          skinned = false;
          break;
        }
        // More influences or morph targets move vertices past the hull.
        if (at.containsKey('JOINTS_1') ||
            at.containsKey('WEIGHTS_1') ||
            p['targets'] != null) {
          skinned = false;
          break;
        }
        prims.add((
          positions: floats(at['POSITION'] as int),
          joints: [for (final x in floats(at['JOINTS_0'] as int)) x.toInt()],
          weights: floats(at['WEIGHTS_0'] as int),
        ));
      }
      if (!skinned || prims.isEmpty) continue;
      if (fromVertices(prims, inv) case final b?) {
        out[m['name'] as String] = b;
      }
    }
    return out;
  }
}

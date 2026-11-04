import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../light_env.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'mesh_draws.dart';

double _f(double x) => ucrt.r32(x);

/// One mesh of an agent casting the key light's shadow: its shadow batches
/// in the mesh's order.
class S2ShadowCaster {
  S2ShadowCaster(this.draws);
  final List<S2MeshDraw> draws;
}

/// The light environment's scene box and the key light's casters
/// (formats/s2/lighting.md "The key light's cascades").
class S2ShadowSceneBounds {
  S2ShadowSceneBounds(this.min, this.max, this.cascadeCasters);

  /// The union of the drawn meshes' world boxes (their T3MeshData box's
  /// eight corners through the agent's world matrix, in float32).
  final List<double> min, max;
  final List<S2ShadowCaster> cascadeCasters;
}

final _scenes = Expando<S2ShadowSceneBounds>('s2 shadow scene');

/// The frame's shadow scene, built once per frame.
S2ShadowSceneBounds s2ShadowScene(S2Frame f) => _scenes[f] ??= _build(f);

S2ShadowSceneBounds _build(S2Frame f) {
  final planes = s2FrustumPlanes(
    Float32List.sublistView(f.camera, 0, 64).toList(),
  );
  final keys = f.lights.keyDirections;
  final dir = keys.isEmpty ? const [0.0, -1.0, 0.0] : keys.first;
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  for (final a in f.source.agents) {
    if (!a.visible) continue;
    for (final stem in a.meshes) {
      if (a.keys('Mesh $stem - Visible') == false) continue;
      final mesh = f.builder.assets.streams(stem);
      final box = mesh?.boundingBox;
      // Only meshes with shadow batches count (the sky's clouds have none
      // and stay out of the oracle's scene box). [ORACLE2 A2 capture]
      if (box == null || !mesh!.batches.any((b) => b.shadow)) continue;
      for (var k = 0; k < 8; k++) {
        final p = _toWorld(a.world, [
          box[(k & 1) * 3],
          box[1 + ((k >> 1) & 1) * 3],
          box[2 + ((k >> 2) & 1) * 3],
        ]);
        for (var i = 0; i < 3; i++) {
          if (_f(lo[i] - p[i]) >= 0) lo[i] = p[i];
          if (_f(hi[i] - p[i]) < 0) hi[i] = p[i];
        }
      }
    }
  }
  if (lo[0] > hi[0]) {
    lo.fillRange(0, 3, 0);
    hi.fillRange(0, 3, 0);
  }
  final groups = <String, List<S2MeshDraw>>{};
  final reach = <String, bool>{};
  for (final d in s2MeshDraws(f, shadow: true)) {
    if (!_castsKeyShadow(d.agent)) continue;
    final box = d.mesh.boundingBox;
    if (box == null) continue;
    final key = '${d.agent.name}\u0000${d.stem}';
    if (!(reach[key] ??= _reachesView(d.agent.world, box, planes, dir))) {
      continue;
    }
    (groups[key] ??= []).add(d);
  }
  return S2ShadowSceneBounds(lo, hi, [
    for (final g in groups.values) S2ShadowCaster(g),
  ]);
}

/// A point through a world matrix (Matrix4 storage, the exe's row-vector
/// layout), summed x, y, z, then translation, in float32.
List<double> _toWorld(Float32List w, List<double> p) => [
  for (var j = 0; j < 3; j++)
    _f(
      _f(_f(_f(p[0] * w[j]) + _f(p[1] * w[4 + j])) + _f(p[2] * w[8 + j])) +
          w[12 + j],
    ),
];

/// Whether a mesh's world box (its corners through [w]) can shadow the
/// view: some point of it, moved along the light's direction [dir], lies
/// inside the six [planes] (per plane the box's farthest corner, so the
/// test errs toward casting). The oracle's frame draws 11 of its 14 casters
/// by this rule; it leaves out three small ones the exe keeps and keeps
/// three it leaves out (formats/s2/lighting.md "The key light's
/// cascades"). [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650] [INF]
bool _reachesView(
  Float32List w,
  List<double> box,
  List<double> planes,
  List<double> dir,
) {
  final far = List<double>.filled(6, -double.infinity);
  for (var k = 0; k < 8; k++) {
    final c = _toWorld(w, [
      box[(k & 1) * 3],
      box[1 + ((k >> 1) & 1) * 3],
      box[2 + ((k >> 2) & 1) * 3],
    ]);
    for (var p = 0; p < 6; p++) {
      final d =
          planes[p * 4] * c[0] +
          planes[p * 4 + 1] * c[1] +
          planes[p * 4 + 2] * c[2] +
          planes[p * 4 + 3];
      if (d > far[p]) far[p] = d;
    }
  }
  var lo = 0.0, hi = double.infinity;
  for (var p = 0; p < 6; p++) {
    final k =
        planes[p * 4] * dir[0] +
        planes[p * 4 + 1] * dir[1] +
        planes[p * 4 + 2] * dir[2];
    if (k > 1e-6) {
      if (far[p] < 0 && -far[p] / k > lo) lo = -far[p] / k;
    } else if (k < -1e-6) {
      if (far[p] / -k < hi) hi = far[p] / -k;
    } else if (far[p] < 0) {
      return false;
    }
  }
  return lo <= hi;
}

/// Whether an agent's meshes cast the environment lights' shadows: `Render
/// EnvLight Shadow Cast Enable` not off and no cinematic light rig (rigged agents take their shadows from the rig's
/// lights). The oracle's frame shows these rules on the treasure room's
/// agents. [ORACLE2 ep201 Treasure Room Intro, pass 46] [INF]
bool _castsKeyShadow(S2SceneAgent a) {
  if (a.keys('Render EnvLight Shadow Cast Enable') == false) return false;
  final rig = a.keys('Render CinLight Rig');
  final sym = rig is Map ? rig[r'$sym'] : rig;
  return sym == null || sym == '' || sym == '0000000000000000';
}

/// CS_CullShadowCasters's mesh bounds: per batch the mesh's bounding
/// sphere (local centre, radius) and the batch's first index and triangle
/// count. [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650]
Uint8List s2MeshBounds(S2ShadowCaster c) {
  final out = ByteData(c.draws.length * 32);
  for (final (i, d) in c.draws.indexed) {
    final s = d.mesh.boundingSphere ?? const [0.0, 0.0, 0.0, 0.0];
    for (var k = 0; k < 4; k++) {
      out.setFloat32(i * 32 + k * 4, s[k], Endian.little);
    }
    out
      ..setUint32(i * 32 + 16, d.batch.startIndex, Endian.little)
      ..setUint32(i * 32 + 20, d.batch.numIndices ~/ 3, Endian.little);
  }
  return out.buffer.asUint8List();
}

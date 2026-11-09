import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../matrix_s2.dart';
import 'frame_builder.dart';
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
  final rect = _viewRect(f);
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  for (final a in f.source.agents) {
    if (!a.visible) continue;
    for (final stem in a.meshes) {
      if (s2MeshHidden(f, a, stem)) continue;
      final mesh = f.builder.assets.streams(stem);
      final box = mesh?.boundingBox;
      // Only meshes with shadow batches count (the sky's clouds have none
      // and stay out of the oracle's scene box). [ORACLE2 A2 capture]
      if (box == null || !mesh!.hasShadowBatches) continue;
      final p = _point;
      for (var k = 0; k < 8; k++) {
        _toWorldInto(
          a.world,
          box[(k & 1) * 3],
          box[1 + ((k >> 1) & 1) * 3],
          box[2 + ((k >> 2) & 1) * 3],
          p,
        );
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
  final groups = <(String, String), List<S2MeshDraw>>{};
  final reach = <(String, String), bool>{};
  final keyGroups = f.lights.keyLights.isEmpty
      ? 0xff
      : f.lights.keyLights.first.groups;
  // The light environment's object list is the scene's render objects
  // newest first, the agents' reverse order. [ORACLE2 ep201 Treasure Room
  // Intro, eids 1624–1650: all fourteen casters in that order]
  final draws = s2MeshDraws(f, shadow: true);
  final agentOrder = <String, int>{};
  for (final (i, a) in f.source.agents.indexed) {
    agentOrder[a.name] = i;
  }
  final rank = [for (final d in draws) agentOrder[d.agent.name]!];
  final ordered = List.generate(draws.length, (i) => i)
    ..sort((x, y) {
      final byAgent = rank[y].compareTo(rank[x]);
      return byAgent != 0 ? byAgent : x.compareTo(y);
    });
  for (final i in ordered) {
    final d = draws[i];
    if (!d.castsEnvShadow) continue;
    // A caster's groups must meet those the key light lights (Groups).
    // [formats/s2/lighting.md "Light groups"]
    if (d.groupMask & keyGroups == 0) continue;
    final box = d.mesh.boundingBox;
    if (box == null) continue;
    final key = (d.agent.name, d.stem);
    if (!(reach[key] ??= _overlaps(
      _boxRect(d.agent.world, box, rect.$1),
      rect.$2,
    ))) {
      continue;
    }
    (groups[key] ??= []).add(d);
  }
  return S2ShadowSceneBounds(lo, hi, [
    for (final g in groups.values) S2ShadowCaster(g),
  ]);
}

/// [_toWorld] of (x, y, z) into [out].
void _toWorldInto(
  Float32List w,
  double x,
  double y,
  double z,
  List<double> out,
) {
  for (var j = 0; j < 3; j++) {
    out[j] = _f(
      _f(_f(_f(x * w[j]) + _f(y * w[4 + j])) + _f(z * w[8 + j])) + w[12 + j],
    );
  }
}

/// [_toWorldInto]'s point, reused: the scene box takes eight per mesh.
final _point = Float64List(3);

/// A point through a world matrix (Matrix4 storage, the exe's row-vector
/// layout), summed x, y, z, then translation, in float32.
List<double> _toWorld(Float32List w, List<double> p) => [
  for (var j = 0; j < 3; j++)
    _f(
      _f(_f(_f(p[0] * w[j]) + _f(p[1] * w[4 + j])) + _f(p[2] * w[8 + j])) +
          w[12 + j],
    ),
];

/// The oracle's frame draws exactly its fourteen casters, in its order, by
/// this test with the group and order rules above.
/// [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650, pass 46]
/// The key light's view rotation and the light-space x, y rectangle of the
/// camera's frustum from its near to its far plane: the cascade camera's
/// sides, which the exe fits around the view before culling the casters
/// by their boxes (its depth reaches the whole scene box). [formats/s2/frame.md]
(List<double>, List<double>) _viewRect(S2Frame f) {
  final light = f.lights.keyLights.isEmpty ? null : f.lights.keyLights.first;
  final rot = s2ViewMatrix(light?.rotation ?? const [0, 0, 0, 1], const [
    0,
    0,
    0,
  ]);
  final cam = f.view;
  final inv = s2MatrixInverse(s2ViewMatrix(cam.rotation, cam.position));
  final ty = ucrt.tanf(_f(_f(cam.fovY) * 0.5)), tx = ty * cam.aspect;
  final corners = <List<double>>[];
  for (final d in [cam.near, cam.far]) {
    for (final (sx, sy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
      final v = [sx * tx * d, sy * ty * d, -d];
      corners.add([
        for (var j = 0; j < 3; j++)
          v[0] * inv[j] + v[1] * inv[4 + j] + v[2] * inv[8 + j] + inv[12 + j],
      ]);
    }
  }
  return (rot, _rect(corners, rot));
}

/// x0, y0, x1, y1 of [points] through rotation [rot] (row vectors).
List<double> _rect(List<List<double>> points, List<double> rot) {
  final r = [
    double.infinity,
    double.infinity,
    -double.infinity,
    -double.infinity,
  ];
  for (final p in points) {
    for (var k = 0; k < 2; k++) {
      final v = p[0] * rot[k] + p[1] * rot[4 + k] + p[2] * rot[8 + k];
      if (v < r[k]) r[k] = v;
      if (v > r[k + 2]) r[k + 2] = v;
    }
  }
  return r;
}

List<double> _boxRect(Float32List w, List<double> box, List<double> rot) =>
    _rect([
      for (var k = 0; k < 8; k++)
        _toWorld(w, [
          box[(k & 1) * 3],
          box[1 + ((k >> 1) & 1) * 3],
          box[2 + ((k >> 2) & 1) * 3],
        ]),
    ], rot);

bool _overlaps(List<double> a, List<double> b) =>
    a[0] <= b[2] && b[0] <= a[2] && a[1] <= b[3] && b[1] <= a[3];

/// CS_CullShadowCasters's mesh bounds: per batch the mesh's bounding
/// sphere (local centre, radius) and the batch's first index and triangle
/// count. [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650]
/// Kept per mesh and batch list: the runner uploads a buffer once per
/// object.
Uint8List s2MeshBounds(S2ShadowCaster c) {
  final mesh = c.draws.first.mesh;
  final key = [for (final d in c.draws) d.batchIndex].join(',');
  return (_bounds[mesh] ??= {})[key] ??= _meshBounds(c);
}

final _bounds = Expando<Map<String, Uint8List>>('s2 caster mesh bounds');

Uint8List _meshBounds(S2ShadowCaster c) {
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

import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../matrix_s2.dart';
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

  /// The union of the drawn shadow-casting meshes' world boxes (their
  /// T3MeshData box's eight corners through the agent's world matrix, in
  /// float32).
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
  final boxes = _boxes[f.memory] ??= {};
  for (final a in f.source.agents) {
    // Only the light environment's objects make the box: BeaconTown's sky
    // dome (its shadow cast off) and beacon beams (their materials' cast
    // off) stay out, and the exe's box there is the town's. [ORACLE2 ep201
    // BeaconTown, tag walk2-struggle: BufferShadow's scene box]
    if (!a.visible || !s2CastsEnvShadow(f, a)) continue;
    for (final stem in a.meshes) {
      if (s2MeshHidden(f, a, stem)) continue;
      final mesh = f.builder.assets.streams(stem);
      final box = mesh?.boundingBox;
      // Only meshes with shadow batches count (the sky's clouds have none
      // and stay out of the oracle's scene box). [ORACLE2 A2 capture]
      if (box == null || !mesh!.hasShadowBatches) continue;
      final m = _worldBox(boxes[a.name] ??= {}, stem, a.world, box);
      // The mesh's own union first: taking the last least and the first
      // greatest corner, as the union of all corners does.
      for (var i = 0; i < 3; i++) {
        if (_f(lo[i] - m.box[i]) >= 0) lo[i] = m.box[i];
        if (_f(hi[i] - m.box[3 + i]) < 0) hi[i] = m.box[3 + i];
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
  // A mesh's batches come together: its reach and group are looked up once
  // per run of the same agent and mesh.
  S2SceneAgent? lastAgent;
  String? lastStem;
  var lastReach = false;
  List<S2MeshDraw>? lastGroup;
  for (final i in _newestFirst(f, draws)) {
    final d = draws[i];
    if (!d.castsEnvShadow) continue;
    // A caster's groups must meet those the key light lights (Groups).
    // [formats/s2/lighting.md "Light groups"]
    if (d.groupMask & keyGroups == 0) continue;
    final box = d.mesh.boundingBox;
    if (box == null) continue;
    // With rows the unskinned casters are the cascade pass's rows, their
    // reach tested on the GPU (s2CascadeRowDraws).
    if (f.builder.rows && !d.skinned) continue;
    if (!identical(d.agent, lastAgent) || d.stem != lastStem) {
      lastAgent = d.agent;
      lastStem = d.stem;
      final key = (d.agent.name, d.stem);
      lastReach = reach[key] ??= _overlaps(
        _worldBox(
          boxes[d.agent.name] ??= {},
          d.stem,
          d.agent.world,
          box,
        ).rect(rect.$1),
        rect.$2,
      );
      lastGroup = lastReach ? groups[key] ??= [] : null;
    }
    if (!lastReach) continue;
    lastGroup!.add(d);
  }
  return S2ShadowSceneBounds(lo, hi, [
    for (final g in groups.values) S2ShadowCaster(g),
  ]);
}

/// [draws]' indices with their agents in reverse order, each agent's draws
/// in their own order. The draws come in agent order (s2MeshDraws), so its
/// runs are taken last first, without a sort over every draw; a list out
/// of agent order is sorted.
List<int> _newestFirst(S2Frame f, List<S2MeshDraw> draws) {
  // Each agent's draws together (s2MeshDraws' order): its runs, last first,
  // without ranking every draw by name.
  final starts = <int>[];
  final seen = HashSet<S2SceneAgent>.identity();
  S2SceneAgent? last;
  var runs = true;
  for (var i = 0; i < draws.length; i++) {
    final a = draws[i].agent;
    if (identical(a, last)) continue;
    if (!seen.add(a)) {
      runs = false;
      break;
    }
    starts.add(i);
    last = a;
  }
  if (runs && _inAgentOrder(f, draws, starts)) {
    final out = <int>[];
    var end = draws.length;
    for (var r = starts.length - 1; r >= 0; r--) {
      for (var i = starts[r]; i < end; i++) {
        out.add(i);
      }
      end = starts[r];
    }
    return out;
  }
  return _newestFirstRanked(f, draws);
}

/// Whether the runs starting at [starts] come in the frame's agent order.
bool _inAgentOrder(S2Frame f, List<S2MeshDraw> draws, List<int> starts) {
  var r = 0;
  for (final a in f.source.agents) {
    if (r == starts.length) return true;
    if (identical(draws[starts[r]].agent, a)) r++;
  }
  return r == starts.length;
}

List<int> _newestFirstRanked(S2Frame f, List<S2MeshDraw> draws) {
  final agentOrder = <String, int>{};
  for (final (i, a) in f.source.agents.indexed) {
    agentOrder[a.name] = i;
  }
  final rank = Int32List(draws.length);
  var sorted = true;
  for (var i = 0; i < draws.length; i++) {
    rank[i] = agentOrder[draws[i].agent.name]!;
    if (i > 0 && rank[i] < rank[i - 1]) sorted = false;
  }
  if (!sorted) {
    return List.generate(draws.length, (i) => i)..sort((x, y) {
      final byAgent = rank[y].compareTo(rank[x]);
      return byAgent != 0 ? byAgent : x.compareTo(y);
    });
  }
  final out = <int>[];
  var end = draws.length;
  while (end > 0) {
    var start = end - 1;
    while (start > 0 && rank[start - 1] == rank[end - 1]) {
      start--;
    }
    for (var i = start; i < end; i++) {
      out.add(i);
    }
    end = start;
  }
  return out;
}

/// A mesh's box through its agent's world matrix, kept from frame to frame
/// while the matrix holds bit for bit: the union of its eight corners in
/// float32 (min, max) and its light-space rectangle under the last rotation.
class _WorldBox {
  _WorldBox(this.world, this.box);
  final Float32List world;
  final Float64List box;
  List<double>? _rot, _rect;
  List<double>? _corners;

  /// The corners' x, y rectangle through rotation [rot] ([_boxRect]).
  List<double> rect(List<double> rot) {
    if (_rot case final r? when _sameDoubles(r, rot)) return _rect!;
    _rot = List.of(rot);
    return _rect = _rect4(_corners!, rot);
  }
}

/// The kept [_WorldBox] of mesh [stem] in [byStem] under [world], made
/// again when the matrix moved.
_WorldBox _worldBox(
  Map<String, _WorldBox> byStem,
  String stem,
  Float32List world,
  List<double> box,
) {
  final had = byStem[stem];
  if (had != null && _sameBits(had.world, world)) return had;
  final m = _WorldBox(Float32List.fromList(world), Float64List(6));
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  final corners = <double>[];
  final p = _point;
  for (var k = 0; k < 8; k++) {
    final x = box[(k & 1) * 3];
    final y = box[1 + ((k >> 1) & 1) * 3];
    final z = box[2 + ((k >> 2) & 1) * 3];
    _toWorldInto(world, x, y, z, p);
    for (var i = 0; i < 3; i++) {
      if (_f(lo[i] - p[i]) >= 0) lo[i] = p[i];
      if (_f(hi[i] - p[i]) < 0) hi[i] = p[i];
    }
    corners.addAll(_toWorld(world, [x, y, z]));
  }
  m.box.setAll(0, [...lo, ...hi]);
  m._corners = corners;
  return byStem[stem] = m;
}

/// Each agent's meshes' kept world boxes, by agent and mesh.
final _boxes = Expando<Map<String, Map<String, _WorldBox>>>('s2 world boxes');

bool _sameBits(Float32List a, Float32List b) {
  if (a.length != b.length) return false;
  final ia = Int32List.view(a.buffer, a.offsetInBytes, a.length);
  final ib = Int32List.view(b.buffer, b.offsetInBytes, b.length);
  for (var i = 0; i < ia.length; i++) {
    if (ia[i] != ib[i]) return false;
  }
  return true;
}

bool _sameDoubles(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
}

/// [_rect] of eight points given as x, y, z triples.
List<double> _rect4(List<double> xyz, List<double> rot) =>
    _rect([for (var k = 0; k < 8; k++) xyz.sublist(k * 3, k * 3 + 3)], rot);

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
(List<double>, List<double>) _viewRect(S2Frame f) =>
    _rects[f] ??= _viewRectOf(f);

final _rects = Expando<(List<double>, List<double>)>('s2 caster reach');

/// The key light's rotation rows and the view's light-space rectangle the
/// cascade casters' reach is tested by ([_viewRect]).
(List<double>, List<double>) s2CasterReach(S2Frame f) => _viewRect(f);

/// The frame's unskinned key-light casters, the cascade pass's rows (the
/// own-renderer design, R0d): the shadow batches that cast env-light
/// shadows in a group the key light lights and have a box, in s2MeshDraws'
/// order, their reach left to the GPU's culling.
List<S2MeshDraw> s2CascadeRowDraws(S2Frame f) {
  final keyGroups = f.lights.keyLights.isEmpty
      ? 0xff
      : f.lights.keyLights.first.groups;
  return [
    for (final d in s2MeshDraws(f, shadow: true))
      if (!d.skinned &&
          d.castsEnvShadow &&
          d.groupMask & keyGroups != 0 &&
          d.mesh.boundingBox != null)
        d,
  ];
}

(List<double>, List<double>) _viewRectOf(S2Frame f) {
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

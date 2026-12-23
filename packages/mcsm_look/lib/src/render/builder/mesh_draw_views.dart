part of 'mesh_draws.dart';

/// [s] through the agent's world matrix (Matrix4 storage, the exe's
/// row-vector layout), its radius by the largest axis scale.
BoundingSphere worldSphere(BoundingSphere s, Float32List world) {
  final o = placeSphere(WorldSphere(), s, world);
  return (x: o.x, y: o.y, z: o.z, r: o.r);
}

/// A sphere in world space, set in place ([placeSphere]): a draw keeps its
/// own (a record of four doubles, boxed in AOT, was made per moved draw a
/// frame; perf).
final class WorldSphere {
  double x = 0, y = 0, z = 0, r = 0;
}

/// [s] through [world] into [out] (returned).
WorldSphere placeSphere(WorldSphere out, BoundingSphere s, Float32List world) {
  final w = scratchFloats(world);
  final scale = math.max(_axis(w, 0), math.max(_axis(w, 1), _axis(w, 2)));
  return out
    ..x = s.x * w[0] + s.y * w[4] + s.z * w[8] + w[12]
    ..y = s.x * w[1] + s.y * w[5] + s.z * w[9] + w[13]
    ..z = s.x * w[2] + s.y * w[6] + s.z * w[10] + w[14]
    ..r = s.r * scale;
}

/// Row [r]'s length (a function apart: a local closure made one and its
/// context every call; perf).
double _axis(Float32List w, int r) => math.sqrt(
  w[r * 4] * w[r * 4] +
      w[r * 4 + 1] * w[r * 4 + 1] +
      w[r * 4 + 2] * w[r * 4 + 2],
);

/// Whether [d] reaches inside a view's six [planes] (frustumPlanes): its
/// mesh's box, through the agent's world matrix, has a corner inside each
/// plane, and its batch's sphere reaches inside them all. The box test
/// drops whole agents the batch spheres keep (the treasure room's lamps,
/// skull, far wall, flowers and the clouds overhead).
/// [ORACLE2 ep201 Treasure Room Intro] [INF]
bool meshDrawInView(MeshDraw d, List<double> planes) =>
    boxInView(d.meshBox, d.agent.world, planes) &&
    sphereInFrustumAt(planes, d.sphere.x, d.sphere.y, d.sphere.z, d.sphere.r);

/// [meshDrawInView] for a camera's view, as the exe tests an agent's
/// render object: its box is the union of all its meshes' boxes
/// ([MeshDraw.viewBox]) through its world after its `root` joint's
/// skinning matrix, a deformable mesh's batches skip the sphere step, and
/// with `Render Cull` off nothing is culled. Each mesh's own rest box and
/// spheres dropped posed meshes the exe draws: a crowd extra's arm at the
/// recap's edge, Jesse's raised hand, the title shot's scaled logo.
/// [ORACLE2 ep201 recap, cs_Enter_16 48.9 s] [formats/s2/frame.md "Which
/// batches draw"]
bool meshDrawInCameraView(MeshDraw d, List<double> planes) =>
    !d._agent.cull ||
    isMovedDisc(d.agent) ||
    _agentBoxInView(d.viewBox, d.viewWorld, d._agent._placed, planes) &&
        (d.mesh.flags & 1 != 0 ||
            sphereInFrustumAt(
              planes,
              d.viewSphere.x,
              d.viewSphere.y,
              d.viewSphere.z,
              d.viewSphere.r,
            ));

/// Returns [boxInView] of an agent's box. The answer of the last call holds
/// for the same box, world and planes objects and the same count of the
/// agent's moves [placed], which an agent's draws share and ask for one
/// after another. A world written in place moves the count.
bool _agentBoxInView(
  List<double> box,
  Float32List world,
  int placed,
  List<double> planes,
) {
  if (identical(box, _inViewBox) &&
      identical(world, _inViewWorld) &&
      identical(planes, _inViewPlanes) &&
      placed == _inViewPlaced) {
    return _inView;
  }
  _inViewBox = box;
  _inViewWorld = world;
  _inViewPlanes = planes;
  _inViewPlaced = placed;
  return _inView = boxInView(box, world, planes);
}

List<double>? _inViewBox, _inViewPlanes;
Float32List? _inViewWorld;
int _inViewPlaced = -1;
bool _inView = false;

/// [meshDrawInCameraView] for a local light's shadow face [v]: the agent's
/// render object, its posed box, as a camera's view tests it. A batch's
/// rest sphere misplaces a posed body: a head drawn only into the face its
/// rest sphere falls in is cut off by that face's clip planes, and its
/// shadow is lost. [formats/s2/lighting.md "Local lights' shadows"]
/// [ORACLE2 ep201 Cave Wonders, cs_backToTheSurface_8 4.6–5.2 s] [INF]
bool meshDrawInShadowFace(MeshDraw d, LocalShadowView v) =>
    !d._agent.cull ||
    v.reachesBox(d.viewBox, d.viewWorld) &&
        (d.mesh.flags & 1 != 0 || v.reaches(d.viewSphere));

/// The answers of [meshDrawInShadowFace] for one shadow face over the frames,
/// by the entity of each caster in the build store. A light's casters list
/// that changed keeps the answers of the casters that it still holds.
final class ShadowFaceMemo {
  // alloc-cold: once per light's view.
  ShadowFaceMemo();

  LocalShadowView? _view;
  var _draws = List<MeshDraw?>.filled(0, null);
  var _boxes = List<List<double>?>.filled(0, null);
  var _placed = Int32List(0);
  var _answers = Uint8List(0);

  /// The face's draws as last made, with the casters list, blocks and
  /// viewport that they were made from, the frame count that they hold for,
  /// each drawn caster with its kept draw and whether one of them is
  /// skinned.
  Object? _heldOf, _heldBlocks, _heldViewport;
  int _heldFrame = -1;
  bool _heldSkinned = false;
  // alloc: once per light's view
  final _heldDraws = KeptList<MeshDraw>();
  // alloc: once per light's view
  final _heldKept = KeptList<_Kept?>();

  /// Starts a frame of casters tested against [view].
  void begin(LocalShadowView view) {
    if (!identical(view, _view)) {
      _view = view;
      _draws.fillRange(0, _draws.length, null);
    }
  }

  /// Starts the face's draws of frame [frame], made from [casters] with the
  /// pass slot's [blocks] and [viewport].
  void holdFrom(
    List<MeshDraw> casters,
    Object blocks,
    Object viewport,
    int frame,
  ) {
    _heldOf = casters;
    _heldBlocks = blocks;
    _heldViewport = viewport;
    _heldFrame = frame;
    _heldSkinned = false;
    _heldDraws.clear();
    _heldKept.clear();
  }

  /// Adds the caster [d] that drew [plan] in pass slot [keep] to the face's
  /// draws. A caster without a draw keeps the face from being drawn again.
  void hold(MeshDraw d, DrawPlan? plan, KeepSlot keep) {
    final k = plan == null ? null : d._batches.keptIn(keep)?[d.batchIndex];
    _heldDraws.add(d);
    _heldKept.add(k != null && identical(k.plan, plan) ? k : null);
    if (d.skinned) _heldSkinned = true;
  }

  // alloc-cold: a caster entity past the answers kept so far
  void _grow(int count) {
    final n = count * 2;
    _draws = List<MeshDraw?>.filled(n, null)
      ..setRange(0, _draws.length, _draws);
    _boxes = List<List<double>?>.filled(n, null)
      ..setRange(0, _boxes.length, _boxes);
    _placed = Int32List(n)..setRange(0, _placed.length, _placed);
    _answers = Uint8List(n)..setRange(0, _answers.length, _answers);
  }
}

/// Adds the draws of face [m] of frame [frame] − 1 to [out] again and gives
/// [f] the roles that they bind. They hold while the face is [v] with the
/// same [casters] list, [blocks] and [viewport], none of the casters moved
/// since and each draw is its batch's kept draw with the pass bits
/// [passBits] and its agent's frame, skinning and texture swaps unchanged. Returns null
/// when they do not hold and adds nothing, else whether a caster is
/// skinned.
bool? shadowFaceAgain(
  BuildFrame f,
  ShadowFaceMemo m,
  LocalShadowView v,
  List<MeshDraw> casters,
  Object blocks,
  Object viewport,
  int passBits,
  int frame,
  List<DrawPlan> out,
) {
  if (!identical(m._view, v) ||
      !identical(m._heldOf, casters) ||
      !identical(m._heldBlocks, blocks) ||
      !identical(m._heldViewport, viewport) ||
      m._heldFrame != frame - 1) {
    return null;
  }
  final draws = m._heldDraws, kept = m._heldKept;
  for (var j = 0; j < draws.length; j++) {
    final d = draws[j], k = kept[j];
    if (k == null ||
        k.passBits != passBits ||
        !_frameHolds(k.agentFrame, k.objectVersion < 0, f, d) ||
        !k.skinHolds(f, d) ||
        !k.sameSwaps(d.agent.textures)) {
      return null;
    }
  }
  for (var j = 0; j < draws.length; j++) {
    out.add(kept[j]!.again(f, draws[j]));
  }
  m._heldFrame = frame;
  return m._heldSkinned;
}

/// Returns true when one of the casters at the places [moved] of [casters]
/// was in face [v] in the frame before or is in it now. Each of them is
/// tested again into [m]. A face whose draws of the frame before
/// ([shadowFaceAgain]) do not come from [casters] counts as touched.
bool shadowFaceTouched(
  List<MeshDraw> casters,
  Int32List entityAt,
  List<int> moved,
  LocalShadowView v,
  ShadowFaceMemo m,
  CasterCorners corners,
) {
  if (!identical(m._view, v) || !identical(m._heldOf, casters)) return true;
  for (var j = 0; j < moved.length; j++) {
    final n = moved[j], d = casters[n], e = entityAt[n];
    final was =
        e >= m._draws.length ||
        !identical(m._draws[e], d) ||
        m._answers[e] != 0;
    if (meshDrawInShadowFaceAt(d, v, m, e, n, corners) || was) return true;
  }
  return false;
}

/// [meshDrawInShadowFace] for the caster [d] of entity [e] at place [i] of
/// the light's casters list, tested for the face [v] of [m]: the answer kept
/// for the entity while it is [d] with the same placement and box. [corners]
/// holds the world corners of the light's casters by place.
bool meshDrawInShadowFaceAt(
  MeshDraw d,
  LocalShadowView v,
  ShadowFaceMemo m,
  int e,
  int i,
  CasterCorners corners,
) {
  if (!d._agent.cull) return true;
  if (e >= m._draws.length) m._grow(e + 1);
  if (identical(m._draws[e], d) &&
      m._placed[e] == d._placedAt &&
      identical(m._boxes[e], d.viewBox)) {
    return m._answers[e] != 0;
  }
  // The sphere's test comes first. It is the cheaper one and turns most
  // casters of a face away.
  final inside =
      (d.mesh.flags & 1 != 0 || v.reaches(d.viewSphere)) &&
      v.reachesCorners(corners.of(i, d.viewBox, d.viewWorld), i * 24);
  m._draws[e] = d;
  m._boxes[e] = d.viewBox;
  m._placed[e] = d._placedAt;
  m._answers[e] = inside ? 1 : 0;
  return inside;
}

/// Where [d] can be as posed: a deformable mesh's the sphere around its
/// agent's posed box ([MeshDraw.viewBox] through [MeshDraw.viewWorld]),
/// else its batch's sphere as the camera's view places it. Written into a
/// scratch sphere the next call reuses.
WorldSphere meshDrawPosedSphere(MeshDraw d) {
  if (d.mesh.flags & 1 == 0) return d.viewSphere;
  final b = d.viewBox;
  final dx = b[3] - b[0], dy = b[4] - b[1], dz = b[5] - b[2];
  _posedBox
    ..x = (b[0] + b[3]) * 0.5
    ..y = (b[1] + b[4]) * 0.5
    ..z = (b[2] + b[5]) * 0.5
    ..r = 0.5 * ucrt.sqrtf(dx * dx + dy * dy + dz * dz);
  return _placeWorld(_posedSphere, _posedBox, d.viewWorld);
}

final _posedBox = WorldSphere(), _posedSphere = WorldSphere();

/// [placeSphere] from a [WorldSphere] (perf: no record per call).
WorldSphere _placeWorld(WorldSphere out, WorldSphere s, Float32List world) {
  final w = scratchFloats(world);
  final scale = math.max(_axis(w, 0), math.max(_axis(w, 1), _axis(w, 2)));
  return out
    ..x = s.x * w[0] + s.y * w[4] + s.z * w[8] + w[12]
    ..y = s.x * w[1] + s.y * w[5] + s.z * w[9] + w[13]
    ..z = s.x * w[2] + s.y * w[6] + s.z * w[10] + w[14]
    ..r = s.r * scale;
}

/// The `root` joint (its Symbol) as a palette.
const _rootPalette = ['632fd7a5765ba466'];

/// The rows of a joint that the skeleton lacks.
final _identityRows = Float32List(12)
  ..[0] = 1
  ..[5] = 1
  ..[10] = 1;

/// [a]'s world matrix after its root joint's skinning matrix (one 3 × 4
/// palette entry), or its world when it has no skeleton; written into
/// [into] when given (a caller's scratch).
Float32List viewWorldOf(SceneAgent a, [Float32List? into]) {
  final bones = a.bones;
  if (bones == null) return a.world;
  // The root joint's rows are read in place in the agent's skin table where
  // it has one, else copied out by its bones function.
  final Float32List r;
  var o = 0;
  if (a.skinTable case final t?) {
    final places = t.posePalette(_rootPalette);
    final p = places == null ? -1 : places[0];
    if (p < 0) {
      r = _identityRows;
    } else {
      r = t.rows;
      o = p * 12;
    }
  } else {
    final rows = bones(_rootPalette);
    if (rows == null || rows.length < 12) return a.world;
    r = rows;
  }
  final w = a.world;
  final out = into ?? Float32List(16);
  // out = W · S, S's rows r0..r2 and (0, 0, 0, 1); storage column-major.
  for (var col = 0; col < 4; col++) {
    for (var row = 0; row < 4; row++) {
      var v = 0.0;
      for (var k = 0; k < 3; k++) {
        v += w[k * 4 + row] * r[o + k * 4 + col];
      }
      if (col == 3) v += w[12 + row];
      out[col * 4 + row] = v;
    }
  }
  return out;
}

/// Whether a box (min, max in its own space) under world matrix [w]
/// (Matrix4 storage) has, for every one of the six [planes], a corner on
/// the plane's inner side.
bool boxInView(List<double> box, Float32List world, List<double> planes) {
  final w = scratchFloats(world);
  final c = _corners;
  // The box's six values read once, a typed box as one: behind
  // List<double> its reads go through a call that boxes each double.
  final double x0, y0, z0, x1, y1, z1;
  if (box is Float64List) {
    x0 = box[0];
    y0 = box[1];
    z0 = box[2];
    x1 = box[3];
    y1 = box[4];
    z1 = box[5];
  } else {
    x0 = box[0];
    y0 = box[1];
    z0 = box[2];
    x1 = box[3];
    y1 = box[4];
    z1 = box[5];
  }
  for (var k = 0; k < 8; k++) {
    final x = k & 1 != 0 ? x1 : x0;
    final y = k & 2 != 0 ? y1 : y0;
    final z = k & 4 != 0 ? z1 : z0;
    c[k * 3] = x * w[0] + y * w[4] + z * w[8] + w[12];
    c[k * 3 + 1] = x * w[1] + y * w[5] + z * w[9] + w[13];
    c[k * 3 + 2] = x * w[2] + y * w[6] + z * w[10] + w[14];
  }
  for (var p = 0; p < 24; p += 4) {
    var inside = false;
    for (var k = 0; k < 24 && !inside; k += 3) {
      inside =
          c[k] * planes[p] +
              c[k + 1] * planes[p + 1] +
              c[k + 2] * planes[p + 2] +
              planes[p + 3] >=
          0;
    }
    if (!inside) return false;
  }
  return true;
}

/// [boxInView]'s corners, reused: it runs for every draw in every view.
final _corners = Float64List(24);

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../frame/glb_source.dart';
import '../lighting/light.dart';
import '../materials/agent_look.dart';

/// The type-3 "Directional shadows" lights that are on (the shadow-light
/// dispatch's; formats/telltale/visual/shadows.md "Type 3").
List<TtLight> shadowLights(Iterable<TtLight> lights) => [
  for (final l in lights)
    if (l.type == 3 && l.on) l,
];

/// The lights that draw shadow maps into the occlusion buffer, in the
/// scene's light order: type 3 "Directional shadows" (a map per caster) and
/// type 9 "Directional scene shadows" (cascades holding every caster). Any
/// on-state: [TtLight.on] is read per frame (the dispatch skips lights that
/// are off).
List<TtLight> mapShadowLights(Iterable<TtLight> lights) => [
  for (final l in lights)
    if (l.type == 3 || l.type == 9) l,
];

/// Whether [a] casts into [l]'s maps (the caster list's cast-group test,
/// formats/telltale/visual/shadows.md "The caster list"): with a "Render
/// Shadow Cast Group", [l] must be in that group; otherwise in any of the
/// agent's lighting groups [agentGroups].
bool castsFor(
  AgentLook a,
  TtLight l,
  Set<String> agentGroups, {
  bool ignoreCastShadow = false,
}) =>
    (ignoreCastShadow || a.castShadow) &&
    (a.castGroup != null
        ? l.groups.contains(a.castGroup)
        : _anyIn(l.groups, agentGroups));

/// Returns true when a group of [groups] is in [among], walked in the order
/// of [groups].
bool _anyIn(Set<String> groups, Set<String> among) {
  for (final g in groups) {
    if (among.contains(g)) return true;
  }
  return false;
}

/// Whether a material of [a] in light group [materialGroup] receives [l]'s
/// shadows: Receive Shadows (or Decal), and [l] in the
/// receive group when set, else in the material's group.
bool receivesFor(AgentLook a, TtLight l, String materialGroup) =>
    (a.receiveShadows || a.receiveShadowsDecal) &&
    l.groups.contains(a.receiveGroup ?? materialGroup);

/// One caster's light camera: [viewProj] maps the Telltale world to
/// x, y in [−1, 1] over the snapped light-view box and z in [0, 1] from
/// near to far along the light's travel; [biasDepth] = Light Shadow Bias /
/// (far − near).
class ShadowFit {
  ShadowFit(
    this.viewProj,
    this.min,
    this.max,
    this.texel,
    this.near,
    this.far,
    this.biasDepth,
  );

  /// A fit that [fitCasterInto] writes.
  ShadowFit.zero()
    : viewProj = Matrix4.zero(),
      min = Vector3.zero(),
      max = Vector3.zero(),
      texel = Vector3.zero(),
      near = 0,
      far = 0,
      biasDepth = 0;
  final Matrix4 viewProj;

  /// The snapped light-view box and the texel sizes it was snapped to.
  final Vector3 min, max, texel;
  double near, far, biasDepth;
}

/// Returns true when the shadow in the map of [fit] can reach a thing whose box
/// has the [corners]. It goes on behind the caster without an end. The thing
/// can look up places a little beside its box ([_beside]).
bool shadowReaches(ShadowFit fit, List<Vector3> corners) {
  final m = fit.viewProj.storage;
  for (var axis = 0; axis < 3; axis++) {
    final a = m[axis], b = m[axis + 4], c = m[axis + 8], d = m[axis + 12];
    var low = double.infinity, high = double.negativeInfinity;
    for (var i = 0; i < corners.length; i++) {
      final p = corners[i], v = a * p.x + b * p.y + c * p.z + d;
      if (v < low) low = v;
      if (v > high) high = v;
    }
    final slack = 0.02 + _beside * (a.abs() + b.abs() + c.abs());
    if (high < (axis == 2 ? 0 : -1) - slack) return false;
    if (axis < 2 && low > 1 + slack) return false;
  }
  return true;
}

/// Returns true when the shadow of a thing whose box has the [corners] can fall
/// into the view with the six frustum [planes], each a normal that looks inside
/// and a distance. The light is in the direction [toward].
bool shadowInView(Float64List planes, List<Vector3> corners, Vector3 toward) {
  for (var p = 0; p < 24; p += 4) {
    final a = planes[p], b = planes[p + 1], c = planes[p + 2];
    // A shadow that goes to the inner side comes in somewhere.
    if (a * toward.x + b * toward.y + c * toward.z < 0) continue;
    var most = double.negativeInfinity;
    for (var i = 0; i < corners.length; i++) {
      final q = corners[i], v = a * q.x + b * q.y + c * q.z;
      if (v > most) most = v;
    }
    if (most + planes[p + 3] < -_beyond) return false;
  }
  return true;
}

/// The units of length beside the view in which a shadow still counts. The air
/// in the view looks for the sun up to five units beside a place
/// (`besideBeam` of the look's fog).
const _beyond = 8.0;

/// The units of length that a place on a thing can lie beside its box.
const _beside = 0.15;

/// The caster map's transform from flutter_scene world (the Telltale frame
/// mirrored by F = diag(1, 1, −1)) to the light's NDC: F, then the fit. F
/// mirrors the world and the exe's look-at and ortho are right-handed, so
/// fit.viewProj · F already has the orientation of flutter_scene's own
/// cameras: back-face culling keeps the light-facing faces, the exe's
/// first-depth map (formats/telltale/visual/shadows.md "First depth and the
/// slope bias").
Matrix4 lightNdc(ShadowFit fit) =>
    fit.viewProj * Matrix4.diagonal3Values(1, 1, -1);

/// Writes [lightNdc] of [fit] into [out] and returns [out].
Matrix4 lightNdcInto(ShadowFit fit, Matrix4 out) => out
  ..setFrom(fit.viewProj)
  ..multiply(_mirror);

final _mirror = Matrix4.diagonal3Values(1, 1, -1);

/// The exe's fit for a caster's 8 world [corners] (Telltale frame, in
/// [exeCorners]' order), the light's [travel] direction (its
/// rotation·(0,0,1)) and [bias] (Light Shadow Bias, world units):
/// eye = C − dir·0.7·|c0 − c7| looking at C; the corners' light-view box,
/// padded by half a texel and snapped to texels of N = 1022 per axis;
/// orthographic with near = −max.z, far = −min.z (the view looks down −Z).
// alloc-cold: a fit of its own, for checks.
ShadowFit fitCaster(List<Vector3> corners, Vector3 travel, double bias) =>
    fitCasterInto(corners, travel, bias, ShadowFit.zero());

/// Writes [fitCaster] of [corners], [travel] and [bias] into [out] and
/// returns [out]. Each step stores its vector as the operators' new vectors
/// stored it, which keeps every float32 rounding.
ShadowFit fitCasterInto(
  List<Vector3> corners,
  Vector3 travel,
  double bias,
  ShadowFit out,
) {
  const n = 1022.0;
  final lo = _lo..setFrom(corners.first), hi = _hi..setFrom(corners.first);
  for (var i = 0; i < corners.length; i++) {
    Vector3.min(lo, corners[i], lo);
  }
  for (var i = 0; i < corners.length; i++) {
    Vector3.max(hi, corners[i], hi);
  }
  final center = _center
    ..setFrom(lo)
    ..add(hi)
    ..scale(0.5);
  final diag =
      (_diag
            ..setFrom(corners[0])
            ..sub(corners[7]))
          .length;
  final f = _f
    ..setFrom(travel)
    ..normalize();
  final eye = _eye
    ..setFrom(center)
    ..sub(
      _step
        ..setFrom(f)
        ..scale(0.7 * diag),
    );
  // A right-handed look-at toward C. The exe's up comes from the light's
  // yaw/pitch with roll 0: (0, 1, 0) except straight up or down.
  final up = f.y.abs() > 0.99
      ? (_up..setValues(0, 0, 1))
      : (_up..setValues(0, 1, 0));
  final zc = _zc
    ..setFrom(f)
    ..negate();
  final xc = up.crossInto(zc, _xc)..normalize();
  final yc = zc.crossInto(xc, _yc);
  final view = _view
    ..setIdentity()
    ..setRow(0, _row..setValues(xc.x, xc.y, xc.z, -xc.dot(eye)))
    ..setRow(1, _row..setValues(yc.x, yc.y, yc.z, -yc.dot(eye)))
    ..setRow(2, _row..setValues(zc.x, zc.y, zc.z, -zc.dot(eye)));
  final mn = out.min
    ..setValues(double.infinity, double.infinity, double.infinity);
  final mx = out.max
    ..setValues(-double.infinity, -double.infinity, -double.infinity);
  for (var i = 0; i < corners.length; i++) {
    final v = view.transformed3(corners[i], _v);
    Vector3.min(mn, v, mn);
    Vector3.max(mx, v, mx);
  }
  final texel = out.texel..setZero();
  for (var a = 0; a < 3; a++) {
    final pad = (mx[a] - mn[a]) / (2 * n);
    mn[a] -= pad;
    mx[a] += pad;
    final t = (mx[a] - mn[a]) / n;
    texel[a] = t;
    mn[a] = (mn[a] / t).floorToDouble() * t;
    mx[a] = (mx[a] / t).floorToDouble() * t;
  }
  final near = -mx.z, far = -mn.z;
  final sx = 2 / (mx.x - mn.x), sy = 2 / (mx.y - mn.y);
  final sz = 1 / math.max(far - near, 1e-12);
  final ortho = _ortho
    ..setIdentity()
    ..setRow(0, _row..setValues(sx, 0, 0, -1 - mn.x * sx))
    ..setRow(1, _row..setValues(0, sy, 0, -1 - mn.y * sy))
    // z_ndc = (−v.z − near)/(far − near)
    ..setRow(2, _row..setValues(0, 0, -sz, -near * sz));
  out.viewProj
    ..setFrom(ortho)
    ..multiply(view);
  return out
    ..near = near
    ..far = far
    ..biasDepth = math.max(bias * sz, 0);
}

// The temporaries of [fitCasterInto], written in place.
final _lo = Vector3.zero(), _hi = Vector3.zero(), _center = Vector3.zero();
final _diag = Vector3.zero(), _f = Vector3.zero(), _eye = Vector3.zero();
final _step = Vector3.zero(), _up = Vector3.zero(), _zc = Vector3.zero();
final _xc = Vector3.zero(), _yc = Vector3.zero(), _v = Vector3.zero();
final _view = Matrix4.zero(), _ortho = Matrix4.zero();
final _row = Vector4.zero();

// The view of a light camera at [eye] looking along [f] (a right-handed
// look-at, as [fitCaster]'s).
Matrix4 _lightView(Vector3 eye, Vector3 f) {
  final up = f.y.abs() > 0.99 ? Vector3(0, 0, 1) : Vector3(0, 1, 0);
  final zc = -f;
  final xc = up.cross(zc)..normalize();
  final yc = zc.cross(xc);
  return Matrix4.identity()
    ..setRow(0, Vector4(xc.x, xc.y, xc.z, -xc.dot(eye)))
    ..setRow(1, Vector4(yc.x, yc.y, yc.z, -yc.dot(eye)))
    ..setRow(2, Vector4(zc.x, zc.y, zc.z, -zc.dot(eye)));
}

/// A type-9 light's cascade intervals in view depth: with the camera's
/// [near] and [far] planes and the light's Light Shadow Max Distance, the
/// cascades end at f = [maxDistance] when far − maxDistance ≥ 0 (else at
/// far); cascade i ends at the practical split
/// a(i+1) = (1 − λ)·(near + (f − near)·t) + λ·near·(f/near)^t, t = (i+1)/n,
/// λ = 0.4, times 1.005 (the next one overlaps it by half a percent), and
/// starts at a(i), a(0) = near; the last ends at f. The exe walks them from
/// the last to the first (formats/telltale/visual/shadows.md "Splits").
List<(double, double)> cascadeSplits(
  double near,
  double far,
  double maxDistance,
  int cascades,
) {
  const lambda = 0.4, overlap = 1.005;
  final f = far - maxDistance >= 0 ? maxDistance : far;
  final n = cascades;
  final a = List.filled(n + 1, 0.0), b = List.filled(n + 1, 0.0);
  a[0] = near;
  final ratio = f / near;
  for (var i = 1; i < n; i++) {
    final t = i / n;
    final log = libm.pow(ratio, t) * near * lambda;
    a[i] = (1 - lambda) * ((f - near) * t + near) + log;
    b[i - 1] = a[i] * overlap;
  }
  b[n - 1] = f;
  return [for (var i = 0; i < n; i++) (a[i], b[i])];
}

/// The light-view depth range (near, far: distances along the view's −Z) of
/// what of the box with light-view [corners] (the 8 corners in binary order:
/// bit 2 x, bit 1 y, bit 0 z) lies inside x ∈ [minX, maxX], y ∈ [minY, maxY];
/// null when none does: the box's 12 triangles clipped against the four
/// planes, the near and far plane from the clipped vertices' z (the DirectX
/// SDK CascadedShadowMaps11 sample's ComputeNearAndFar).
(double, double)? cascadeNearFar(
  List<Vector3> corners,
  double minX,
  double maxX,
  double minY,
  double maxY,
) {
  const tris = [
    0, 1, 2, 1, 2, 3, 4, 5, 6, 5, 6, 7, 0, 2, 4, 2, 4, 6, //
    1, 3, 5, 3, 5, 7, 0, 1, 4, 1, 4, 5, 2, 3, 6, 3, 6, 7,
  ];
  var zMin = double.infinity, zMax = double.negativeInfinity;
  // Each plane as (axis, bound, keep below).
  const planes = [(0, false), (0, true), (1, false), (1, true)];
  for (var t = 0; t < tris.length; t += 3) {
    var poly = [corners[tris[t]], corners[tris[t + 1]], corners[tris[t + 2]]];
    for (final (axis, upper) in planes) {
      final bound = axis == 0 ? (upper ? maxX : minX) : (upper ? maxY : minY);
      bool inside(Vector3 p) => upper ? p[axis] <= bound : p[axis] >= bound;
      final out = <Vector3>[];
      for (var i = 0; i < poly.length; i++) {
        final p = poly[i], q = poly[(i + 1) % poly.length];
        final pin = inside(p), qin = inside(q);
        if (pin) out.add(p);
        if (pin != qin) {
          final k = (bound - p[axis]) / (q[axis] - p[axis]);
          out.add(p + (q - p) * k);
        }
      }
      poly = out;
      if (poly.isEmpty) break;
    }
    for (final p in poly) {
      if (p.z < zMin) zMin = p.z;
      if (p.z > zMax) zMax = p.z;
    }
  }
  return zMax > zMin ? (-zMax, -zMin) : null;
}

/// One cascade of a type-9 light (formats/telltale/visual/shadows.md "Fit"):
/// the light camera looks along [travel] from the centre C of the box
/// [boxMin]..[boxMax] (every caster's corners) at
/// eye = C − travel·0.7·|boxMax − boxMin|; its x, y extent is the light-view
/// box of the camera frustum between the cascade's planes ([slice], 8 world
/// corners), padded by half a texel and snapped to texels of N = 1022 like a
/// caster's ([fitCaster]); its depth range is the caster box's inside that
/// extent ([cascadeNearFar]); null when the box misses the extent (the
/// cascade draws nothing). All in the Telltale frame; [bias] as
/// [fitCaster]'s.
ShadowFit? fitCascade(
  List<Vector3> slice,
  Vector3 boxMin,
  Vector3 boxMax,
  Vector3 travel,
  double bias,
) {
  const n = 1022.0;
  final f = travel.normalized();
  final center = (boxMin + boxMax) * 0.5;
  final eye = center - f * (0.7 * (boxMax - boxMin).length);
  final view = _lightView(eye, f);
  final mn = Vector3.all(double.infinity), mx = Vector3.all(-double.infinity);
  for (final c in slice) {
    final v = view.transformed3(c);
    Vector3.min(mn, v, mn);
    Vector3.max(mx, v, mx);
  }
  final texel = Vector3.zero();
  for (var a = 0; a < 3; a++) {
    final pad = (mx[a] - mn[a]) / (2 * n);
    mn[a] -= pad;
    mx[a] += pad;
    final t = (mx[a] - mn[a]) / n;
    texel[a] = t;
    mn[a] = (mn[a] / t).floorToDouble() * t;
    mx[a] = (mx[a] / t).floorToDouble() * t;
  }
  final box = [
    for (var i = 0; i < 8; i++)
      view.transformed3(
        Vector3(
          i & 4 == 0 ? boxMin.x : boxMax.x,
          i & 2 == 0 ? boxMin.y : boxMax.y,
          i & 1 == 0 ? boxMin.z : boxMax.z,
        ),
      ),
  ];
  final depth = cascadeNearFar(box, mn.x, mx.x, mn.y, mx.y);
  if (depth == null) return null;
  final (near, far) = depth;
  final sx = 2 / (mx.x - mn.x), sy = 2 / (mx.y - mn.y);
  final sz = 1 / math.max(far - near, 1e-12);
  final ortho = Matrix4.identity()
    ..setRow(0, Vector4(sx, 0, 0, -1 - mn.x * sx))
    ..setRow(1, Vector4(0, sy, 0, -1 - mn.y * sy))
    ..setRow(2, Vector4(0, 0, -sz, -near * sz));
  return ShadowFit(
    ortho * view,
    mn,
    mx,
    texel,
    near,
    far,
    math.max(bias * sz, 0),
  );
}

/// One D3DMesh bone-palette entry: its bone (a name or Symbol hex), the
/// bind-pose bounding sphere (mesh space, Telltale frame) and its vertex count.
class PaletteSphere {
  PaletteSphere(this.bone, this.center, this.radius, this.verts);
  final String bone;
  final Vector3 center;
  final double radius;
  final int verts;
}

/// A mesh's caster bounds from its GLB extras: the stored
/// mBoundingBox and its palette spheres.
class MeshBounds {
  MeshBounds(this.min, this.max, this.palettes, {this.sphere});
  final Vector3 min, max;
  final List<PaletteSphere> palettes;

  /// The D3DMesh's mBoundingSphere (mesh space, Telltale frame), when the
  /// slice carries it (older slices don't).
  final (Vector3, double)? sphere;

  /// Every glTF mesh in [glbPath] by name (`<mesh>.d3dmesh`).
  static Map<String, MeshBounds> readGlb(String glbPath) =>
      fromGlb(GlbSource.read(glbPath));

  /// [readGlb] of a GLB already open (its JSON only).
  static Map<String, MeshBounds> fromGlb(GlbSource glb) {
    final j = glb.json;
    Vector3 v(Object? x) {
      final l = (x as List).cast<num>();
      return Vector3(l[0].toDouble(), l[1].toDouble(), l[2].toDouble());
    }

    return {
      for (final m in ((j['meshes'] as List?) ?? const []).cast<Map>())
        if ((m['extras'] as Map?)?['boundingBox'] case final Map box)
          m['name'] as String: MeshBounds(
            v(box['min']),
            v(box['max']),
            [
              for (final e
                  in (((m['extras'] as Map)['bonePalettes'] as List?) ??
                          const [])
                      .cast<Map>())
                PaletteSphere(
                  e['bone'] as String? ?? '',
                  v(e['center']),
                  (e['radius'] as num).toDouble(),
                  (e['verts'] as num).toInt(),
                ),
            ],
            sphere: switch ((m['extras'] as Map)['boundingSphere']) {
              {'center': final List c, 'radius': final num r} => (
                v(c),
                r.toDouble(),
              ),
              _ => null,
            },
          ),
    };
  }
}

/// The skinned caster box (formats/telltale/visual/shadows.md "View
/// culling"): for every palette entry with
/// vertices, `S_b·centre ± radius`, where [skin] gives the bone's skinning
/// matrix into the agent's root space (null: no such joint, skipped).
/// Null when no entry contributed (the exe then keeps the static box).
(Vector3, Vector3)? paletteBox(
  Iterable<PaletteSphere> entries,
  Matrix4? Function(String bone) skin,
) {
  final list = entries.toList();
  return paletteBoxOf(list, [
    for (final e in list) e.verts > 0 ? skin(e.bone) : null,
  ]);
}

/// [paletteBox] with each entry's skinning matrix at its index of [skins].
(Vector3, Vector3)? paletteBoxOf(
  List<PaletteSphere> entries,
  List<Matrix4?> skins,
) {
  // alloc: the box's corners of a caller that keeps none
  final mn = Vector3.zero(), mx = Vector3.zero();
  return paletteBoxInto(entries, skins, mn, mx) ? (mn, mx) : null;
}

/// [paletteBoxOf] written into [mn] and [mx]. Returns false when no entry
/// gives a sphere. [mn] and [mx] are then left as they were.
bool paletteBoxInto(
  List<PaletteSphere> entries,
  List<Matrix4?> skins,
  Vector3 mn,
  Vector3 mx,
) {
  var any = false;
  // Scratch vectors, the same operations as `c - r` and `c + r`.
  final c = _boxC, r = _boxR, lo = _boxLo, hi = _boxHi;
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    if (e.verts <= 0) continue;
    final s = skins[i];
    if (s == null) continue;
    s.transformed3(e.center, c);
    r.splat(e.radius);
    lo
      ..setFrom(c)
      ..sub(r);
    hi
      ..setFrom(c)
      ..add(r);
    if (!any) {
      mn.setFrom(lo);
      mx.setFrom(hi);
      any = true;
    } else {
      Vector3.min(mn, lo, mn);
      Vector3.max(mx, hi, mx);
    }
  }
  return any;
}

/// Whether a skinned agent's posed box [mn] to [mx] in its root space,
/// placed by [toWorld] in the Telltale frame, meets [frustum] in the
/// mirrored frame. The test takes the box's bounding sphere grown by half,
/// as the bind-pose test grows a skinned sphere. Palette spheres do not
/// hold every posed vertex (formats/telltale/visual/shadows.md "View
/// culling"). [scratch] receives the sphere.
bool posedBoxInView(
  Frustum frustum,
  Vector3 mn,
  Vector3 mx,
  Matrix4 toWorld,
  Sphere scratch,
) {
  final c = scratch.center
    ..setValues((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, (mn.z + mx.z) * 0.5);
  toWorld.transform3(c);
  c.z = -c.z;
  scratch.radius =
      0.5 * mn.distanceTo(mx) * toWorld.getMaxScaleOnAxis() * 1.5 + 0.01;
  return frustum.intersectsWithSphere(scratch);
}

final _boxC = Vector3.zero(),
    _boxR = Vector3.zero(),
    _boxLo = Vector3.zero(),
    _boxHi = Vector3.zero();

/// A local box's 8 corners in the exe's order (c0 (mnx, mny, mnz),
/// c1 (mnx, mny, mxz), c2 (mnx, mxy, mxz), c3 (mnx, mxy, mnz), c4..c7 the
/// same with mxx), through [toWorld]. [fitCaster]'s eye distance uses
/// |c0 − c7|: the local XY diagonal.
List<Vector3> exeCorners(Vector3 mn, Vector3 mx, Matrix4 toWorld) =>
    exeCornersInto(mn, mx, toWorld, [
      for (var i = 0; i < 8; i++) Vector3.zero(),
    ]);

/// Writes [exeCorners] into the 8 vectors of [out] and returns [out].
List<Vector3> exeCornersInto(
  Vector3 mn,
  Vector3 mx,
  Matrix4 toWorld,
  List<Vector3> out,
) {
  for (var i = 0; i < 8; i++) {
    final x = i < 4 ? mn.x : mx.x;
    final yz = i & 3;
    toWorld.transform3(
      out[i]
        ..setValues(x, yz < 2 ? mn.y : mx.y, yz == 0 || yz == 3 ? mn.z : mx.z),
    );
  }
  return out;
}

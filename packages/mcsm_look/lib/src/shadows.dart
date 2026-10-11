import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'light.dart';
import 'scene_look.dart';

/// The type-3 "Directional shadows" lights that are on (0x682e90 dispatch;
/// research/2026-10-10/sp3e2/REPORT-shadows-specular.md §1.0).
List<TtLight> shadowLights(Iterable<TtLight> lights) => [
  for (final l in lights)
    if (l.type == 3 && l.on) l,
];

/// Whether [a] casts into [l]'s maps (0x680450 → 0x6a7100): with a "Render
/// Shadow Cast Group", [l] must be in that group; otherwise in any of the
/// agent's lighting groups [agentGroups].
bool castsFor(AgentLook a, TtLight l, Set<String> agentGroups) =>
    a.castShadow &&
    (a.castGroup != null
        ? l.groups.contains(a.castGroup)
        : l.groups.any(agentGroups.contains));

/// Whether a material of [a] in light group [materialGroup] receives [l]'s
/// shadows (S2 §1d, 0x6a2151): Receive Shadows (or Decal), and [l] in the
/// receive group when set, else in the material's group.
bool receivesFor(AgentLook a, TtLight l, String materialGroup) =>
    (a.receiveShadows || a.receiveShadowsDecal) &&
    l.groups.contains(a.receiveGroup ?? materialGroup);

/// One caster's light camera (S2 §1a): [viewProj] maps the Telltale world to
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
  final Matrix4 viewProj;

  /// The snapped light-view box and the texel sizes it was snapped to.
  final Vector3 min, max, texel;
  final double near, far, biasDepth;
}

/// The exe's fit (0x680910 → 0x987f80) for a caster's 8 world [corners]
/// (Telltale frame, in [exeCorners]' order: the eye distance is
/// 0.7·|c0 − c7|), the light's [travel] direction (its rotation·(0,0,1))
/// and [bias] (Light Shadow Bias, world units):
/// eye = C − dir·0.7·|c0 − c7| looking at C; the corners' light-view box,
/// padded by half a texel and snapped to texels of N = 1022 per axis;
/// orthographic with near = −max.z, far = −min.z (the view looks down −Z).
/// The caster map's transform from flutter_scene world (the Telltale frame
/// mirrored by F = diag(1, 1, −1)) to the light's NDC: F, then the fit. F
/// mirrors the world and the exe's look-at (0x674820) and ortho (0x672880)
/// are right-handed, so fit.viewProj · F already has the orientation of
/// flutter_scene's own cameras: back-face culling keeps the light-facing
/// faces, the exe's first-depth map (material cull mode, never inverted:
/// 0x6a32ae, 0x987be6; research/2026-10-11/sp3g/REPORT-pig-shadow.txt).
Matrix4 lightNdc(ShadowFit fit) =>
    fit.viewProj * Matrix4.diagonal3Values(1, 1, -1);

ShadowFit fitCaster(List<Vector3> corners, Vector3 travel, double bias) {
  const n = 1022.0;
  final lo = corners.fold(corners.first.clone(), (a, c) {
    Vector3.min(a, c, a);
    return a;
  });
  final hi = corners.fold(corners.first.clone(), (a, c) {
    Vector3.max(a, c, a);
    return a;
  });
  final center = (lo + hi) * 0.5;
  final diag = (corners[0] - corners[7]).length;
  final f = travel.normalized();
  final eye = center - f * (0.7 * diag);
  // A right-handed look-at toward C (0x674820). The exe's up comes from
  // 0x677d10's yaw/pitch with roll 0: (0, 1, 0) except straight up or down.
  final up = f.y.abs() > 0.99 ? Vector3(0, 0, 1) : Vector3(0, 1, 0);
  final zc = -f;
  final xc = up.cross(zc)..normalize();
  final yc = zc.cross(xc);
  final view = Matrix4.identity()
    ..setRow(0, Vector4(xc.x, xc.y, xc.z, -xc.dot(eye)))
    ..setRow(1, Vector4(yc.x, yc.y, yc.z, -yc.dot(eye)))
    ..setRow(2, Vector4(zc.x, zc.y, zc.z, -zc.dot(eye)));
  final mn = Vector3.all(double.infinity), mx = Vector3.all(-double.infinity);
  for (final c in corners) {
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
  final near = -mx.z, far = -mn.z;
  final sx = 2 / (mx.x - mn.x), sy = 2 / (mx.y - mn.y);
  final sz = 1 / math.max(far - near, 1e-12);
  final ortho = Matrix4.identity()
    ..setRow(0, Vector4(sx, 0, 0, -1 - mn.x * sx))
    ..setRow(1, Vector4(0, sy, 0, -1 - mn.y * sy))
    // z_ndc = (−v.z − near)/(far − near)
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

/// A mesh's caster bounds from its GLB extras (converter 3e2-r1): the stored
/// mBoundingBox and its palette spheres.
class MeshBounds {
  MeshBounds(this.min, this.max, this.palettes);
  final Vector3 min, max;
  final List<PaletteSphere> palettes;

  /// Every glTF mesh in [glbPath] by name (`<mesh>.d3dmesh`).
  static Map<String, MeshBounds> readGlb(String glbPath) {
    final bytes = File(glbPath).readAsBytesSync();
    final len = ByteData.sublistView(bytes).getUint32(12, Endian.little);
    final j =
        jsonDecode(utf8.decode(bytes.sublist(20, 20 + len)))
            as Map<String, Object?>;
    Vector3 v(Object? x) {
      final l = (x as List).cast<num>();
      return Vector3(l[0].toDouble(), l[1].toDouble(), l[2].toDouble());
    }

    return {
      for (final m in ((j['meshes'] as List?) ?? const []).cast<Map>())
        if ((m['extras'] as Map?)?['boundingBox'] case final Map box)
          m['name'] as String: MeshBounds(v(box['min']), v(box['max']), [
            for (final e
                in (((m['extras'] as Map)['bonePalettes'] as List?) ?? const [])
                    .cast<Map>())
              PaletteSphere(
                e['bone'] as String? ?? '',
                v(e['center']),
                (e['radius'] as num).toDouble(),
                (e['verts'] as num).toInt(),
              ),
          ]),
    };
  }
}

/// The skinned caster box (0x69dac0, sp3e3 Q1): for every palette entry with
/// vertices, `S_b·centre ± radius`, where [skin] gives the bone's skinning
/// matrix into the agent's root space (null: no such joint, skipped).
/// Null when no entry contributed (the exe then keeps the static box).
(Vector3, Vector3)? paletteBox(
  Iterable<PaletteSphere> entries,
  Matrix4? Function(String bone) skin,
) {
  Vector3? mn, mx;
  for (final e in entries) {
    if (e.verts <= 0) continue;
    final s = skin(e.bone);
    if (s == null) continue;
    final c = s.transformed3(e.center);
    final r = Vector3.all(e.radius);
    final lo = c - r, hi = c + r;
    if (mn == null || mx == null) {
      mn = lo;
      mx = hi;
    } else {
      Vector3.min(mn, lo, mn);
      Vector3.max(mx, hi, mx);
    }
  }
  return mn == null || mx == null ? null : (mn, mx);
}

/// A local box's 8 corners in the exe's order (0x6a8f30: c0 (mnx, mny, mnz),
/// c1 (mnx, mny, mxz), c2 (mnx, mxy, mxz), c3 (mnx, mxy, mnz), c4..c7 the
/// same with mxx), through [toWorld]. [fitCaster]'s eye distance uses
/// |c0 − c7|: the local XY diagonal.
List<Vector3> exeCorners(Vector3 mn, Vector3 mx, Matrix4 toWorld) => [
  for (final x in [mn.x, mx.x])
    for (final (y, z) in [
      (mn.y, mn.z),
      (mn.y, mx.z),
      (mx.y, mx.z),
      (mx.y, mn.z),
    ])
      toWorld.transformed3(Vector3(x, y, z)),
];

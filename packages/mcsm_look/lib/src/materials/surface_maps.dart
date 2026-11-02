import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'agent_look.dart';
import 'materials.dart';

/// S1's environment and normal maps on the Mesh effect, from the shader pack
/// (MCSM_pc_Shaders_mem.t3fxpack; formats/telltale/visual/shading.md
/// "Environment maps" and "Normal maps"). TtMesh draws them with the `aux`
/// constants and one extra
/// sampler (`aux_map`): no S1 program has both ENV_TEXTURE and
/// BUMP_TEXTURE, so the one sampler holds whichever the set has.

/// sMaterialBumpDepth = mfBumpHeight × the normal-map instance's +0xac (1)
/// × 2.6.
double bumpDepth(TtMaterial tt) => tt.bumpHeight * 2.6;

/// TtMesh's `aux`: x 1 = ENV_TEXTURE, y 1 = BUMP_TEXTURE, z
/// sMaterialBumpDepth.
Vector4 surfaceMapParams(TtMaterial tt) => Vector4(
  tt.environment != null ? 1 : 0,
  tt.normalMap != null ? 1 : 0,
  bumpDepth(tt),
  0,
);

/// TtMesh's DETAIL_TEXTURE constants for [tt] under [look]'s keys (the
/// Ep105–108 packs' Mesh programs, e.g. Shaders106 ps 842): `detail_xform`
/// is the detail instance's 2×2 texture matrix (sTextureMatrix2, c42) and
/// `detail_move` its translation (c41.zw) in xy, sDetailAlpha (c35.x: the
/// detail instance's `<stem> - Alpha`, default 1; formats/telltale/visual/
/// materials.md "Draw builder") in z and 1 (the set has a detail
/// map) in w. The detail texture shares `aux_map` with the environment and
/// normal maps; no S1 program has DETAIL_TEXTURE with either.
({Vector4 xform, Vector4 move}) detailParams(TtMaterial tt, AgentLook look) {
  if (tt.detail == null) {
    return (xform: Vector4(1, 0, 0, 1), move: Vector4.zero());
  }
  final m = look.textureMatrix(tt.detailTexture);
  final t = m.t;
  return (
    xform: m.m,
    move: Vector4(t.x, t.y, look.textureInstance(tt.detailTexture).alpha, 1),
  );
}

/// The diffuse texel after DETAIL_TEXTURE (ps 842): `lerp(diffuse.rgb,
/// detail.rgb, detail.a · sDetailAlpha)`; the alpha stays the diffuse's.
Vector4 detailBlend(Vector4 diffuse, Vector4 detail, double detailAlpha) {
  final w = detail.w * detailAlpha;
  return Vector4(
    diffuse.x + (detail.x - diffuse.x) * w,
    diffuse.y + (detail.y - diffuse.y) * w,
    diffuse.z + (detail.z - diffuse.z) * w,
    diffuse.w,
  );
}

/// The environment map's UV for a pixel (ps 645/655): R = 2(N·V)N − V with
/// the interpolated world normal [n] and the vertex's unit view vector [v]
/// (toward the camera), then `R.xy·(0.5, −0.5) + 0.5`. Only R.xy is read, so
/// the result is the same in the Telltale frame and in our z-mirrored one.
Vector2 envUv(Vector3 n, Vector3 v) {
  final r = n * (2 * n.dot(v)) - v;
  return Vector2(r.x * 0.5 + 0.5, -r.y * 0.5 + 0.5);
}

/// The environment term (added to the lit colour before the shadow lerp,
/// which scales it by `1 − occ·sMaterialShadowIntensity` like the rest, ps
/// 1413): `env(envUv).rgb · env(uv).a · sMaterialSpecularIntensity`. The
/// second read is the same environment map at the diffuse UV.
Vector3 envTerm(Vector3 envRgb, double envAlphaAtUv, double intensity) =>
    envRgb * (envAlphaAtUv * intensity);

/// The bumped normal (vs 294 / ps 295), Telltale frame. The vertex shader
/// normalises the world tangent as a 4-vector with its sign w, so with a
/// unit tangent and |w| = 1 the tangent row carries 1/√2 and the bitangent
/// `(N × T)·w` carries 1/2; the rows are `(2b·B, 2b·T, 2N, −b·B − b·T − N)`
/// and the pixel shader dots them with `(nm.a, nm.b, nm.g, 1)`:
/// `n = b·B·(2a − 1) + b·T·(2z − 1) + N·(2g − 1)`, then normalised. Red is
/// the specular mask (× the specular term, ps 299).
Vector3 bumpedNormal({
  required Vector3 normal,
  required Vector3 tangent,
  required double sign,
  required Vector4 texel,
  required double depth,
}) {
  final n = normal.normalized();
  final t4 = math.sqrt(tangent.length2 + sign * sign);
  final t = tangent / t4;
  final w = sign / t4;
  final b = n.cross(t) * w;
  final out =
      b * (depth * (2 * texel.w - 1)) +
      t * (depth * (2 * texel.z - 1)) +
      n * (2 * texel.y - 1);
  return out.normalized();
}

/// The lightmap's bump factor with BUMP_TEXTURE + LGT_TEXTURE (ps 1175):
/// `sat(dot(0.57735, normalize(2b·a − b, 2b·z − b, 2g − 1)))`, which
/// multiplies the decoded lightmap (`(lm·s·a)²`) before the vertex light is
/// added.
double lightmapBump(Vector4 texel, double depth) {
  final v = Vector3(
    2 * depth * texel.w - depth,
    2 * depth * texel.z - depth,
    2 * texel.y - 1,
  ).normalized();
  return ((v.x + v.y + v.z) * 0.57735).clamp(0.0, 1.0);
}

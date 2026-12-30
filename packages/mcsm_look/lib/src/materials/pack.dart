import 'package:vector_math/vector_math.dart';

import '../lighting/lighting.dart';
import 'agent_look.dart';
import 'materials.dart';

/// [o] as the TtMesh material's light and SH parameters, BufferLights-style
/// (formats/telltale/visual/shading.md "The Mesh effect's lighting"):
/// slot i in SoA lane
/// 3 − i; colour = final × fade × Light Intensity Diffuse (black when the slot
/// isn't lit); unused lanes contribute nothing (falloff 0). `sh_min.w` = 1
/// when VAR_SH (something was folded), else the shader takes the DC term.
/// The light term's alpha (FX Color's exemption): `light_cc` per lane =
/// final.a × fade × Light Intensity Diffuse, zero with the colour
/// (sLightColorCorrection, the 4th component of the slot's colour vector;
/// formats/telltale/visual/post.md "FX Color"); `sh<k>.w` = the SH's alpha;
/// `cc_params.x` = sSHMin.w.
Map<String, Vector4> packLighting(ObjectLighting o) =>
    packLightingInto({for (final k in lightingKeys) k: Vector4.zero()}, o);

/// The keys [packLighting] fills, in its order.
const lightingKeys = [
  'light_px',
  'light_py',
  'light_pz',
  'light_r',
  'light_g',
  'light_b',
  'light_cc',
  'light_sr',
  'light_sg',
  'light_sb',
  'light_min',
  'light_inv',
  'light_wa',
  'light_wb',
  'sh0',
  'sh1',
  'sh2',
  'sh3',
  'sh4',
  'sh5',
  'sh6',
  'sh7',
  'sh8',
  'sh_min',
  'cc_params',
];

/// [packLighting] into [out]'s vectors (every key of [lightingKeys]),
/// rewritten in place: a caller that keeps one map per object allocates
/// nothing per frame. Returns [out].
Map<String, Vector4> packLightingInto(
  Map<String, Vector4> out,
  ObjectLighting o,
) {
  packLightingValues([for (final k in lightingKeys) out[k]!], o);
  return out;
}

// A light's sLightPosition, written in place for each slot.
final _position = Vector3.zero();

/// [packLightingInto] into [out], the vectors of [lightingKeys] in their
/// order.
void packLightingValues(List<Vector4> out, ObjectLighting o) {
  final px = out[0]..setZero(), py = out[1]..setZero();
  final pz = out[2]..setZero();
  final r = out[3]..setZero(), g = out[4]..setZero();
  final b = out[5]..setZero();
  final cc = out[6]..setZero();
  final sr = out[7]..setZero(), sg = out[8]..setZero();
  final sb = out[9]..setZero();
  final mn = out[10]..setZero(), inv = out[11]..setZero();
  final wa = out[12]..setValues(1, 1, 1, 1);
  final wb = out[13]..setZero();
  for (var i = 0; i < o.slots.length && i < 4; i++) {
    final s = o.slots[i];
    final lane = 3 - i;
    final l = s.light;
    final p = l.bufferPositionInto(_position);
    px[lane] = p.x;
    py[lane] = p.y;
    pz[lane] = p.z;
    final fc = l.finalColor;
    if (s.lit) {
      // final.xyz × (fade × Light Intensity Diffuse), each component
      // rounded to float32 once, as Vector3 * double stores it.
      final k = s.fade * l.diffuseIntensity;
      r[lane] = fc.x * k;
      g[lane] = fc.y * k;
      b[lane] = fc.z * k;
      cc[lane] = fc.w * (s.fade * l.diffuseIntensity);
    }
    // Specular: final × fade × Light Intensity Specular (not zeroed with
    // the diffuse colour).
    final k = s.fade * l.specularIntensity;
    sr[lane] = fc.x * k;
    sg[lane] = fc.y * k;
    sb[lane] = fc.z * k;
    mn[lane] = l.falloffMin;
    inv[lane] = l.falloffInvDelta;
    wa[lane] = l.wrapA;
    wb[lane] = l.wrapB;
  }
  for (var k = 0; k < 9; k++) {
    out[14 + k].setValues(o.sh[k].x, o.sh[k].y, o.sh[k].z, o.shCc[k]);
  }
  out[23].setValues(
    o.shMin.x,
    o.shMin.y,
    o.shMin.z,
    o.features & 4 != 0 ? 1 : 0,
  );
  out[24].setValues(o.shMinCc, 0, 0, 0);
}

/// The TtMesh material constants that change only with the agent's or the
/// scene's keys (BufferMaterial/BufferScene):
/// `mode` (lightmapped, per-pixel, alpha test or 2 for one that gives way to the
/// camera ([AgentLook.clearsWay]), vertex colour), `lm` (HDR
/// lightmap scale, alpha ref, vertex alpha, emissive intensity), `misc` (1 for a
/// UV1 lightmap and 2 for [lightmapIsColor], exposure, fog on, [varAlpha]: the program has VAR_ALPHA, read by
/// TtMeshAdd), the diffuse and ambient colours, the fog and
/// `uv_xform` (the [diffuseTexture]'s animated Scale/Move keys on the agent)
/// and `color_plane` (the scene's FX Color plane, [colorPlane], unless the
/// agent opts out).
Map<String, Vector4> materialParams({
  required Family family,
  required bool alphaTest,
  required bool vertexColor,
  required double lightmapScale,
  required bool lightmapOnUv1,
  bool lightmapIsColor = false,
  required Vector4 materialDiffuse,
  required Vector4 materialAmbient,
  required AgentLook agent,
  String? diffuseTexture,
  required ({bool enabled, double near, double far, Vector4 color}) sceneFog,
  required double emissiveIntensity,
  required double exposure,
  Vector4? colorPlane,
  bool varAlpha = false,
  TextureInstanceKeys instance = TextureInstanceKeys.none,
}) {
  // Fog Override settings swaps in the mesh's own enabled/near/far when any
  // of them differs from the scene's; the draw then rebuilds the view's fog
  // block with the mesh's Fog Mesh Color (RO +0x418) when its fog is on,
  // else 0 (no fog: f has FogColor.a in it). Without that difference the
  // view's block stands: the scene's colour, 0 with scene fog off
  // (formats/telltale/visual/shading.md "Fog blocks and Fog Mesh Color").
  final override =
      agent.fogOverride &&
      (agent.fogMeshEnabled != sceneFog.enabled ||
          agent.fogMeshNear != sceneFog.near ||
          agent.fogMeshFar != sceneFog.far);
  final on = override ? agent.fogMeshEnabled : sceneFog.enabled;
  final near = override ? agent.fogMeshNear : sceneFog.near;
  final far = override ? agent.fogMeshFar : sceneFog.far;
  final fogColor = !on
      ? Vector4.zero()
      : override
      ? agent.fogMeshColor.clone()
      : sceneFog.color.clone();
  final range = far - near;
  final d = agent.diffuseColor;
  // The texture instance's Light Color Diffuse (rgb), and its Light
  // Intensity × Light Intensity Diffuse, which scales all four
  // (formats/telltale/visual/materials.md "Texture instance draw keys").
  final tint = agent.textureDiffuse(diffuseTexture);
  final li = instance.lightIntensity * instance.lightIntensityDiffuse;
  return {
    'mode': Vector4(
      family == Family.lightmapped ? 1 : 0,
      family == Family.skinned ? 1 : 0,
      alphaTest ? (agent.clearsWay ? 2 : 1) : 0,
      vertexColor ? 1 : 0,
    ),
    // sAlphaRef: the instance's Alpha Ref when ≥ 0; sVertexAlpha: the
    // agent's × the instance's Alpha (same section).
    'lm': Vector4(
      lightmapScale,
      instance.alphaRef >= 0 ? instance.alphaRef : agent.alphaRef,
      agent.vertexAlpha * instance.alpha,
      emissiveIntensity,
    ),
    'misc': Vector4(
      lightmapIsColor ? 2 : (lightmapOnUv1 ? 1 : 0),
      exposure,
      on ? 1 : 0,
      varAlpha ? 1 : 0,
    ),
    'diffuse_color': Vector4(
      d.x * materialDiffuse.x * tint.x * li,
      d.y * materialDiffuse.y * tint.y * li,
      d.z * materialDiffuse.z * tint.z * li,
      d.w * materialDiffuse.w * li,
    ),
    // w: Render Color Correction (+0x388) + the material ambient's 0
    // (formats/telltale/visual/post.md "FX Color").
    'ambient_color': Vector4(
      agent.emissionColor.x + materialAmbient.x,
      agent.emissionColor.y + materialAmbient.y,
      agent.emissionColor.z + materialAmbient.z,
      agent.renderColorCorrection,
    ),
    // sColorPlaneColor (scene_look.dart colorPlane) while the draw has
    // VAR_COLOR_CORRECTION: the agent's Render FX Color Enabled masks it;
    // zero is the variant's absence.
    'color_plane': agent.renderFxColorEnabled && colorPlane != null
        ? colorPlane.clone()
        : Vector4.zero(),
    'fog_color': fogColor,
    'fog_params': Vector4(near, 1 / (range > 1e-6 ? range : 1e-6), 0, 0),
    'uv_xform': agent.textureTransform(diffuseTexture),
    'uv_rot': agent.textureRotation(diffuseTexture),
  };
}

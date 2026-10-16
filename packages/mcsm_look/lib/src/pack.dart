import 'package:vector_math/vector_math.dart';

import 'lighting.dart';
import 'materials.dart';
import 'scene_look.dart';

/// [o] as the TtMesh material's light and SH parameters, BufferLights-style
/// (research/2026-10-10/sp3e/REPORT-look-re.md §2.5): slot i in SoA lane
/// 3 − i; colour = final × fade × Light Intensity Diffuse (black when the slot
/// isn't lit); unused lanes contribute nothing (falloff 0). `sh_min.w` = 1
/// when VAR_SH (something was folded), else the shader takes the DC term.
/// The light term's alpha (FX Color's exemption): `light_cc` per lane =
/// final.a × fade × Light Intensity Diffuse, zero with the colour
/// (sLightColorCorrection, the 4th component of the slot's colour vector,
/// 0x98125f–0x9812ba → 0x981572); `sh<k>.w` = the SH's alpha; `cc_params.x`
/// = sSHMin.w.
Map<String, Vector4> packLighting(ObjectLighting o) {
  final px = Vector4.zero(), py = Vector4.zero(), pz = Vector4.zero();
  final r = Vector4.zero(), g = Vector4.zero(), b = Vector4.zero();
  final cc = Vector4.zero();
  final sr = Vector4.zero(), sg = Vector4.zero(), sb = Vector4.zero();
  final mn = Vector4.zero(), inv = Vector4.zero();
  final wa = Vector4.all(1), wb = Vector4.zero();
  for (var i = 0; i < o.slots.length && i < 4; i++) {
    final s = o.slots[i];
    final lane = 3 - i;
    final l = s.light;
    final p = l.bufferPosition;
    px[lane] = p.x;
    py[lane] = p.y;
    pz[lane] = p.z;
    if (s.lit) {
      final c = l.finalColor.xyz * (s.fade * l.diffuseIntensity);
      r[lane] = c.x;
      g[lane] = c.y;
      b[lane] = c.z;
      cc[lane] = l.finalColor.w * (s.fade * l.diffuseIntensity);
    }
    // Specular: final × fade × Light Intensity Specular (not zeroed with
    // the diffuse colour, LRE §2.5).
    final sc = l.finalColor.xyz * (s.fade * l.specularIntensity);
    sr[lane] = sc.x;
    sg[lane] = sc.y;
    sb[lane] = sc.z;
    final f = l.falloff;
    mn[lane] = f.minDistance;
    inv[lane] = f.invDelta;
    final w = l.wrapAround;
    wa[lane] = w.a;
    wb[lane] = w.b;
  }
  return {
    'light_px': px,
    'light_py': py,
    'light_pz': pz,
    'light_r': r,
    'light_g': g,
    'light_b': b,
    'light_cc': cc,
    'light_sr': sr,
    'light_sg': sg,
    'light_sb': sb,
    'light_min': mn,
    'light_inv': inv,
    'light_wa': wa,
    'light_wb': wb,
    for (var k = 0; k < 9; k++)
      'sh$k': Vector4(o.sh[k].x, o.sh[k].y, o.sh[k].z, o.shCc[k]),
    'sh_min': Vector4(
      o.shMin.x,
      o.shMin.y,
      o.shMin.z,
      o.features & 4 != 0 ? 1 : 0,
    ),
    'cc_params': Vector4(o.shMinCc, 0, 0, 0),
  };
}

/// The TtMesh material constants that change only with the agent's or the
/// scene's keys (BufferMaterial/BufferScene, REPORT-look-re §2.2–2.3):
/// `mode` (lightmapped, per-pixel, alpha test, vertex colour), `lm` (HDR
/// lightmap scale, alpha ref, vertex alpha, emissive intensity), `misc` (UV1
/// lightmap, exposure, fog on, [varAlpha]: the program has VAR_ALPHA, read by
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
  // of them differs from the scene's (0x6abee7–0x6abf38). The draw then
  // rebuilds the view's fog block (bit 0x2, 0x6ac5e6–0x6ac6b6): the colour
  // becomes the mesh's Fog Mesh Color (RO +0x418) when its fog is on, else 0
  // (no fog: f has FogColor.a in it); without that difference the view's
  // block stands, the scene's colour (0 with scene fog off, 0x65ac08).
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
  // The texture instance's Light Color Diffuse (rgb, 0x6a24a2).
  final tint = agent.textureDiffuse(diffuseTexture);
  // The instance's Light Intensity scales all four (0x6a2211, 0x6a24d6..).
  final li = instance.lightIntensity;
  return {
    'mode': Vector4(
      family == Family.lightmapped ? 1 : 0,
      family == Family.skinned ? 1 : 0,
      alphaTest ? 1 : 0,
      vertexColor ? 1 : 0,
    ),
    // sAlphaRef: the instance's Alpha Ref when ≥ 0 (0x6a1fb3); sVertexAlpha:
    // the agent's × the instance's Alpha (0x6a2470–0x6a248a).
    'lm': Vector4(
      lightmapScale,
      instance.alphaRef >= 0 ? instance.alphaRef : agent.alphaRef,
      agent.vertexAlpha * instance.alpha,
      emissiveIntensity,
    ),
    'misc': Vector4(
      lightmapOnUv1 ? 1 : 0,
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
    // (0x6a2281–0x6a2300, 0x6a25fd).
    'ambient_color': Vector4(
      agent.emissionColor.x + materialAmbient.x,
      agent.emissionColor.y + materialAmbient.y,
      agent.emissionColor.z + materialAmbient.z,
      agent.renderColorCorrection,
    ),
    // sColorPlaneColor (scene_look.dart colorPlane) while the draw has
    // VAR_COLOR_CORRECTION: the agent's Render FX Color Enabled masks it
    // (0x6abf40); zero is the variant's absence.
    'color_plane': agent.renderFxColorEnabled && colorPlane != null
        ? colorPlane.clone()
        : Vector4.zero(),
    'fog_color': fogColor,
    'fog_params': Vector4(near, 1 / (range > 1e-6 ? range : 1e-6), 0, 0),
    'uv_xform': agent.textureTransform(diffuseTexture),
  };
}

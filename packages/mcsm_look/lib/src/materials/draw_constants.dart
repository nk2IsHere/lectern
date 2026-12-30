import 'package:vector_math/vector_math.dart';

import '../frame/scene_look.dart';
import '../lighting/specular.dart';
import 'agent_look.dart';
import 'materials.dart';
import 'pack.dart';
import 'surface_maps.dart';

/// sMaterialEmissiveIntensity = 2 × the emissive texture instance's "Light
/// Intensity Emissive" (`lm.w`; formats/telltale/visual/materials.md
/// "Texture instance draw keys").
const ttEmissiveIntensity = 2.0;

/// Whether [tt] draws as a set with a light map under [look]'s keys: one with a map
/// of its own, or one of an agent that has the value of a map
/// ([AgentLook.lightMapColor]).
bool ttLightmapped(TtMaterial tt, AgentLook look) =>
    tt.family == Family.lightmapped || _takesLightMapColor(tt, look);

/// Whether the value of [look] stands for a light map of [tt]. A set with a rig has
/// none, and one with a detail map uses the row of the value for that.
bool _takesLightMapColor(TtMaterial tt, AgentLook look) =>
    look.lightMapColor != null &&
    tt.family == Family.vertexLit &&
    tt.detail == null;

/// The alpha mode [tt] draws with under [look]'s keys now.
int ttDrawMode(TtMaterial tt, AgentLook look) => drawAlphaMode(
  tt,
  instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
  forced: look.alphaForced,
);

/// The draw's blend for alpha [mode]. An opaque draw goes on the alpha
/// path (alpha 1, the pass sorted by Render Layer and depth, whose blend
/// material writes alpha 1 without VAR_ALPHA) when the exe draws it in
/// Main_Alpha ([drawsOnAlphaPath]: a mode other than 0/3 before the demotion
/// of modes 1–3, or the agent's alpha-path flag [AgentLook.alphaPath]), or
/// with `Render Depth Test` false (the pass that draws a material with its
/// own depth test). See formats/telltale/visual/materials.md "The
/// alpha-path flag" [ORACLE ep102 ui_nextTimeOn; ORACLE ep103
/// cs_thePerfectWitherstorm_10].
DrawBlend ttDrawBlend(TtMaterial tt, int mode, AgentLook look) {
  final k = drawBlendOf(mode);
  if (k != DrawBlend.opaque) return k;
  final alphaPath =
      !look.renderDepthTest ||
      drawsOnAlphaPath(
        tt,
        instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
        forced: look.alphaForced,
        agentAlphaPath: look.alphaPath,
      );
  return alphaPath ? DrawBlend.blend : k;
}

/// [tt]'s specular parameters under the agent's [look] and its diffuse
/// texture instance's keys.
SpecParams ttSpec(TtMaterial tt, AgentLook look) => specularParams(
  materialColor: tt.specularColor,
  power: tt.specularPower,
  reflectivity: tt.reflectivity,
  agent: look,
  instance: look.textureInstance(tt.diffuseTexture),
);

/// [tt]'s TtMesh constants (MaterialParams, all but the lighting
/// [packLighting] writes) under the agent's [look] and the [scene]'s keys
/// this frame: alpha [mode], its texture [instance] keys, the emissive
/// instance's Light Intensity Emissive [emissiveKey], the specular [spec]
/// and whether this frame's slots light it ([specOn]), the FX Color plane.
Map<String, Vector4> ttDrawConstants(
  TtMaterial tt,
  AgentLook look,
  SceneLook scene,
  double exposure,
  SpecParams spec,
  bool specOn,
  Vector4? colorPlane, {
  required int mode,
  required TextureInstanceKeys instance,
  required double emissiveKey,
}) {
  final m = ttMaterialParams(
    tt,
    look,
    scene,
    exposure,
    colorPlane,
    mode: mode,
    instance: instance,
    emissiveKey: emissiveKey,
  );
  final c = spec.color;
  // A specular variant lights per pixel, skinned or not; so does
  // BUMP_TEXTURE (ps 295: the lights take the bumped normal).
  if (specOn || tt.normalMap != null) m['mode']!.y = 1;
  m['aux'] = surfaceMapParams(tt);
  final detail = detailParams(tt, look);
  if (_takesLightMapColor(tt, look)) {
    // The shaders read the value of a light map from this row
    // (bodies/light_map.glsl).
    final color = look.lightMapColor!;
    detail.xform.setValues(color.x, color.y, color.z, 0);
  }
  m['detail_xform'] = detail.xform;
  m['detail_move'] = detail.move;
  m['spec'] = Vector4(spec.a, spec.b, spec.intensity, specOn ? 1 : 0);
  m['spec_color'] = Vector4(c.x, c.y, c.z, 0);
  return m;
}

/// [tt]'s material constants alone ([materialParams]) for alpha [mode]
/// (default: the set's under [look], [ttDrawMode]) with its texture
/// [instance] keys (default: its diffuse texture's) and the emissive
/// instance's Light Intensity Emissive [emissiveKey].
Map<String, Vector4> ttMaterialParams(
  TtMaterial tt,
  AgentLook look,
  SceneLook scene,
  double exposure,
  Vector4? colorPlane, {
  int? mode,
  TextureInstanceKeys? instance,
  double emissiveKey = 1,
}) {
  final m = mode ?? ttDrawMode(tt, look);
  return materialParams(
    family: ttLightmapped(tt, look) ? Family.lightmapped : tt.family,
    alphaTest: modeAlphaTests(m),
    vertexColor: tt.vertexColor,
    lightmapScale: tt.lightmapScale,
    lightmapOnUv1: tt.lightmapUvSet == 1,
    lightmapIsColor: _takesLightMapColor(tt, look),
    materialDiffuse: tt.diffuseColor,
    materialAmbient: tt.ambientColor,
    agent: look,
    diffuseTexture: tt.diffuseTexture,
    sceneFog: (
      enabled: scene.fogEnabled,
      near: scene.fogNear,
      far: scene.fogFar,
      color: scene.fogColor,
    ),
    emissiveIntensity: tt.emissive == null
        ? 0
        : ttEmissiveIntensity * emissiveKey,
    exposure: exposure,
    colorPlane: colorPlane,
    varAlpha: modeHasVarAlpha(m),
    instance: instance ?? look.textureInstance(tt.diffuseTexture),
  );
}

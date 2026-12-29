// Light agents read from their `Light *` keys.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import '../frame/key_values.dart';
import '../frame/scene_look.dart' show ValueOf;
import 'light.dart';

/// The smallest `Light Wrap Around` a light keeps (formats/telltale/visual/
/// shading.md "Light Wrap Around is clamped").
const double _minWrap = -0.9999989867210388;

/// The scene's light agents with their keys (positions are set per frame).
/// [scene]: that 3D scene's lights (an episode slice tags each agent with
/// its scene); default the untagged main scene's.
List<TtLight> readLights(SliceIndex slice, ValueOf v, {String? scene}) => [
  for (final a in scene == null ? slice.agents : slice.allAgents)
    // The game scene's lights only: an added scene's agents carry `scene`
    // (ui_menuPause's lights light its own UI, not the treehouse).
    if (a.kind == 'light' &&
        (scene == null
            ? a.scene == null
            : (a.scene ?? slice.sceneName ?? '').toLowerCase() ==
                  scene.toLowerCase()))
      lightFromKeys(a.name, (k) => v(a.name, k)),
];

/// One light agent from its `Light *` keys (module_light.prop defaults).
TtLight lightFromKeys(String name, Object? Function(String key) k) {
  final type = switch (k('Light Type')) {
    {'mLightType': final num t} => t.toInt(),
    _ => 1,
  };
  final groups = <String>{
    for (final g in (k('Light Groups') as List?) ?? const [])
      if (keySym(g) case final String s) s,
  };
  return TtLight(
    name: name,
    type: type,
    // An empty set lights no group, not `default` (shading.md "Light
    // selection per object and light group").
    groups: groups,
    color: keyColor(k('Light Color'), Vector4(1, 1, 1, 1)),
    colorDark: keyColor(k('Light Color Dark'), Vector4(0, 0, 0, 1)),
    intensity: keyNum(k('Light Intensity'), 1),
    dimmer: keyNum(k('Light Dimmer'), 1),
    colorCorrection: keyNum(k('Light Color Correction'), 0),
    diffuseIntensity: keyNum(k('Light Intensity Diffuse'), 1),
    specularIntensity: keyNum(k('Light Intensity Specular'), 1),
    minDistance: keyNum(k('Light Min Distance'), 0.01),
    maxDistance: keyNum(k('Light Max Distance'), 2),
    // The key's setter keeps the value at or above [_minWrap]: the
    // Witherstorm body lights' −50 / −31.5 / −11 all light with that.
    wrap: math.max(keyNum(k('Light Wrap Around'), 0), _minWrap),
    on: keyBool(k('Light Turned On'), true),
    dynamicOnLightmap: keyBool(k('Dynamic on LightMap'), false),
    keyLight: keyBool(k('Light Key Light'), false),
    toonPriority: keyNum(k('Light Toon Priority'), 1),
    shadowBias: keyNum(k('Light Shadow Bias'), 0.2),
    shadowMaxDistance: keyNum(k('Light Shadow Max Distance'), 100),
    // The key's setter clamps it to 1..10 (formats/telltale/visual/
    // shadows.md "Casters and keys").
    shadowCascades: keyNum(k('Light Shadow Cascades'), 1).toInt().clamp(1, 10),
    lamp: keyBool(k('Light Look Lamp'), false),
    // A handle the slice resolved carries its `file`; one naming no file of
    // the install has none (the exe's load finds nothing either).
    spotTexture: switch (k('Light Spot Texture')) {
      {'file': final String f} when f.isNotEmpty => f,
      _ => null,
    },
    spotOuterRadius: keyNum(k('Light Spot Outer Radius'), 0.9),
    spotAlpha: keyNum(k('Light Spot Alpha'), 1),
    spotAlphaMode: switch (k('Light Spot Alpha Mode')) {
      {'mVal': final num m} => m.toInt(),
      _ => 1,
    },
    spotTextureKeys: GoboTextureKeys(
      translate: keyVec2(k('Light Spot Texture Translate'), Vector2.zero()),
      scale: keyVec2(k('Light Spot Texture Scale'), Vector2(1, 1)),
      shear: keyVec2(k('Light Spot Texture Shear'), Vector2.zero()),
      shearOrigin: keyVec2(k('Light Spot Texture Shear Origin'), Vector2(1, 1)),
      rotate: keyNum(k('Light Spot Texture Rotate'), 0),
      rotateOrigin: keyVec2(
        k('Light Spot Texture Rotate Origin'),
        Vector2(1, 1),
      ),
    ),
  );
}

/// Re-reads the per-frame keys of [l] (colour, intensity, dimmer, on, …): a
/// chore can key any of them (`Light Dimmer` in cs_treeHouse_1).
void refreshLight(TtLight l, Object? Function(String key) k) {
  final f = lightFromKeys(l.name, k);
  l
    ..type = f.type
    ..groups = f.groups
    ..color = f.color
    ..colorDark = f.colorDark
    ..intensity = f.intensity
    ..dimmer = f.dimmer
    ..colorCorrection = f.colorCorrection
    ..diffuseIntensity = f.diffuseIntensity
    ..specularIntensity = f.specularIntensity
    ..minDistance = f.minDistance
    ..maxDistance = f.maxDistance
    ..wrap = f.wrap
    ..on = f.on
    ..dynamicOnLightmap = f.dynamicOnLightmap
    ..keyLight = f.keyLight
    ..toonPriority = f.toonPriority
    ..shadowBias = f.shadowBias
    ..shadowMaxDistance = f.shadowMaxDistance
    ..shadowCascades = f.shadowCascades
    ..lamp = f.lamp
    ..spotTexture = f.spotTexture
    ..spotOuterRadius = f.spotOuterRadius
    ..spotAlpha = f.spotAlpha
    ..spotAlphaMode = f.spotAlphaMode
    ..spotTextureKeys = f.spotTextureKeys;
}

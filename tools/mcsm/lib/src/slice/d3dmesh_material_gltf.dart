import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';

import 'material_gltf.dart';

/// The effect that draws every D3DMesh material in the main pass.
const fourLightsEffectName = 'mesh_four_lights';

/// The outline flag of a T3MeshMaterial, which draws the set's hull.
const _outlineFlag = 0x200000;

/// Writes the glTF form of the D3DMesh material [mat] from its
/// classification [t] (formats/port/material-extension.md "D3DMesh
/// materials"). The members that the converter wrote, the base texture,
/// `alphaMode` and `doubleSided`, keep their values. [texture] gives the glTF
/// texture of a texture image's path, or null when the slice lacks it.
GltfMaterial d3dMeshGltfMaterial(
  Map<String, Object?> mat,
  TtMaterial t,
  int? Function(String image) texture,
) {
  final used = <String>{ownMaterialExtension};
  final exact = <String, Object?>{};
  final pbr = <String, Object?>{
    ...((mat['pbrMetallicRoughness'] as Map?) ?? const {})
        .cast<String, Object?>(),
  };
  final out = <String, Object?>{
    for (final k in const ['doubleSided', 'alphaMode', 'alphaCutoff'])
      if (mat.containsKey(k)) k: mat[k],
    'pbrMetallicRoughness': pbr,
  };
  final ext = <String, Object?>{};
  final baseSet = (pbr['baseColorTexture'] as Map?)?['texCoord'] as int? ?? 0;
  Map<String, Object?>? info(String? image, [int set = 0]) {
    final i = image == null ? null : texture(image);
    if (i == null) return null;
    return {'index': i, if (set != 0) 'texCoord': set};
  }

  final d = t.diffuseColor;
  pbr['baseColorFactor'] = _unit([d.x, d.y, d.z, d.w], exact);
  pbr['metallicFactor'] = 0.0;
  final s = t.specularColor;
  final specular = s.x > 0 || s.y > 0 || s.z > 0;
  final lobe = t.specularPower / 4;
  pbr['roughnessFactor'] = specular
      ? math.sqrt(2 / (lobe + 2)).clamp(0.02, 1.0)
      : 1.0;
  final own = <String, Object?>{
    'effect': fourLightsEffectName,
    'surface': 'standard',
    'lightingModel': specular ? 'phong' : 'diffuse',
    'shading': specular ? 'specular' : 'diffuse',
    'blend': ?lookBlendModes[t.alphaMode],
  };
  if (specular) {
    ext['KHR_materials_specular'] = {
      'specularFactor': t.reflectivity,
      'specularColorFactor': [s.x, s.y, s.z],
    };
    own['lobePower'] = lobe;
  }

  if (info(t.normalMap, baseSet) case final n?) {
    out['normalTexture'] = {
      ...n,
      'scale': t.bumpHeight * 2.6,
      'extensions': {
        ownMaterialExtension: {'swizzle': 'zwy'},
      },
    };
  }
  if (t.environment != null) {
    own['environment'] = {
      'texture': ?info(t.environment),
      'intensity': t.reflectivity,
      'mask': {if (baseSet != 0) 'texCoord': baseSet},
    };
  }
  if (info(t.emissive, baseSet) case final e?) {
    out['emissiveTexture'] = e;
    out['emissiveFactor'] = [1.0, 1.0, 1.0];
    ext['KHR_materials_emissive_strength'] = {'emissiveStrength': 2.0};
  }
  if (t.glowIntensity > 0) own['glow'] = {'factor': t.glowIntensity};
  if (info(t.detail, t.detailUvSet ?? 0) case final i?) {
    own['textures'] = {'detail': i};
  }
  if (t.flags & _outlineFlag != 0) {
    final o = t.outline;
    own['outline'] = {
      'size': o.size,
      'color': [o.color.x, o.color.y, o.color.z, o.color.w],
      'invertColor': [
        o.invertColor.x,
        o.invertColor.y,
        o.invertColor.z,
        o.invertColor.w,
      ],
      'minZSize': o.minZ,
      'maxZSize': o.maxZ,
    };
  }
  if (exact.isNotEmpty) own['exact'] = exact;
  used.addAll(ext.keys);
  out['extensions'] = {...ext, ownMaterialExtension: own};
  return GltfMaterial(out, used, null, null);
}

/// [v] within glTF's [0, 1], the exact value kept in [exact] when it is not.
List<double> _unit(List<double> v, Map<String, Object?> exact) {
  if (v.every((x) => x >= 0 && x <= 1)) return v;
  exact['baseColorFactor'] = v;
  return [for (final x in v) x.clamp(0.0, 1.0)];
}

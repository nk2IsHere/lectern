part of 'mesh_draws.dart';

final _castEnable = s2SymbolConcat(_zero16, 'Material - Shadow Cast Enable');

/// Whether agent [a] is in the light environment's object list, which
/// the key light's cascades cast from and whose boxes make the scene box:
/// its `Render EnvLight Shadow Cast Enable` is not off and a batch of its
/// meshes, default or shadow, has a material that compiled a pass of type
/// 5 with `Material - Shadow Cast Enable` on. BeaconTown's beacon beams
/// (`material_fx_beaconBeam*`, the key off) have shadow batches but never
/// cast. [formats/s2/lighting.md "The key light's cascades"]
bool s2CastsEnvShadow(S2Frame f, S2SceneAgent a) {
  final keys = _agentKeys(f, a);
  return keys.castsEnvShadow &&
      (keys.materialCasts ??= _materialCasts(f.builder.assets, a));
}

bool _materialCasts(S2SliceAssets assets, S2SceneAgent a) {
  for (final stem in a.meshes) {
    final mesh = assets.streams(stem);
    if (mesh == null) continue;
    for (final b in mesh.batches) {
      final m = assets.material(stem, mesh, b.material);
      final slot = m?.$1.slots[0];
      if (slot == null || !slot.passes.any((p) => p.passType == 5)) continue;
      if (_materialKey(m!.$1, m.$2, a, _castEnable) != false) return true;
    }
  }
  return false;
}

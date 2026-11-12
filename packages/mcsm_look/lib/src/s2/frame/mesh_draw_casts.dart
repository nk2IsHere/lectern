part of 'mesh_draws.dart';

final _castEnable = s2SymbolConcat(_zero16, 'Material - Shadow Cast Enable');

/// Whether agent [a] is in the light environment's object list, which
/// the key light's cascades cast from and whose boxes make the scene box:
/// its `Render EnvLight Shadow Cast Enable` is not off and a batch of its
/// meshes, default or shadow, has a material whose blend class (of the
/// mode it takes its passes by) compiled a pass of type 5, with `Material -
/// Shadow Cast Enable` on. BeaconTown's beacon beams
/// (`material_fx_beaconBeam*`, the key off) have shadow batches but never
/// cast; the clay struggle's cracking block (mode 1) and in-world prompts
/// (alpha blends) take class 2, which compiled none, and stay out of the
/// cascades, as in the exe's 114 caster draws. [formats/s2/lighting.md
/// "The key light's cascades"] [ORACLE2 ep201 BeaconTown
/// free walk: tag walk2-struggle, pass 37]
bool s2CastsEnvShadow(S2Frame f, S2SceneAgent a) {
  final keys = _agentKeys(f, a);
  return keys.castsEnvShadow &&
      (keys.materialCasts ??= _materialCasts(f.builder.assets, a, keys));
}

bool _materialCasts(S2SliceAssets assets, S2SceneAgent a, _AgentKeys keys) {
  for (final stem in a.meshes) {
    final mesh = assets.streams(stem);
    if (mesh == null) continue;
    for (final b in mesh.batches) {
      final m = assets.material(stem, mesh, b.material);
      final slot = m?.$1.slots[0];
      if (slot == null) continue;
      final mode = _passBlendMode(
        keys,
        slot,
        _blendMode(keys._read, m!.$1, m.$2),
      );
      if (slot.pass(5, blendMode: mode) == null) continue;
      if (_materialKey(m.$1, m.$2, keys._read, _castEnable) != false) {
        return true;
      }
    }
  }
  return false;
}

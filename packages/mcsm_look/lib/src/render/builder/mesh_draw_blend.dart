part of 'mesh_draws.dart';

/// The blend mode of a material on agent [agent]. It is the material's own
/// mode from its glTF description [look] or else `Material - Blend Mode` of
/// its [chain], unless a legacy material's blend key on the agent gives one.
/// The key is the description's runtime name for `blend`, else
/// T3Material.legacyBlend.
int _blendMode(
  KeyValue agent,
  T3Material m,
  KeyValue chain,
  LookMaterial? look,
) {
  final own = look?.blendMode ?? keyEnum(chain, 'Material - Blend Mode', 0);
  final legacy = look == null ? m.legacyBlend : look.runtimeOf('blend');
  return legacy == null ? own : keyEnum(agent, legacy, own);
}

/// The blend mode a material instance of [slot] with [blendMode] takes its
/// passes by: its alpha form (alphaBlendMode) while the agent's `Render
/// Constant Alpha` is in [0, 1) and the material compiled that form's
/// class, else [blendMode]. The Soluna (a legacy key of 5) takes class 0,
/// blended, and BeaconTown's cracking block (mode 1) class 2, whose alpha
/// is the cracks' (class 0 writes alpha 1: an opaque black cube).
/// [formats/s2/materials.md "Blend classes"] [ORACLE2 ep201 Treasure Room
/// Intro, cs_Enter_1 3.533 s] [ORACLE2 ep201 BeaconTown free walk: tag
/// walk2-struggle, eid 4724]
int _passBlendMode(_AgentKeys keys, MaterialSlot slot, int blendMode) {
  if (!keys.alphaForced) return blendMode;
  final alpha = alphaBlendMode(blendMode);
  return slot.compiles(blendClass(alpha)) ? alpha : blendMode;
}

/// A constant alpha [a] (−1 unset) forces the agent's materials to alpha
/// while in [0, 1). [formats/s2/materials.md "Blend classes"]
bool _alphaForced(double a) => a >= 0 && ucrt.r32(a) < 1;

/// The class of constant alpha value [v]: 0 unset (or negative), 1 set and
/// forcing alpha ([_alphaForced]), 2 set from 1 up.
int _alphaClassOf(Object? v) {
  final a = v is num ? v.toDouble() : -1.0;
  if (a < 0) return 0;
  return _alphaForced(a) ? 1 : 2;
}

part of 'mesh_draws.dart';

/// `Material - Blend Mode` of [m] on agent [a], or a legacy material's
/// blend key on the agent (S2Material.legacyBlend).
int _blendMode(S2KeyValue agent, S2Material m, S2KeyValue chain) =>
    switch (m.legacyBlend) {
      final k? => s2Enum(agent, k, s2Enum(chain, 'Material - Blend Mode', 0)),
      null => s2Enum(chain, 'Material - Blend Mode', 0),
    };

/// The blend mode a material instance of [slot] with [blendMode] takes its
/// passes by: its alpha form (s2AlphaBlendMode) while the agent's `Render
/// Constant Alpha` is in [0, 1) and the material compiled that form's
/// class, else [blendMode]. The Soluna (a legacy key of 5) takes class 0,
/// blended, and BeaconTown's cracking block (mode 1) class 2, whose alpha
/// is the cracks' (class 0 writes alpha 1: an opaque black cube).
/// [formats/s2/materials.md "Blend classes"] [ORACLE2 ep201 Treasure Room
/// Intro, cs_Enter_1 3.533 s] [ORACLE2 ep201 BeaconTown free walk: tag
/// walk2-struggle, eid 4724]
int _passBlendMode(_AgentKeys keys, S2MaterialSlot slot, int blendMode) {
  if (!keys.alphaForced) return blendMode;
  final alpha = s2AlphaBlendMode(blendMode);
  return slot.compiles(s2BlendClass(alpha)) ? alpha : blendMode;
}

/// A constant alpha [a] (−1 unset) forces the agent's materials to alpha
/// while in [0, 1). [formats/s2/materials.md "Blend classes"]
bool _alphaForced(double a) => a >= 0 && ucrt.r32(a) < 1;

// S1's final anti-aliasing (docs/formats/visual.md "Anti-aliasing"): the
// last post entry of a frame, chosen by 0x66c8f0 from the prefs and the
// render quality level, and run once per frame after the last scene of the
// first unbroken run (in draw order) of scenes that take it (0x482dd3,
// 0x4854ac–0x485d9e).

/// The post entry 0x66c8f0 returns: SMAA (entry 0x11: effects 26–28
/// FX_SMAA_EdgeDetect, BlendWeight, Final), FXAA (0x12, effect 25) or a
/// plain copy (0x13).
enum FinalAntiAliasing { smaa, fxaa, none }

/// 0x66c8f0: the prefs' `FX anti-aliasing` off → none; on with
/// `FX anti-aliasing Type` 0 at render quality level 0 → SMAA; on
/// otherwise → FXAA.
FinalAntiAliasing finalAntiAliasingFor({
  required bool prefOn,
  required int type,
  required int level,
}) {
  if (!prefOn) return FinalAntiAliasing.none;
  return level == 0 && type == 0
      ? FinalAntiAliasing.smaa
      : FinalAntiAliasing.fxaa;
}

/// Whether a scene takes the frame's anti-aliasing (its render record's
/// +0x25, 0x48297e–0x4829a6): it has a camera and `After Effects Enabled`
/// (scene +0x168), or the scene key `FX anti-aliasing` (+0x17c, setter
/// 0x4935d0; module_scene.prop false, true in UI key-art scenes).
bool sceneTakesAntiAliasing({
  required bool hasCamera,
  required bool afterEffectsEnabled,
  required bool fxAntiAliasing,
}) => (hasCamera && afterEffectsEnabled) || fxAntiAliasing;

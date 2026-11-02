// S1's final anti-aliasing: the frame's last post entry, picked from the
// prefs and the render quality level, run once after the last scene of the
// first unbroken run (in draw order) of scenes that take it
// (formats/telltale/visual/post.md "Anti-aliasing").

/// The final post entry: SMAA (entry 0x11: effects 26–28
/// FX_SMAA_EdgeDetect, BlendWeight, Final), FXAA (0x12, effect 25) or a
/// plain copy (0x13).
enum FinalAntiAliasing { smaa, fxaa, none }

/// The prefs' `FX anti-aliasing` off → none; on with `FX anti-aliasing Type`
/// 0 at render quality level 0 → SMAA; on otherwise → FXAA.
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
/// +0x25): it has a camera and `After Effects Enabled` (scene +0x168), or the
/// scene key `FX anti-aliasing` (+0x17c; module_scene.prop false, true in UI
/// key-art scenes).
bool sceneTakesAntiAliasing({
  required bool hasCamera,
  required bool afterEffectsEnabled,
  required bool fxAntiAliasing,
}) => (hasCamera && afterEffectsEnabled) || fxAntiAliasing;

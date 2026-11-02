// The scene keys FX_PostColor reads.
import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import '../frame/key_values.dart';

/// The scene keys FX_PostColor reads, as their setters store them (scene
/// +0x1ad..+0x27a, +0x308..+0x324; research/2026-10-14/postfx): Levels
/// (0x493610/20/40, 0x5f3240, plain stores), Tonemap (Intensity ≥ 0
/// 0x493c70, White ≥ 1e-6 0x493ca0, Black ≥ 0 0x493ce0), the RGB tonemap
/// (Signs stored as `x < 0` 0x493ea0), the filmic tonemap (Type 2: Black,
/// White, Filmic Pivot, Shoulder, Toe, Sign, the 0x9f2880 input at post
/// struct +0x18..+0x2c) and the vignette (plain stores).
/// Defaults are the module props' (module_scene.prop,
/// module_scene_tonemap*.prop, module_scene_vignette.prop).
class PostKeys {
  PostKeys({
    this.levelsEnabled = false,
    this.levelsBlack = 0,
    this.levelsWhite = 1,
    this.levelsIntensity = 1,
    this.tonemapEnabled = false,
    this.tonemapType = 1,
    this.tonemapIntensity = 0,
    this.tonemapBlack = 0,
    this.tonemapWhite = 1,
    this.filmicPivot = 0.1,
    this.filmicShoulder = 0,
    this.filmicToe = 1,
    this.filmicNegative = false,
    this.rgbEnabled = false,
    Vector3? rgbBlack,
    Vector3? rgbWhite,
    Vector3? rgbPivot,
    Vector3? rgbShoulder,
    Vector3? rgbToe,
    List<bool>? rgbNegative,
    this.vignetteEnabled = false,
    Vector4? vignetteTint,
    this.vignetteFalloff = 1,
    this.vignetteCenter = 0,
    this.vignetteCorners = 1,
  }) : rgbBlack = rgbBlack ?? Vector3.zero(),
       rgbWhite = rgbWhite ?? Vector3.all(1),
       rgbPivot = rgbPivot ?? Vector3.all(0.1),
       rgbShoulder = rgbShoulder ?? Vector3.zero(),
       rgbToe = rgbToe ?? Vector3.all(1),
       rgbNegative = rgbNegative ?? const [false, true, false],
       vignetteTint = vignetteTint ?? Vector4(0, 0, 0, 1);

  static PostKeys read(Object? Function(String key) k) {
    final type = switch (k('FX Tonemap Type')) {
      {'mVal': final num t} => t.toInt(),
      final num t => t.toInt(),
      _ => 1,
    };
    final signs = keyVec3(k('FX Tonemap RGB Signs'), Vector3(1, -1, 1));
    final white = keyNum(k('FX Tonemap White Point'), 1);
    return PostKeys(
      levelsEnabled: keyBool(k('FX Levels Enabled'), false),
      levelsBlack: keyNum(k('FX Levels Black Point'), 0),
      levelsWhite: keyNum(k('FX Levels White Point'), 1),
      levelsIntensity: keyNum(k('FX Levels Intensity'), 1),
      tonemapEnabled: keyBool(k('FX Tonemap Enabled'), false),
      tonemapType: type,
      tonemapIntensity: math.max(keyNum(k('FX Tonemap Intensity'), 0), 0),
      tonemapBlack: math.max(keyNum(k('FX Tonemap Black Point'), 0), 0),
      tonemapWhite: white - 1e-6 >= 0 ? white : 1e-6,
      filmicPivot: keyNum(k('FX Tonemap Filmic Pivot'), 0.1),
      filmicShoulder: keyNum(k('FX Tonemap Filmic Shoulder Intensity'), 0),
      filmicToe: keyNum(k('FX Tonemap Filmic Toe Intensity'), 1),
      filmicNegative: keyNum(k('FX Tonemap Filmic Sign'), 1) < 0,
      rgbEnabled: keyBool(k('FX Tonemap RGB Enabled'), false),
      rgbBlack: keyVec3(k('FX Tonemap RGB Black Points'), Vector3.zero()),
      rgbWhite: keyVec3(k('FX Tonemap RGB White Points'), Vector3.all(1)),
      rgbPivot: keyVec3(k('FX Tonemap RGB Pivots'), Vector3.all(0.1)),
      rgbShoulder: keyVec3(
        k('FX Tonemap RGB Shoulder Intensities'),
        Vector3.zero(),
      ),
      rgbToe: keyVec3(k('FX Tonemap RGB Toe Intensities'), Vector3.all(1)),
      rgbNegative: [signs.x < 0, signs.y < 0, signs.z < 0],
      vignetteEnabled: keyBool(k('FX Vignette Tint Enabled'), false),
      vignetteTint: keyColor(k('FX Vignette Tint'), Vector4(0, 0, 0, 1)),
      vignetteFalloff: keyNum(k('FX Vignette Falloff'), 1),
      vignetteCenter: keyNum(k('FX Vignette Center'), 0),
      vignetteCorners: keyNum(k('FX Vignette Corners'), 1),
    );
  }

  final bool levelsEnabled, tonemapEnabled, rgbEnabled, vignetteEnabled;
  final double levelsBlack, levelsWhite, levelsIntensity;
  final int tonemapType;
  final double tonemapIntensity, tonemapBlack, tonemapWhite;
  final double filmicPivot, filmicShoulder, filmicToe;
  final bool filmicNegative;
  final Vector3 rgbBlack, rgbWhite, rgbPivot, rgbShoulder, rgbToe;
  final List<bool> rgbNegative;
  final Vector4 vignetteTint;
  final double vignetteFalloff, vignetteCenter, vignetteCorners;
}

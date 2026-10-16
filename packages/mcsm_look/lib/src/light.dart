import 'package:vector_math/vector_math.dart';

/// How GameApp.exe treats a light type when it gathers lights for an object
/// (research/2026-10-10/sp3e/REPORT-look-re.md §3.1).
enum LightKind {
  /// Type 0: folded into SH, never a slot.
  directional,

  /// Type 1: the only type that takes one of the 4 slots.
  point,

  /// Type 2: the nearest one adds to the SH DC term.
  localAmbient,

  /// Types 3, 4, 9: the object's shadow light; not lit.
  shadow,

  /// Types 7, 8: folded with weight B.
  other,

  /// Any other type (5 Gobo Shadows, 6 Gobo Color, 10…): not gathered.
  /// Types 5 and 6 are projectors drawn by their own deferred pass instead
  /// (0x682e90 → 0x682100 / 0x682760; `gobo.dart`).
  ignored,
}

/// A Telltale light agent's state (Telltale frame), from its `Light *` keys.
/// [position] and [direction] are set per frame from the scene.
class TtLight {
  TtLight({
    required this.name,
    required this.type,
    required this.groups,
    required this.color,
    required this.colorDark,
    required this.intensity,
    required this.dimmer,
    required this.colorCorrection,
    required this.diffuseIntensity,
    required this.specularIntensity,
    required this.minDistance,
    required this.maxDistance,
    required this.wrap,
    required this.on,
    required this.dynamicOnLightmap,
    required this.keyLight,
    this.toonPriority = 1,
    this.shadowBias = 0.2,
    this.spotTexture,
    this.spotOuterRadius = 0.9,
    this.spotAlpha = 1,
    this.spotAlphaMode = 1,
    GoboTextureKeys? spotTextureKeys,
  }) : spotTextureKeys = spotTextureKeys ?? GoboTextureKeys();

  final String name;
  int type;

  /// `Light Groups` Symbols (hex).
  Set<String> groups;
  Vector4 color, colorDark;
  double intensity,
      dimmer,
      colorCorrection,
      diffuseIntensity,
      specularIntensity,
      minDistance,
      maxDistance,
      wrap,
      toonPriority,
      /// Light Shadow Bias (world units along the light, S2 §1a).
      shadowBias;
  bool on, dynamicOnLightmap, keyLight;

  /// `Light Spot Texture`'s file (`x.d3dtx`), null when the handle names no
  /// file of the install (the slice's `file`; every Ep101 Gobo Color light's
  /// texture is missing, so the exe draws nothing for it).
  String? spotTexture;

  /// `Light Spot Outer Radius`: the projector's full field of view in
  /// degrees (light +0x64; 0x682760 × π/180 → the perspective's fovY).
  double spotOuterRadius;

  /// `Light Spot Alpha` (+0x68): the projected colour's alpha.
  double spotAlpha;

  /// `Light Spot Alpha Mode` (+0x70, a BlendMode): Gobo Color's blend.
  int spotAlphaMode;

  /// `Light Spot Texture Translate/Scale/Shear/Shear Origin/Rotate/Rotate
  /// Origin` (+0x74..+0x9c).
  GoboTextureKeys spotTextureKeys;

  /// World position (Telltale frame).
  Vector3 position = Vector3.zero();

  /// World rotation (Telltale frame, the exe's quaternion convention, as
  /// [direction] = exeRotate(rotation, +Z)).
  Quaternion rotation = Quaternion.identity();

  /// The light's local +Z in the world: the direction toward the light for a
  /// directional light (0x6bc750).
  Vector3 direction = Vector3(0, 0, 1);

  LightKind get kind => switch (type) {
    0 => LightKind.directional,
    1 => LightKind.point,
    2 => LightKind.localAmbient,
    3 || 4 || 9 => LightKind.shadow,
    7 || 8 => LightKind.other,
    _ => LightKind.ignored,
  };

  /// `rgb = (dark + (colour − dark)·dimmer)·intensity`, `a = colour
  /// correction` (0x6bc670).
  Vector4 get finalColor {
    final rgb =
        (colorDark.xyz + (color.xyz - colorDark.xyz) * dimmer) * intensity;
    return Vector4(rgb.x, rgb.y, rgb.z, colorCorrection);
  }

  /// The selection brightness B on the raw colour (0x6b8ee0).
  double get selectionBrightness =>
      (0.30 * color.x + 0.59 * color.y + 0.11 * color.z) * intensity * dimmer;

  /// sLightMinDistance / sLightInvDeltaDistance: `att = sat(inv·d + min)²`.
  ({double minDistance, double invDelta}) get falloff {
    if (maxDistance <= 0.01) return (minDistance: 0.0, invDelta: 0.0);
    if (maxDistance - minDistance <= 0.01) {
      return (minDistance: 256.0, invDelta: -256 / maxDistance);
    }
    final r = maxDistance - minDistance;
    return (minDistance: 1 + minDistance / r, invDelta: -1 / r);
  }

  /// sLightWrapAroundA/B: `diff = sat(N·L·a + b)`; w ≥ −0.999999 (0x6bce70).
  ({double a, double b}) get wrapAround {
    final w = wrap < -0.999999 ? -0.999999 : wrap;
    return (a: 1 / (1 + w), b: w / (1 + w));
  }

  /// sLightPosition: types 0, 3, 9 sit at `direction × 1000` (0x6bcee0).
  Vector3 get bufferPosition => switch (type) {
    0 || 3 || 9 => direction * 1000,
    _ => position.clone(),
  };

  @override
  String toString() => 'TtLight($name, type $type)';
}

/// A projector light's texture-matrix keys (module_light.prop defaults).
class GoboTextureKeys {
  GoboTextureKeys({
    Vector2? translate,
    Vector2? scale,
    Vector2? shear,
    Vector2? shearOrigin,
    this.rotate = 0,
    Vector2? rotateOrigin,
  }) : translate = translate ?? Vector2.zero(),
       scale = scale ?? Vector2(1, 1),
       shear = shear ?? Vector2.zero(),
       shearOrigin = shearOrigin ?? Vector2(1, 1),
       rotateOrigin = rotateOrigin ?? Vector2(1, 1);

  final Vector2 translate, scale, shear, shearOrigin, rotateOrigin;

  /// Degrees.
  final double rotate;
}

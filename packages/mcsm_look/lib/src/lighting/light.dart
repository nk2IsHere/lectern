import 'package:vector_math/vector_math.dart';

/// How GameApp.exe treats a light type when it gathers lights for an object
/// (formats/telltale/visual/shading.md "Light selection per object and
/// light group").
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
  /// (`gobo.dart`; formats/telltale/visual/shadows.md "Dispatch").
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
    this.shadowMaxDistance = 100,
    this.shadowCascades = 1,
    this.lamp = false,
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
      /// Light Shadow Bias (world units along the light).
      shadowBias,
      /// Light Shadow Max Distance (+0xf0): how far from the camera a type-9
      /// light's cascades reach (formats/telltale/visual/shadows.md
      /// "Splits").
      shadowMaxDistance;

  /// Light Shadow Cascades (+0xf8, its setter clamps to 1..10): a type-9
  /// light's cascade count.
  int shadowCascades;
  bool on, dynamicOnLightmap, keyLight;

  /// Whether a look with lamps of its own has one in the place of this light,
  /// such as for the flash of a blast. The key is a mod's. No light of the game
  /// has it.
  bool lamp;

  /// `Light Spot Texture`'s file (`x.d3dtx`), null when the handle names no
  /// file of the install (the slice's `file`; every Ep101 Gobo Color light's
  /// texture is missing, so the exe draws nothing for it).
  String? spotTexture;

  /// `Light Spot Outer Radius`: the projector's full field of view in
  /// degrees (light +0x64; × π/180 is the perspective's fovY).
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
  /// directional light (formats/telltale/visual/shading.md "Light frames").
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
  /// correction` (formats/telltale/visual/shading.md "Light frames").
  Vector4 get finalColor {
    final c = color, d = colorDark;
    final k = _finalKey;
    if (_same(k[0], c.x) &&
        _same(k[1], c.y) &&
        _same(k[2], c.z) &&
        _same(k[3], d.x) &&
        _same(k[4], d.y) &&
        _same(k[5], d.z) &&
        _same(k[6], dimmer) &&
        _same(k[7], intensity) &&
        _same(k[8], colorCorrection)) {
      return _final!;
    }
    final rgb = (d.xyz + (c.xyz - d.xyz) * dimmer) * intensity;
    k
      ..[0] = c.x
      ..[1] = c.y
      ..[2] = c.z
      ..[3] = d.x
      ..[4] = d.y
      ..[5] = d.z
      ..[6] = dimmer
      ..[7] = intensity
      ..[8] = colorCorrection;
    return _final = Vector4(rgb.x, rgb.y, rgb.z, colorCorrection);
  }

  /// [finalColor]'s inputs when it was last computed (NaN: never, and a
  /// NaN input never matches) and its value: callers only read it.
  final _finalKey = List<double>.filled(9, double.nan);
  Vector4? _final;

  /// The same double, a zero's sign included.
  static bool _same(double a, double b) =>
      a == b && (a != 0 || a.isNegative == b.isNegative);

  /// The selection brightness B on the raw colour (formats/telltale/visual/
  /// shading.md "Light selection per object and light group").
  double get selectionBrightness =>
      (0.30 * color.x + 0.59 * color.y + 0.11 * color.z) * intensity * dimmer;

  /// sLightMinDistance / sLightInvDeltaDistance: `att = sat(inv·d + min)²`.
  ({double minDistance, double invDelta}) get falloff =>
      (minDistance: falloffMin, invDelta: falloffInvDelta);

  /// sLightMinDistance of [falloff].
  double get falloffMin {
    if (maxDistance <= 0.01) return 0.0;
    if (maxDistance - minDistance <= 0.01) return 256.0;
    return 1 + minDistance / (maxDistance - minDistance);
  }

  /// sLightInvDeltaDistance of [falloff].
  double get falloffInvDelta {
    if (maxDistance <= 0.01) return 0.0;
    if (maxDistance - minDistance <= 0.01) return -256 / maxDistance;
    return -1 / (maxDistance - minDistance);
  }

  /// sLightWrapAroundA/B: `diff = sat(N·L·a + b)`; w ≥ −0.999999
  /// (formats/telltale/visual/shading.md "Light Wrap Around is clamped").
  ({double a, double b}) get wrapAround => (a: wrapA, b: wrapB);

  /// sLightWrapAroundA of [wrapAround].
  double get wrapA => 1 / (1 + (wrap < -0.999999 ? -0.999999 : wrap));

  /// sLightWrapAroundB of [wrapAround].
  double get wrapB {
    final w = wrap < -0.999999 ? -0.999999 : wrap;
    return w / (1 + w);
  }

  /// sLightPosition: types 0, 3, 9 sit at `direction × 1000`
  /// (formats/telltale/visual/shading.md "Light frames").
  Vector3 get bufferPosition => bufferPositionInto(Vector3.zero());

  /// Writes [bufferPosition] into [out] and returns [out].
  Vector3 bufferPositionInto(Vector3 out) => switch (type) {
    0 || 3 || 9 =>
      out
        ..setFrom(direction)
        ..scale(1000),
    _ => out..setFrom(position),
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

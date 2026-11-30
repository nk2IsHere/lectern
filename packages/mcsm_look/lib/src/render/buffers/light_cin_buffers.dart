import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';

/// One light of a cinematic rig (`module_cin_light.prop`'s `CinLight - …`
/// keys) with its world rotation.
class CinLight {
  CinLight(this.keys, List<double> rotation) : _rotation = (() => rotation);

  /// A light whose rotation is read when first asked for: placing a light
  /// agent costs, and a rig out of view never asks.
  CinLight.placed(this.keys, this._rotation);
  final KeyValue keys;
  final List<double> Function() _rotation;

  /// The light agent's world rotation (x, y, z, w), read when first asked
  /// for since [reread].
  List<double> get rotation => _read ??= _rotation();
  List<double>? _read;

  /// Forgets the rotation read: a rig kept from frame to frame reads its
  /// lights' rotations again each frame.
  void reread() => _read = null;

  double _f(String k, double d) => ucrt.r32(keyFloat(keys, 'CinLight - $k', d));
}

/// A character's cinematic light rig (`Render CinLight Rig` names the rig
/// agent, `module_cin_lightRig.prop`): its key, rim and fill lights and the
/// rig's own keys. (formats/s2/lighting.md "Cinematic light rigs")
class CinRig {
  CinRig(
    this.keys,
    this.key,
    this.fill,
    this.rim, {
    this.stamp,
    this.name,
    double? envIntensity,
  }) : _envIntensity = envIntensity;
  final KeyValue keys;

  /// The rig agent's name, when known.
  final String? name;
  final CinLight? key, fill, rim;

  /// What the rig's and its lights' keys are as of (their property sets
  /// and versions), equal from frame to frame while none of them changes;
  /// null when that can't be told.
  final List<Object?>? stamp;

  double _f(String k, double d) => ucrt.r32(keyFloat(keys, 'CinRig - $k', d));

  /// The intensity of the environment's light the rig keeps
  /// (`CinRig - Intensity EnvLight`), read once (every draw of the rig's
  /// members asks for it).
  late final double envIntensity = _envIntensity ?? _f('Intensity EnvLight', 0);
  final double? _envIntensity;
}

/// BufferLightCin (parameter 7) for [rig] (formats/s2/lighting.md
/// "BufferLightCin"): per slot (key, rim, fill) the colour^2.2 times the
/// light's Intensity × Dimmer and the rig's `Intensity CinLight`, the
/// diffuse and specular intensities, the wrap as (a, a · Wrap) with a =
/// 1/(Wrap + 1), the shadow intensity, the direction (minus the light's
/// local +Z in world space) and how much ambient occlusion darkens it
/// (none for the key light, all for the others at HBAO participation 0);
/// then the shadow fade over `Shadow Max Distance` f (inverse 1/(f − 0.7f),
/// minimum −0.7f/(f − 0.7f)), the environment's share and the Enlighten
/// intensity and saturation. [worldToShadow] is the rig shadow camera's
/// three rows (zero until its pass is built). [ORACLE2 ep201 Treasure Room
/// Intro, first choice]
Uint8List lightCinBuffer(
  Map<String, BufferMember> members,
  CinRig rig, {
  List<double> worldToShadow = const [],
}) => lightCinWithRows(members, lightCinBase(members, rig), worldToShadow);

/// [base] (lightCinBase) with the rig shadow camera's rows
/// [worldToShadow]: [base] itself when there are none yet, else a copy.
Uint8List lightCinWithRows(
  Map<String, BufferMember> members,
  Uint8List base,
  List<double> worldToShadow,
) {
  if (worldToShadow.length < 12) return base;
  final b = ConstantBlock(members)..bytes.setAll(0, base);
  for (var i = 0; i < 3; i++) {
    b.set(
      'sLightCinWorldToShadow',
      worldToShadow.sublist(i * 4, i * 4 + 4),
      element: i,
    );
  }
  return b.bytes;
}

/// [lightCinBuffer] without the shadow rows: what the rig's keys and
/// its lights' keys and rotations give.
Uint8List lightCinBase(Map<String, BufferMember> members, CinRig rig) {
  final b = ConstantBlock(members);
  final gamma = ucrt.r32(2.2);
  final cinIntensity = rig._f('Intensity CinLight', 1);
  for (final (slot, light) in [rig.key, rig.rim, rig.fill].indexed) {
    if (light == null) continue;
    final c = keyVector(light.keys, 'CinLight - Color', const [1, 1, 1, 1]);
    final lit = ucrt.r32(
      ucrt.r32(light._f('Intensity', 1) * light._f('Dimmer', 1)) * cinIntensity,
    );
    b.set('sLightCinColor$slot', [
      for (var i = 0; i < 3; i++)
        ucrt.r32(ucrt.powf(ucrt.r32(c[i]), gamma) * lit),
    ]);
    b.put('sLightCinDiffuseIntensity$slot', light._f('Intensity Diffuse', 1));
    b.put('sLightCinSpecularIntensity$slot', light._f('Intensity Specular', 1));
    final w = light._f('Wrap', 0);
    final a = ucrt.r32(1 / ucrt.r32(w + 1));
    b.set('sLightCinWrap$slot', [a, ucrt.r32(a * w)]);
    b.put('sLightCinShadowIntensity$slot', light._f('Shadow Intensity', 0));
    // Normalised as an EnvLight's direction (lighting.md "The light
    // block").
    final z = lightDirection(
      quatRotate(
        [for (final x in light.rotation) ucrt.r32(x)],
        const [0, 0, 1],
      ),
    );
    b.set('sLightCinDirection$slot', [for (final x in z) ucrt.r32(-x)]);
    final hbao = keyEnum(light.keys, 'CinLight - HBAO Participation Type', 0);
    b.put(
      'sLightCinAmbientOcclusion$slot',
      hbao == 1 ? 1 : (hbao == 2 || slot == 0 ? 0 : 1),
    );
  }
  final far = rig._f('Shadow Max Distance', 0);
  if (far > 0) {
    final near = ucrt.r32(far * ucrt.r32(0.7));
    final inv = ucrt.r32(1 / ucrt.r32(far - near));
    b.put('sLightCinShadowInvDeltaDistance', inv);
    b.put('sLightCinShadowMinDistance', ucrt.r32(-ucrt.r32(inv * near)));
  }
  b.put('sLightCinLightEnvIntensity', rig.envIntensity);
  b.put('sLightCinEnlightenIntensity', rig._f('Enlighten Intensity', 1));
  b.put('sLightCinEnlightenSaturation', rig._f('Enlighten Saturation', 1));
  return b.bytes;
}

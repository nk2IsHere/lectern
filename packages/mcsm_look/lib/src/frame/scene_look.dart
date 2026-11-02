import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import '../post/depth_of_field.dart';
import '../post/post_keys.dart';
import 'key_values.dart';

/// An agent's effective property value: the runtime's overlay (chore output,
/// driver writes), then the slice (scene keys, then the prop chain).
typedef ValueOf = Object? Function(String agent, String key);

/// The agent's render scale (0x674320, sp3e3 Q1): `Render Axis Scale` ×
/// `Render Global Scale`, each 1 when unset. It scales the agent's meshes
/// about its origin: world = T + R·(scale ⊙ c).
Vector3 renderScale(ValueOf v, String agent) {
  final axis = switch (v(agent, 'Render Axis Scale')) {
    final Vector3 s => s.clone(),
    [final num x, final num y, final num z, ...] => Vector3(
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ),
    {'x': final num x, 'y': final num y, 'z': final num z} => Vector3(
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ),
    _ => Vector3(1, 1, 1),
  };
  return axis * keyNum(v(agent, 'Render Global Scale'), 1);
}

/// Whether a Symbol-valued key's [value] (a name, or Symbol hex when the
/// slice has no name for it) names [agent].
bool namesAgent(String value, String agent) =>
    value.toLowerCase() == agent.toLowerCase() || value == symbolOf(agent);

/// Whether a skeleton node named [nodeName] is the agent's `Render LightEnv
/// Node` [lightEnvNode]. The exe looks the Symbol up among the agent's
/// SkeletonInstance joints (0x690710 compares joint +0x70 with the key's
/// Symbol): slice joints are named by their Symbol when the converter has
/// no string for it (`65d5ebe568bb61ab` for `head`), so both forms match.
bool isLightEnvNode(String nodeName, String lightEnvNode) {
  final n = lowerName(nodeName), want = lowerName(lightEnvNode);
  return n == want || n == symbolOf(want);
}

/// The scene agent's look keys (REPORT-look-re §2.2, §3.3, §4).
class SceneLook {
  SceneLook._({
    required this.fogEnabled,
    required this.fogNear,
    required this.fogFar,
    required this.fogColor,
    required this.ambient,
    required this.shadowColor,
    required this.lightEnvEnabled,
    required this.lightEnvIntensity,
    required this.lightEnvSaturation,
    required this.lightEnvTint,
    required this.probeFile,
    required this.afterEffectsEnabled,
    this.fxAntiAliasing = false,
    required this.bloomThreshold,
    required this.bloomIntensity,
    required this.fxColorEnabled,
    required this.fxColorTint,
    required this.fxColorOpacity,
    required this.post,
    required this.dof,
    required this.dofVignetteMax,
  });

  /// [scene]: the scene agent of that scene (an episode slice has one per
  /// 3D scene); default the slice's first.
  static SceneLook read(SliceIndex slice, ValueOf v, {String? scene}) {
    final name =
        scene ?? slice.agents.firstWhere((a) => a.kind == 'scene').name;
    Object? k(String key) => v(name, key);
    final probe = k('LightEnv Probe Data');
    return SceneLook._(
      fogEnabled: keyBool(k('Fog Enabled'), false),
      fogNear: keyNum(k('Fog Near Plane'), 0),
      fogFar: keyNum(k('Fog Far Plane'), 0),
      fogColor: keyColor(k('Fog Color'), Vector4(0, 0, 0, 0)),
      ambient: keyColor(k('Ambient Color'), Vector4(0, 0, 0, 1)).xyz,
      shadowColor: keyColor(k('Shadow Color'), Vector4(0, 0, 0, 1)).xyz,
      lightEnvEnabled: keyBool(k('LightEnv Enabled'), false),
      lightEnvIntensity: keyNum(k('LightEnv Intensity'), 1),
      lightEnvSaturation: keyNum(k('LightEnv Saturation'), 1),
      lightEnvTint: keyColor(k('LightEnv Tint'), Vector4(1, 1, 1, 1)).xyz,
      probeFile: probe is Map ? probe['file'] as String? : null,
      afterEffectsEnabled: keyBool(k('After Effects Enabled'), false),
      fxAntiAliasing: keyBool(k('FX anti-aliasing'), false),
      bloomThreshold: keyNum(k('FX Bloom Threshold'), 1),
      bloomIntensity: keyNum(k('FX Bloom Intensity'), 0),
      fxColorEnabled: keyBool(k('FX Color Enabled'), false),
      fxColorTint: keyColor(k('FX Color Tint'), Vector4(1, 0, 0, 1)),
      fxColorOpacity: keyNum(k('FX Color Opacity'), 0.5),
      post: PostKeys.read(k),
      dof: DofKeys.scene(v, name),
      dofVignetteMax: keyNum(k('FX DOF Vignette Max'), 1),
    );
  }

  final bool fogEnabled, lightEnvEnabled;
  final double fogNear, fogFar, lightEnvIntensity, lightEnvSaturation;
  final Vector4 fogColor;
  final Vector3 ambient, shadowColor, lightEnvTint;
  final String? probeFile;

  /// The post chain's gate (glow included, REPORT-glow §3.1) and the
  /// GlowPrepare bloom term's keys (§3.4).
  final bool afterEffectsEnabled;

  /// The scene key `FX anti-aliasing` (+0x17c, setter 0x4935d0): a scene
  /// without After Effects still takes the frame's anti-aliasing
  /// ([sceneTakesAntiAliasing]); the prefs key of the same name picks which.
  final bool fxAntiAliasing;
  final double bloomThreshold, bloomIntensity;

  /// FX Color (scene +0x17d, +0x180, +0x190; setters 0x4961c0, 0x496210,
  /// 0x4962b0; module_scene.prop defaults false, (1, 0, 0, 1), 0.5): the
  /// colour plane the meshes' VAR_COLOR_CORRECTION pulls toward
  /// ([colorPlane]).
  final bool fxColorEnabled;
  final Vector4 fxColorTint;
  final double fxColorOpacity;

  /// The FX_PostColor keys (levels, tonemap, RGB tonemap, vignette).
  final PostKeys post;

  /// The scene's `FX DOF *` keys (used when the render camera has DOF off)
  /// and `FX DOF Vignette Max` (always the scene's, 0x659e74).
  final DofKeys dof;
  final double dofVignetteMax;
}

/// The active camera's FX Color keys (module_camera.prop: false, (1, 0, 0,
/// 1), 0.5). A camera becoming the scene's camera pushes them into the
/// scene's override slot (+0x194 enabled, +0x198 tint, +0x1a8 opacity) [EXE
/// 0x5f3990 → 0x496310 / 0x496360 / 0x496400].
class CameraFxColor {
  const CameraFxColor(this.enabled, this.tint, this.opacity);

  static CameraFxColor read(ValueOf v, String camera) => CameraFxColor(
    keyBool(v(camera, 'FX Color Enabled'), false),
    keyColor(v(camera, 'FX Color Tint'), Vector4(1, 0, 0, 1)),
    keyNum(v(camera, 'FX Color Opacity'), 0.5),
  );

  final bool enabled;
  final Vector4 tint;
  final double opacity;
}

/// sColorPlaneColor (BufferScene[0], 0x97ece0 from the render view's +0x30):
/// (tint.rgb, opacity) while FX Color is on, else 0. On = the scene's FX
/// Color Enabled or the camera override's (0x493be0); the override, when on,
/// supplies tint and opacity (0x493c00, 0x493c20). The render view copies it
/// at 0x65ab82–0x65abba ("Gamma Correct" off: no conversion, 0x65ac98).
Vector4 colorPlane(SceneLook scene, {CameraFxColor? camera}) {
  final over = camera != null && camera.enabled;
  if (!over && !scene.fxColorEnabled) return Vector4.zero();
  final t = over ? camera.tint : scene.fxColorTint;
  return Vector4(t.x, t.y, t.z, over ? camera.opacity : scene.fxColorOpacity);
}

/// FX Color on one colour (ps 22/30/918, mesh effect, VAR_COLOR_CORRECTION):
/// `c + (1 − w)·plane.a·(lum(c)·plane.rgb − c)`, lum = (0.3, 0.59, 0.11),
/// after fog and before exposure. [w] is the light term's alpha: the slot
/// lights' and folded lights' `Light Color Correction` plus the agent's
/// `Render Color Correction`; it isn't clamped (w > 1 pushes away from the
/// tint).
Vector3 colorCorrect(Vector3 c, double w, Vector4 plane) {
  final k = (1 - w) * plane.w;
  final l = 0.3 * c.x + 0.59 * c.y + 0.11 * c.z;
  return Vector3(
    c.x + k * (l * plane.x - c.x),
    c.y + k * (l * plane.y - c.y),
    c.z + k * (l * plane.z - c.z),
  );
}

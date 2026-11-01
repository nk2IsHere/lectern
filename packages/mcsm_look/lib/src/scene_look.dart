import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import 'depth_of_field.dart';
import 'light.dart';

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
  return axis * _num(v(agent, 'Render Global Scale'), 1);
}

/// The smallest `Light Wrap Around` a light keeps (float32 at 0xc46010).
const double _minWrap = -0.9999989867210388;

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
bool _bool(Object? v, bool fallback) => v is bool ? v : fallback;
Vector4 _color(Object? v, Vector4 fallback) => v is List && v.length >= 3
    ? Vector4(
        (v[0] as num).toDouble(),
        (v[1] as num).toDouble(),
        (v[2] as num).toDouble(),
        v.length > 3 ? (v[3] as num).toDouble() : 1,
      )
    : fallback;
Vector2 _vec2(Object? v, Vector2 fallback) => v is List && v.length >= 2
    ? Vector2((v[0] as num).toDouble(), (v[1] as num).toDouble())
    : fallback;
String? _sym(Object? v) => switch (v) {
  {r'$sym': final String s} => s,
  final String s => s,
  _ => null,
};
String? _group(Object? v) => switch (_sym(v)) {
  final String s when s.isNotEmpty && s != '0000000000000000' => s,
  _ => null,
};
String? _symName(Object? v) => switch (v) {
  {'name': final String n} => n,
  {r'$sym': final String h} => h,
  final String s => s,
  _ => null,
};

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
      fogEnabled: _bool(k('Fog Enabled'), false),
      fogNear: _num(k('Fog Near Plane'), 0),
      fogFar: _num(k('Fog Far Plane'), 0),
      fogColor: _color(k('Fog Color'), Vector4(0, 0, 0, 0)),
      ambient: _color(k('Ambient Color'), Vector4(0, 0, 0, 1)).xyz,
      shadowColor: _color(k('Shadow Color'), Vector4(0, 0, 0, 1)).xyz,
      lightEnvEnabled: _bool(k('LightEnv Enabled'), false),
      lightEnvIntensity: _num(k('LightEnv Intensity'), 1),
      lightEnvSaturation: _num(k('LightEnv Saturation'), 1),
      lightEnvTint: _color(k('LightEnv Tint'), Vector4(1, 1, 1, 1)).xyz,
      probeFile: probe is Map ? probe['file'] as String? : null,
      afterEffectsEnabled: _bool(k('After Effects Enabled'), false),
      fxAntiAliasing: _bool(k('FX anti-aliasing'), false),
      bloomThreshold: _num(k('FX Bloom Threshold'), 1),
      bloomIntensity: _num(k('FX Bloom Intensity'), 0),
      fxColorEnabled: _bool(k('FX Color Enabled'), false),
      fxColorTint: _color(k('FX Color Tint'), Vector4(1, 0, 0, 1)),
      fxColorOpacity: _num(k('FX Color Opacity'), 0.5),
      post: PostKeys.read(k),
      dof: DofKeys.scene(v, name),
      dofVignetteMax: _num(k('FX DOF Vignette Max'), 1),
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
    _bool(v(camera, 'FX Color Enabled'), false),
    _color(v(camera, 'FX Color Tint'), Vector4(1, 0, 0, 1)),
    _num(v(camera, 'FX Color Opacity'), 0.5),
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

Vector3 _v3(Object? v, Vector3 fallback) => v is List && v.length >= 3
    ? Vector3(
        (v[0] as num).toDouble(),
        (v[1] as num).toDouble(),
        (v[2] as num).toDouble(),
      )
    : fallback;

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
    final signs = _v3(k('FX Tonemap RGB Signs'), Vector3(1, -1, 1));
    final white = _num(k('FX Tonemap White Point'), 1);
    return PostKeys(
      levelsEnabled: _bool(k('FX Levels Enabled'), false),
      levelsBlack: _num(k('FX Levels Black Point'), 0),
      levelsWhite: _num(k('FX Levels White Point'), 1),
      levelsIntensity: _num(k('FX Levels Intensity'), 1),
      tonemapEnabled: _bool(k('FX Tonemap Enabled'), false),
      tonemapType: type,
      tonemapIntensity: math.max(_num(k('FX Tonemap Intensity'), 0), 0),
      tonemapBlack: math.max(_num(k('FX Tonemap Black Point'), 0), 0),
      tonemapWhite: white - 1e-6 >= 0 ? white : 1e-6,
      filmicPivot: _num(k('FX Tonemap Filmic Pivot'), 0.1),
      filmicShoulder: _num(k('FX Tonemap Filmic Shoulder Intensity'), 0),
      filmicToe: _num(k('FX Tonemap Filmic Toe Intensity'), 1),
      filmicNegative: _num(k('FX Tonemap Filmic Sign'), 1) < 0,
      rgbEnabled: _bool(k('FX Tonemap RGB Enabled'), false),
      rgbBlack: _v3(k('FX Tonemap RGB Black Points'), Vector3.zero()),
      rgbWhite: _v3(k('FX Tonemap RGB White Points'), Vector3.all(1)),
      rgbPivot: _v3(k('FX Tonemap RGB Pivots'), Vector3.all(0.1)),
      rgbShoulder: _v3(
        k('FX Tonemap RGB Shoulder Intensities'),
        Vector3.zero(),
      ),
      rgbToe: _v3(k('FX Tonemap RGB Toe Intensities'), Vector3.all(1)),
      rgbNegative: [signs.x < 0, signs.y < 0, signs.z < 0],
      vignetteEnabled: _bool(k('FX Vignette Tint Enabled'), false),
      vignetteTint: _color(k('FX Vignette Tint'), Vector4(0, 0, 0, 1)),
      vignetteFalloff: _num(k('FX Vignette Falloff'), 1),
      vignetteCenter: _num(k('FX Vignette Center'), 0),
      vignetteCorners: _num(k('FX Vignette Corners'), 1),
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

/// A render object's look keys (REPORT-look-re §2.2 fog override, §2.3
/// material constants, §3.4 groups, §4 LightEnv). Defaults are
/// `module_renderable.prop`'s.
class AgentLook {
  AgentLook._(this.agent, this.lightingGroups, ValueOf v)
    : _v = v,
      fogOverride = _bool(v(agent, 'Fog Override settings'), false),
      fogMeshEnabled = _bool(v(agent, 'Fog Mesh Enabled'), false),
      fogMeshNear = _num(v(agent, 'Fog Mesh Near Plane'), 1),
      fogMeshFar = _num(v(agent, 'Fog Mesh Far Plane'), 20),
      fogMeshColor = _color(v(agent, 'Fog Mesh Color'), Vector4(1, 1, 1, 1)),
      lightEnv = _bool(v(agent, 'Render LightEnv Enable'), false),
      visible = _bool(v(agent, 'Runtime: Visible'), true),
      lightEnvIntensity = _num(v(agent, 'Render LightEnv Intensity'), 1),
      lightEnvNode = _symName(v(agent, 'Render LightEnv Node')) ?? 'head',
      diffuseColor = _color(
        v(agent, 'Render Diffuse Color'),
        Vector4(1, 1, 1, 1),
      ),
      emissionColor = _color(
        v(agent, 'Render Emission Color'),
        Vector4(0, 0, 0, 0),
      ),
      constantAlpha = _num(v(agent, 'Render Constant Alpha'), -1),
      constantAlphaMultiply = _num(
        v(agent, 'Render Constant Alpha Multiply'),
        1,
      ),
      alphaRef = _num(v(agent, 'Render Sorted Alpha Ref'), 0.5),
      receiveShadowIntensity = _num(v(agent, 'Receive Shadow Intensity'), 1),
      specularColor = _color(
        v(agent, 'Render Specular Color'),
        Vector4(1, 1, 1, 1),
      ),
      specularIntensity = _num(v(agent, 'Render Specular Intensity'), 1),
      castShadow = _bool(v(agent, 'Cast Shadow'), false),
      receiveShadows = _bool(v(agent, 'Receive Shadows'), true),
      receiveShadowsDecal = _bool(v(agent, 'Receive Shadows Decal'), false),
      receiveShadowsDoublesided = _bool(
        v(agent, 'Receive Shadows Doublesided'),
        false,
      ),
      castGroup = _group(v(agent, 'Render Shadow Cast Group')),
      receiveGroup = _group(v(agent, 'Render Shadow Receive Group')),
      toonOutline = _bool(v(agent, 'Render Toon Outline'), true),
      overrideToonOutlineColor = _bool(
        v(agent, 'Override Toon Outline Color'),
        false,
      ),
      toonOutlineColor = _color(
        v(agent, 'Toon Outline Color'),
        Vector4(0, 0, 0, 1),
      ),
      renderColorWrite = _bool(v(agent, 'Render Color Write'), true),
      renderDepthWrite = _bool(v(agent, 'Render Depth Write'), true),
      renderDepthWriteAlpha = _bool(
        v(agent, 'Render Depth Write Alpha'),
        false,
      ),
      render3DAlpha = _bool(v(agent, 'Render 3D Alpha'), false),
      renderForceAsAlpha = _bool(v(agent, 'Render Force As Alpha'), false),
      renderLayer = _num(v(agent, 'Render Layer'), 0).toInt(),
      renderDepthTest = _bool(v(agent, 'Render Depth Test'), true),
      renderFxColorEnabled = _bool(v(agent, 'Render FX Color Enabled'), true),
      renderColorCorrection = _num(v(agent, 'Render Color Correction'), 0);

  static AgentLook read(String agent, ValueOf v) {
    final groups = <String, String>{};
    final map = v(agent, 'Render Lighting Groups');
    if (map case {r'$map': final List entries}) {
      for (final e in entries.cast<List>()) {
        final k = _sym(e[0]), g = _sym(e[1]);
        if (k != null && g != null) groups[k] = g;
      }
    }
    return AgentLook._(agent, groups, v);
  }

  final String agent;
  final ValueOf _v;
  final _uv = <String, Vector4>{};
  final _uvMatrix = <String, TextureMatrix>{};

  /// [renderScale] on this look's keys (Render Axis Scale × Render Global
  /// Scale), read once per look (perf: the shadow pass asked for every
  /// caster every frame). Not to be changed in place.
  late final Vector3 renderScaleValue = renderScale(_v, agent);

  /// Forgets the [textureTransform]s of [stems] read so far (their keys
  /// moved; nothing else this look read did: LookFrame.refresh).
  void dropTextureTransforms(Iterable<String> stems) {
    for (final stem in stems) {
      _uv.remove(stem);
      _uvMatrix.remove(stem);
      _uvEpochs[stem] = ++_uvCounter;
    }
  }

  final _uvEpochs = <String, int>{};
  int _uvCounter = 0;

  /// Bumped for [texture]'s stem by [dropTextureTransforms]: a reader that
  /// kept its [textureTransform] reads it again.
  int textureTransformEpochOf(String? texture) =>
      texture == null || _uvEpochs.isEmpty ? 0 : _uvEpochs[_stem(texture)] ?? 0;

  /// Whether [key] is one [textureTransform] or [textureMatrix] reads
  /// (`<stem> - Move U/V`, `- Scale U/V`, `- Scale Origin U/V`, `- Shear
  /// U/V`, `- Shear Origin U/V`, `- Rotate`, `- Rotate Origin U/V`) and
  /// nothing else of the look does.
  static bool isTextureTransformKey(String key) =>
      textureTransformStem(key) != null;

  /// The texture stem a [textureTransform] key is for, or null for another
  /// key.
  static String? textureTransformStem(String key) =>
      _uvStem.putIfAbsent(key, () {
        for (final s in _uvSuffixes) {
          if (key.endsWith(s)) return key.substring(0, key.length - s.length);
        }
        return null;
      });
  static final _uvStem = <String, String?>{};
  static const _uvSuffixes = [
    ' - Move U',
    ' - Move V',
    ' - Scale U',
    ' - Scale V',
    ' - Scale Origin U',
    ' - Scale Origin V',
    ' - Shear Origin U',
    ' - Shear Origin V',
    ' - Shear U',
    ' - Shear V',
    ' - Rotate Origin U',
    ' - Rotate Origin V',
    ' - Rotate',
  ];

  /// A texture's animated UV keys on this agent as (Scale U, Scale V, Move U
  /// + Scale Origin U·(1 − Scale U), Move V + Scale Origin V·(1 − Scale V)):
  /// the exe registers `<texture> - Move U/V` (default 0), `- Scale U/V`
  /// (default 1) and `- Scale Origin U/V` (default 0) per texture instance
  /// [EXE 0x697a60; callbacks 0x69e4e0..0x69e5d0 store +0x6c..+0x80], and the
  /// draw builder's texture matrix (0x6a2e1b → 0x67c620) is T(−origin) ·
  /// Scale · T(origin) · Shear · Rotate, then + Move: uv' = (uv − o)·s + o +
  /// m. Chores key them (fx_blockBreak's crack steps `fx_mcBlockBreak - Move
  /// V` down its atlas; ui_peek_arrow's idle scales about the middle). When
  /// a Shear or Rotate key is set the whole [textureMatrix] applies: this is
  /// then (1, 1, its translation) and [textureRotation] its 2×2 (Ep107/108
  /// PAMA's `obj_screenBadlandsTown_transition` flips the screen with
  /// `- Rotate` 0/180; Ep101's burning-tree fire shears).
  Vector4 textureTransform(String? texture) {
    if (texture == null) return Vector4(1, 1, 0, 0);
    final stem = _stem(texture);
    return _uv.putIfAbsent(stem, () {
      if (_hasRotateOrShear(stem)) {
        final m = textureMatrix(texture);
        return Vector4(1, 1, m.t.x, m.t.y);
      }
      final su = _num(_v(agent, _k(stem, ' - Scale U')), 1);
      final sv = _num(_v(agent, _k(stem, ' - Scale V')), 1);
      final ou = _num(_v(agent, _k(stem, ' - Scale Origin U')), 0);
      final ov = _num(_v(agent, _k(stem, ' - Scale Origin V')), 0);
      return Vector4(
        su,
        sv,
        _num(_v(agent, _k(stem, ' - Move U')), 0) + ou * (1 - su),
        _num(_v(agent, _k(stem, ' - Move V')), 0) + ov * (1 - sv),
      );
    }).clone();
  }

  /// The diffuse 2×2 that goes with [textureTransform] (`uv_rot`: u' = u·x
  /// + v·z, v' = u·y + v·w, before it): [textureMatrix]'s when a Shear or
  /// Rotate key is set, else the identity (the draw builder hands the
  /// diffuse instance's whole matrix to sTextureMatrix0, 0x6a2deb–0x6a2e9c →
  /// 0x67c620).
  Vector4 textureRotation(String? texture) {
    if (texture == null) return Vector4(1, 0, 0, 1);
    final stem = _stem(texture);
    if (!_hasRotateOrShear(stem)) return Vector4(1, 0, 0, 1);
    return textureMatrix(texture).m.clone();
  }

  bool _hasRotateOrShear(String stem) =>
      _num(_v(agent, _k(stem, ' - Rotate')), 0) != 0 ||
      _num(_v(agent, _k(stem, ' - Shear U')), 0) != 0 ||
      _num(_v(agent, _k(stem, ' - Shear V')), 0) != 0;

  /// A texture instance's whole texture matrix on this agent, as the draw
  /// builder hands it to the shader (sTextureMatrix0/2: `uv' = (u·m.x +
  /// v·m.z + t.x, u·m.y + v·m.w + t.y)`). The texture-matrix builder
  /// 0x67c620 multiplies, in D3D row-vector order, T(−scale origin) · Scale ·
  /// T(scale origin) · Shear (u += Shear U·(v − Shear Origin V), v += Shear
  /// V·(u − Shear Origin U)) · T(−rotate origin) · R(Rotate) · T(rotate
  /// origin), then adds Move to the translation row. Rotate is in degrees
  /// (× 0.01745329 at 0xc33c6c, halved for a quaternion about +z, 0x672060):
  /// u' = u·cos − v·sin, v' = u·sin + v·cos. Defaults: Scale 1, the rest 0
  /// (registration 0x697b0c–0x697eac). The texture's own uvOffset/uvScale
  /// (every S1 texture: 0 and 1) are not applied. The enchanted items'
  /// glint (`fx_enchantedWarp_detail - Rotate` 60, `- Move V` 0 → 1 over
  /// 3 s) is the user of rotation.
  TextureMatrix textureMatrix(String? texture) {
    if (texture == null) return TextureMatrix.identity;
    final stem = _stem(texture);
    return _uvMatrix[stem] ??= () {
      double k(String suffix, double d) => _num(_v(agent, _k(stem, suffix)), d);
      final su = k(' - Scale U', 1), sv = k(' - Scale V', 1);
      final sou = k(' - Scale Origin U', 0), sov = k(' - Scale Origin V', 0);
      final shu = k(' - Shear U', 0), shv = k(' - Shear V', 0);
      final shou = k(' - Shear Origin U', 0), shov = k(' - Shear Origin V', 0);
      final rot = k(' - Rotate', 0) * 0.01745329238474369;
      final rou = k(' - Rotate Origin U', 0), rov = k(' - Rotate Origin V', 0);
      // u' = a·u + c·v + e, v' = b·u + d·v + f, applied in the row-vector
      // product's order (leftmost first).
      // Scale about its origin.
      var a = su, b = 0.0, c = 0.0, d = sv;
      var e = sou - sou * su, f = sov - sov * sv;
      // Shear: u += shu·(v − shov), v += shv·(u − shou).
      (a, b, c, d, e, f) = (
        a + shu * b,
        b + shv * a,
        c + shu * d,
        d + shv * c,
        e + shu * (f - shov),
        f + shv * (e - shou),
      );
      // Rotate about its origin.
      final cs = libm.cos(rot), sn = libm.sin(rot);
      (a, b, c, d, e, f) = (
        a * cs - b * sn,
        a * sn + b * cs,
        c * cs - d * sn,
        c * sn + d * cs,
        (e - rou) * cs - (f - rov) * sn + rou,
        (e - rou) * sn + (f - rov) * cs + rov,
      );
      return TextureMatrix(
        Vector4(a, b, c, d),
        Vector2(e + k(' - Move U', 0), f + k(' - Move V', 0)),
      );
    }();
  }

  final _visible = <String, bool>{};

  /// A diffuse texture's `<stem> - Visible` key on this agent (bool, default
  /// true): false hides the triangle sets drawn with it. The exe registers
  /// it for slot-0 (diffuse) texture instances [EXE 0x697a60, 0x698121],
  /// its callback sets the instance's hidden byte +0x24 [EXE 0x6a6549 →
  /// 0x6ad110], and the mesh pass skips such a set [EXE 0x6a1ed4–0x6a1f10].
  /// The QTE key icons show one layer at a time this way.
  bool textureVisible(String? texture) {
    if (texture == null) return true;
    final stem = _stem(texture);
    return _visible[stem] ??=
        _v(agent, _k(stem, ' - Visible')) != false &&
        textureOverrides[stem.toLowerCase()] != '';
  }

  final _tint = <String, Vector3>{};

  /// A texture's `<stem> - Light Color Diffuse` key on this agent (Color,
  /// rgb only, default white): it tints that texture instance's sets. The
  /// exe registers it per texture instance [EXE 0x6980b1–0x6980de]; its
  /// callback stores rgb at +0xc8 [EXE 0x69e0a0], and the draw builder
  /// multiplies it into the diffuse constant with the set's colour and the
  /// agent's Render Diffuse Color [EXE 0x6a21f9, 0x6a24a2–0x6a2558]. The
  /// heart outline is black and flashes white this way.
  Vector3 textureDiffuse(String? texture) {
    if (texture == null) return Vector3.all(1);
    final stem = _stem(texture);
    return _tint.putIfAbsent(stem, () {
      final v = _v(agent, _k(stem, ' - Light Color Diffuse'));
      return switch (v) {
        [final num r, final num g, final num b, ...] => Vector3(
          r.toDouble(),
          g.toDouble(),
          b.toDouble(),
        ),
        {'r': final num r, 'g': final num g, 'b': final num b} => Vector3(
          r.toDouble(),
          g.toDouble(),
          b.toDouble(),
        ),
        _ => Vector3.all(1),
      };
    }).clone();
  }

  final _instance = <String, TextureInstanceKeys>{};

  /// Forgets the [textureInstance]s of [stems] read so far (their keys
  /// moved; nothing else this look read did: LookFrame.refresh).
  void dropTextureInstances(Iterable<String> stems) {
    for (final stem in stems) {
      _instance.remove(stem);
      _emissive.remove(stem);
      _instanceEpochs[stem] = ++_instanceCounter;
    }
  }

  final _instanceEpochs = <String, int>{};
  int _instanceCounter = 0;

  /// Bumped for [texture]'s stem by [dropTextureInstances]: a reader that
  /// kept its [textureInstance] or [emissiveIntensity] reads it again.
  int textureInstanceEpochOf(String? texture) =>
      texture == null || _instanceEpochs.isEmpty
      ? 0
      : _instanceEpochs[_stem(texture)] ?? 0;

  /// The texture stem a [textureInstance] or [emissiveIntensity] key is for
  /// (the stem followed by `- Alpha Mode`, `- Alpha`, `- Alpha Ref`,
  /// `- Glow Intensity`, `- Light Intensity` or `- Light Intensity
  /// Emissive`), or null for another key. Nothing else of the look reads
  /// them.
  static String? textureInstanceStem(String key) =>
      _instanceStem.putIfAbsent(key, () {
        for (final s in _instanceSuffixes) {
          if (key.endsWith(s)) return key.substring(0, key.length - s.length);
        }
        return null;
      });
  static final _instanceStem = <String, String?>{};
  static const _instanceSuffixes = [
    ' - Alpha Mode',
    ' - Alpha Ref',
    ' - Alpha',
    ' - Glow Intensity',
    ' - Light Intensity',
    ' - Light Intensity Emissive',
  ];

  /// A diffuse (slot-0) texture instance's draw keys on this agent:
  /// `<stem> - Alpha Mode`, `- Alpha`, `- Alpha Ref`, `- Glow Intensity` and
  /// `- Light Intensity` [EXE 0x697a60 registers them; 0x6a6100.. hook their
  /// callbacks]. Scenes and chores set them on light volumes (the tractor
  /// beams' and spotlight's cones), glowing props (the potion, the beacon
  /// beam, the command block's lights) and UI.
  TextureInstanceKeys textureInstance(String? texture) {
    if (texture == null) return TextureInstanceKeys.none;
    final stem = _stem(texture);
    return _instance.putIfAbsent(stem, () {
      final mode = switch (_v(agent, _k(stem, ' - Alpha Mode'))) {
        {'mVal': final num m} => m.toInt(),
        final num m => m.toInt(),
        _ => -1,
      };
      return TextureInstanceKeys(
        alphaMode: mode,
        alpha: _num(_v(agent, _k(stem, ' - Alpha')), 1),
        alphaRef: _num(_v(agent, _k(stem, ' - Alpha Ref')), -1),
        glow: _num(_v(agent, _k(stem, ' - Glow Intensity')), -1),
        lightIntensity: _num(_v(agent, _k(stem, ' - Light Intensity')), 1),
      );
    });
  }

  final _render = <String, TextureRenderKeys?>{};

  /// A texture instance's render-to-texture keys on this agent, or null
  /// when its `<stem> - Render Camera` is unset: the exe registers
  /// `- Render Scene` and `- Render Camera` (Symbols), `- Render Size` (int,
  /// default 512 at 0xc4ac60) and `- Render Clear Color` (default
  /// (0, 0, 0, 1) at 0xda62c0) per texture instance [EXE 0x698151–0x698231];
  /// the first non-default value gives the instance a RenderTexture
  /// (callbacks 0x69e800, 0x69e8d0, 0x69e9a0, 0x69ea70 → 0x684fc0), which the
  /// frame renders with that camera and samples in place of the texture
  /// (0x685150). nextTimeOn's amulet shows the Order this way, and
  /// `ui_splitScreen` cross-fades between two cameras.
  TextureRenderKeys? textureRender(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    return _render.putIfAbsent(stem, () {
      final camera = _symName(_v(agent, _k(stem, ' - Render Camera')));
      if (camera == null || camera.isEmpty || camera == '0000000000000000') {
        return null;
      }
      final scene = _symName(_v(agent, _k(stem, ' - Render Scene')));
      return TextureRenderKeys(
        camera: camera,
        scene: scene == null || scene.isEmpty || scene == '0000000000000000'
            ? null
            : scene,
        size: _num(_v(agent, _k(stem, ' - Render Size')), 512).toInt(),
        clearColor: switch (_v(agent, _k(stem, ' - Render Clear Color'))) {
          {
            'r': final num r,
            'g': final num g,
            'b': final num b,
            'a': final num a,
          } =>
            Vector4(r.toDouble(), g.toDouble(), b.toDouble(), a.toDouble()),
          final v => _color(v, Vector4(0, 0, 0, 1)),
        },
      );
    });
  }

  List<String>? _exclude;

  /// A camera agent's `Exclude Agents` (`Set<Symbol>`, module_camera.prop:
  /// empty) as names or Symbol hex: the agents its views don't draw. The
  /// exe registers the key when 0x598a80 is ≥ 2 (5 in the shipped game,
  /// [0xdfa078]); its callback 0x5fa2c0 copies the set to Camera +0x24, and
  /// 0x481860 appends a view to every render-list entry (one per agent)
  /// except those 0x5f9d90 finds in it. So the agent alone is left out, not
  /// what is attached to it, and its own shadow maps are drawn as before.
  List<String> get excludeAgents =>
      _exclude ??= switch (_v(agent, 'Exclude Agents')) {
        final List l => [
          for (final e in l)
            if (_symName(e) case final String n
                when n.isNotEmpty && n != '0000000000000000')
              n,
        ],
        _ => const [],
      };

  final _emissive = <String, double>{};

  /// An emissive (slot-11) texture instance's
  /// `<stem> - Light Intensity Emissive` key on this agent (default 1; callback 0x69e1e0 stores +0xb8):
  /// sMaterialEmissiveIntensity is twice it (0x668b35).
  double emissiveIntensity(String? texture) {
    if (texture == null) return 1;
    final stem = _stem(texture);
    return _emissive[stem] ??= _num(
      _v(agent, _k(stem, ' - Light Intensity Emissive')),
      1,
    );
  }

  final _swap = <String, String?>{};

  /// A texture's `<stem> - Texture` key on this agent (`Handle<T3Texture>`,
  /// default the instance's own): the stem of the texture to draw instead,
  /// or null when unset or the same. The exe registers it per texture
  /// instance [EXE 0x697aa7–0x697ada]; its callback 0x6a4790 loads the
  /// handle and 0x6a0870 swaps it in [EXE 0x6a5945]. Chores key it: the QTE
  /// arrow's success fill, the water and lava flipbooks, the hearts.
  String? textureKey(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    return _swap.putIfAbsent(stem, () {
      final v = _v(agent, _k(stem, ' - Texture'));
      final file = switch (v) {
        final String f => f,
        {'file': final String f} => f,
        _ => null,
      };
      if (file != null && file.isNotEmpty) {
        final to = _stem(file);
        return to.toLowerCase() == stem.toLowerCase() ? null : to;
      }
      final over = textureOverrides[stem.toLowerCase()];
      if (over == null || over.isEmpty) return null;
      return over.toLowerCase() == stem.toLowerCase() ? null : over;
    });
  }

  Map<String, String>? _overrides;

  /// `Render Texture Overrides` (Map<String, String>, default empty in
  /// module_renderable.prop) by lower-cased texture stem: the replacement
  /// texture's stem, or "" to hide. Its setter 0x6a79d0 first restores every
  /// texture instance (0x6a0870 with its own, +0x24 = 0), then for each
  /// entry finds the instances whose name Symbol is the key's, hides them
  /// (+0x24 = 1) when the value is empty, else loads the value by name and
  /// swaps it in (0x6a0870), the same swap as `<stem> - Texture`. TownFair's
  /// night clouds (tile_cloudsA → tile_cloudsTownFairNight) and
  /// WildernessTile's background trees use it.
  Map<String, String> get textureOverrides => _overrides ??= () {
    final out = <String, String>{};
    if (_v(agent, 'Render Texture Overrides') case {
      r'$map': final List entries,
    }) {
      for (final e in entries) {
        if (e case [final String from, final String to]) {
          out[_stem(from).toLowerCase()] = to.isEmpty ? '' : _stem(to);
        }
      }
    }
    return out;
  }();

  // The stems and per-texture key names, made once (perf: a re-read agent
  // look reads a dozen keys per texture, and building and hashing fresh
  // strings for each was most of the look's per-frame cost).
  static String _stem(String file) => _stems[file] ??= () {
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }();

  static final _stems = <String, String>{};

  /// `<stem><suffix>`, one string object per pair.
  static String _k(String stem, String suffix) =>
      (_keyNames[stem] ??= {})[suffix] ??= '$stem$suffix';

  static final _keyNames = <String, Map<String, String>>{};

  /// Diffuse-texture Symbol → light group Symbol (hex).
  final Map<String, String> lightingGroups;
  final bool fogOverride, fogMeshEnabled, lightEnv, toonOutline;

  /// `Runtime: Visible` (AgentHide): a hidden agent's render object isn't
  /// submitted, so it takes no LightEnv sample ([LookFrame.solve]).
  final bool visible;
  final double fogMeshNear,
      fogMeshFar,
      lightEnvIntensity,
      constantAlpha,
      constantAlphaMultiply,
      alphaRef,
      receiveShadowIntensity;
  final String lightEnvNode;

  /// `Fog Mesh Color` (RO +0x418, setter 0x69b470): the draw's fog colour
  /// while the override differs from the scene's fog (pack.dart
  /// [materialParams]).
  final Vector4 fogMeshColor;
  final Vector4 diffuseColor, emissionColor, specularColor;
  final double specularIntensity;

  /// Shadow keys (S2 §1a, §1d, §1e; module_renderable.prop defaults).
  final bool castShadow,
      receiveShadows,
      receiveShadowsDecal,
      receiveShadowsDoublesided;

  /// "Render Shadow Cast/Receive Group" Symbols; null when unset.
  final String? castGroup, receiveGroup;

  /// The outline's agent keys (REPORT-outline §2.2–2.3; chores and Lua key
  /// them, so they are re-read with the frame): `Override Toon Outline
  /// Color` / `Toon Outline Color`, and the render object's `Render Color
  /// Write` / `Render Depth Write` (module_renderable.prop defaults).
  final bool overrideToonOutlineColor, renderColorWrite, renderDepthWrite;

  /// `Render Depth Write Alpha` (+0x33e), `Render 3D Alpha` (+0x33f) and
  /// `Render Force As Alpha` (+0x346): the alpha path's depth write
  /// ([blendDepthWrite]; REPORT-ui-traces (c)).
  final bool renderDepthWriteAlpha, render3DAlpha, renderForceAsAlpha;

  /// `Render Layer` (RO+0x20, setter 0x6bc170): the render list's sort key
  /// above the depth (opaque and alpha draws alike; Text2 after the alpha
  /// meshes of its layer).
  final int renderLayer;

  /// `Render Depth Test` (RO +0x33c, setter 0x69bb30; module_renderable
  /// default true): the mesh draw builder packs it as the draw's depth
  /// enable (state field 1, 0x6a3223), so false draws with no depth test
  /// and no depth write (D3DRS_ZENABLE off). The Ep103 lab's eye-blink
  /// overlay (fx_overlayEyesBlinkTop/BottomMC, Render Layer 100), the lens
  /// flares and UI fills set it false.
  final bool renderDepthTest;

  /// Whether a draw on the alpha path writes depth (effDWA, mesh draw
  /// builder 0x6a1ba0 at 0x6a1d1c–0x6a1d6a): with Constant Alpha set,
  /// 3D Alpha and Depth Write and an alpha of exactly 0 or 1, yes; else
  /// Force As Alpha takes Depth Write, otherwise Depth Write Alpha.
  bool get blendDepthWrite {
    final set = constantAlpha >= 0;
    final a = constantAlpha * constantAlphaMultiply;
    if (set && render3DAlpha && renderDepthWrite && (a == 0 || a == 1)) {
      return true;
    }
    return renderForceAsAlpha ? renderDepthWrite : renderDepthWriteAlpha;
  }

  final Vector4 toonOutlineColor;

  /// `Render FX Color Enabled` (+0x430, setter 0x69b3e0; default true): false
  /// drops VAR_COLOR_CORRECTION from the agent's draws (variant mask 0x80 at
  /// 0x6abf40, applied 0x6ac01f). `Render Color Correction` (+0x388, setter
  /// 0x69b720; default 0) is sMaterialAmbientColor.w (0x6a2281, 0x6a25fd):
  /// it adds to the light term's alpha, the FX Color exemption.
  final bool renderFxColorEnabled;
  final double renderColorCorrection;

  /// Whether a set drawn on the alpha path ([onAlphaPath]: the draw
  /// builder's alpha-path byte, ebp−0x32d) with triangle-set [flags] gets
  /// `Render 3D Alpha`'s depth pre-draw: 3D Alpha (+0x33f) set, the set
  /// without eFlagOverride3DAlpha (0x2000), and no depth write of its own
  /// ([blendDepthWrite], ebp−0x347) [EXE 0x6a2037–0x6a205e]. The pre-draw
  /// goes into the same pass (Main_Alpha) through the set's type-1
  /// (G-buffer) program with the depth write on (state field 2) and sort
  /// sub 0, ahead of every colour set of the render object (sub = set index
  /// + 2) [EXE 0x6a380f–0x6a389d]. So only the object's nearest surface
  /// shows through its translucency (Ep105 invisibility potion, the
  /// skylandTownDestroyed use_maya shot: eyes and brows over the face).
  bool predrawsDepth(int flags, {required bool onAlphaPath}) =>
      render3DAlpha && flags & 0x2000 == 0 && onAlphaPath && !blendDepthWrite;

  /// sVertexAlpha's agent part: Constant Alpha × Multiply when ≥ 0, else 1.
  double get vertexAlpha =>
      constantAlpha >= 0 ? constantAlpha * constantAlphaMultiply : 1;

  /// The draw's alpha is forced (0x4f6360's argument, mesh draw builder
  /// 0x6a1ba0 at 0x6a1cd2–0x6a1d15): Render Constant Alpha set and Constant
  /// Alpha × Multiply in [0, 1). It maps alpha mode 5 to 8 (VAR_ALPHA) and
  /// −1/0 to 1. A set's eFlagSoftDepthTest forces it too unless render
  /// object byte +0x454 is set; that byte is untraced and no Ep101 alpha-add
  /// set has the flag, so it is not modelled.
  bool get alphaForced {
    final a = constantAlpha * constantAlphaMultiply;
    return constantAlpha >= 0 && a >= 0 && a < 1;
  }

  /// The agent's draws take the alpha path whatever their alpha mode (mesh
  /// draw builder 0x6a1ba0 at 0x6a2005–0x6a2028): render object byte +0x470,
  /// which the Constant Alpha setter (0x69be90) sets when the value is ≥ 0,
  /// or Render Force As Alpha (+0x346). See [drawBlendOf].
  bool get alphaPath => constantAlpha >= 0 || renderForceAsAlpha;

  late final String _fallback = () {
    if (lightingGroups.isEmpty) return symbolOf('default');
    final count = <String, int>{};
    for (final g in lightingGroups.values) {
      count[g] = (count[g] ?? 0) + 1;
    }
    final best = count.values.reduce((a, b) => a > b ? a : b);
    final ties = [
      for (final MapEntry(:key, :value) in count.entries)
        if (value == best) key,
    ]..sort();
    return ties.first; // equal-length hex: the lowest u64
  }();

  /// The light group of a material whose diffuse texture is [texture]
  /// (`name.d3dtx`): its map entry, else the agent's most frequent group
  /// (ties to the lowest Symbol), else `default` (0x6a5197..0x6a54ae).
  String groupFor(String? texture) =>
      (texture == null ? null : lightingGroups[symbolOf(texture)]) ?? _fallback;
}

/// A diffuse texture instance's draw keys (AgentLook.textureInstance), as
/// the instance stores them (texture instance +0x68, +0xa0, +0xa4, +0xa8,
/// +0xbc; callbacks 0x69e7d0, 0x69e350, 0x69e390, 0x69e3d0, 0x69e250) and
/// the mesh draw builder 0x6a1ba0 reads them:
/// - [alphaMode] ≥ 0 replaces the set's mAlphaMode (0x6a1fa0);
/// - [alpha] multiplies sVertexAlpha (0x6a248a), the glow mask's included;
/// - [alphaRef] ≥ 0 replaces the agent's Render Sorted Alpha Ref (0x6a1fb3);
/// - [glow] ≥ 0 replaces the set's mGlowIntensity (0x6a1fd0);
/// - [lightIntensity] multiplies the diffuse colour, all four channels
///   (0x6a2211, 0x6a24d6–0x6a2558).
/// A texture instance's render-to-texture keys ([AgentLook.textureRender]).
class TextureRenderKeys {
  const TextureRenderKeys({
    required this.camera,
    required this.scene,
    required this.size,
    required this.clearColor,
  });

  /// The camera agent (name, or Symbol hex when the slice has no name).
  final String camera;

  /// The scene it renders (name or Symbol hex); null: unset.
  final String? scene;

  /// `Render Size`: the target's width before the exe's clamp to 16..2048.
  final int size;
  final Vector4 clearColor;

  @override
  bool operator ==(Object other) =>
      other is TextureRenderKeys &&
      other.camera == camera &&
      other.scene == scene &&
      other.size == size &&
      other.clearColor == clearColor;

  @override
  int get hashCode => Object.hash(camera, scene, size, clearColor);
}

class TextureInstanceKeys {
  const TextureInstanceKeys({
    this.alphaMode = -1,
    this.alpha = 1,
    this.alphaRef = -1,
    this.glow = -1,
    this.lightIntensity = 1,
  });

  /// The registered defaults [EXE 0x697f27, 0x697f5d, 0x697fa1, 0x697fe5].
  static const none = TextureInstanceKeys();

  final int alphaMode;
  final double alpha, alphaRef, glow, lightIntensity;

  @override
  bool operator ==(Object other) =>
      other is TextureInstanceKeys &&
      other.alphaMode == alphaMode &&
      other.alpha == alpha &&
      other.alphaRef == alphaRef &&
      other.glow == glow &&
      other.lightIntensity == lightIntensity;

  @override
  int get hashCode =>
      Object.hash(alphaMode, alpha, alphaRef, glow, lightIntensity);
}

/// The scene's light agents with their keys (positions are set per frame).
/// [scene]: that 3D scene's lights (an episode slice tags each agent with
/// its scene); default the untagged main scene's.
List<TtLight> readLights(SliceIndex slice, ValueOf v, {String? scene}) => [
  for (final a in scene == null ? slice.agents : slice.allAgents)
    // The game scene's lights only: an added scene's agents carry `scene`
    // (ui_menuPause's lights light its own UI, not the treehouse).
    if (a.kind == 'light' &&
        (scene == null
            ? a.scene == null
            : (a.scene ?? slice.sceneName ?? '').toLowerCase() ==
                  scene.toLowerCase()))
      lightFromKeys(a.name, (k) => v(a.name, k)),
];

/// One light agent from its `Light *` keys (module_light.prop defaults).
TtLight lightFromKeys(String name, Object? Function(String key) k) {
  final type = switch (k('Light Type')) {
    {'mLightType': final num t} => t.toInt(),
    _ => 1,
  };
  final groups = <String>{
    for (final g in (k('Light Groups') as List?) ?? const [])
      if (_sym(g) case final String s) s,
  };
  return TtLight(
    name: name,
    type: type,
    groups: groups.isEmpty ? {symbolOf('default')} : groups,
    color: _color(k('Light Color'), Vector4(1, 1, 1, 1)),
    colorDark: _color(k('Light Color Dark'), Vector4(0, 0, 0, 1)),
    intensity: _num(k('Light Intensity'), 1),
    dimmer: _num(k('Light Dimmer'), 1),
    colorCorrection: _num(k('Light Color Correction'), 0),
    diffuseIntensity: _num(k('Light Intensity Diffuse'), 1),
    specularIntensity: _num(k('Light Intensity Specular'), 1),
    minDistance: _num(k('Light Min Distance'), 0.01),
    maxDistance: _num(k('Light Max Distance'), 2),
    // The key's setter (0x6bce70) keeps the value at or above
    // −0.99999899 (the float at 0xc46010): the Witherstorm body lights'
    // −50 / −31.5 / −11 all light with that.
    wrap: math.max(_num(k('Light Wrap Around'), 0), _minWrap),
    on: _bool(k('Light Turned On'), true),
    dynamicOnLightmap: _bool(k('Dynamic on LightMap'), false),
    keyLight: _bool(k('Light Key Light'), false),
    toonPriority: _num(k('Light Toon Priority'), 1),
    shadowBias: _num(k('Light Shadow Bias'), 0.2),
    shadowMaxDistance: _num(k('Light Shadow Max Distance'), 100),
    // The key's setter (0x6bc560..0x6bc640) clamps it to 1..10.
    shadowCascades: _num(k('Light Shadow Cascades'), 1).toInt().clamp(1, 10),
    // A handle the slice resolved carries its `file`; one naming no file of
    // the install has none (the exe's load finds nothing, 0x40de10).
    spotTexture: switch (k('Light Spot Texture')) {
      {'file': final String f} when f.isNotEmpty => f,
      _ => null,
    },
    spotOuterRadius: _num(k('Light Spot Outer Radius'), 0.9),
    spotAlpha: _num(k('Light Spot Alpha'), 1),
    spotAlphaMode: switch (k('Light Spot Alpha Mode')) {
      {'mVal': final num m} => m.toInt(),
      _ => 1,
    },
    spotTextureKeys: GoboTextureKeys(
      translate: _vec2(k('Light Spot Texture Translate'), Vector2.zero()),
      scale: _vec2(k('Light Spot Texture Scale'), Vector2(1, 1)),
      shear: _vec2(k('Light Spot Texture Shear'), Vector2.zero()),
      shearOrigin: _vec2(k('Light Spot Texture Shear Origin'), Vector2(1, 1)),
      rotate: _num(k('Light Spot Texture Rotate'), 0),
      rotateOrigin: _vec2(
        k('Light Spot Texture Rotate Origin'),
        Vector2(1, 1),
      ),
    ),
  );
}

/// Re-reads the per-frame keys of [l] (colour, intensity, dimmer, on, …): a
/// chore can key any of them (`Light Dimmer` in cs_treeHouse_1).
void refreshLight(TtLight l, Object? Function(String key) k) {
  final f = lightFromKeys(l.name, k);
  l
    ..type = f.type
    ..groups = f.groups
    ..color = f.color
    ..colorDark = f.colorDark
    ..intensity = f.intensity
    ..dimmer = f.dimmer
    ..colorCorrection = f.colorCorrection
    ..diffuseIntensity = f.diffuseIntensity
    ..specularIntensity = f.specularIntensity
    ..minDistance = f.minDistance
    ..maxDistance = f.maxDistance
    ..wrap = f.wrap
    ..on = f.on
    ..dynamicOnLightmap = f.dynamicOnLightmap
    ..keyLight = f.keyLight
    ..toonPriority = f.toonPriority
    ..shadowBias = f.shadowBias
    ..shadowMaxDistance = f.shadowMaxDistance
    ..shadowCascades = f.shadowCascades
    ..spotTexture = f.spotTexture
    ..spotOuterRadius = f.spotOuterRadius
    ..spotAlpha = f.spotAlpha
    ..spotAlphaMode = f.spotAlphaMode
    ..spotTextureKeys = f.spotTextureKeys;
}

/// A texture instance's 2D texture matrix ([AgentLook.textureMatrix]):
/// `uv' = (u·m.x + v·m.z + t.x, u·m.y + v·m.w + t.y)`.
class TextureMatrix {
  const TextureMatrix._identity() : _m = null, _t = null;
  TextureMatrix(Vector4 m, Vector2 t) : _m = m, _t = t;

  static const identity = TextureMatrix._identity();

  final Vector4? _m;
  final Vector2? _t;

  /// The 2×2 part (m00, m01, m10, m11), a copy.
  Vector4 get m => _m?.clone() ?? Vector4(1, 0, 0, 1);

  /// The translation, a copy.
  Vector2 get t => _t?.clone() ?? Vector2.zero();

  @override
  bool operator ==(Object other) =>
      other is TextureMatrix && other.m == m && other.t == t;

  @override
  int get hashCode => Object.hash(m.x, m.y, m.z, m.w, t.x, t.y);
}

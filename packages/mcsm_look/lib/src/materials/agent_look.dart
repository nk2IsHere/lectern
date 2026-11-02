// A render object's look keys and the texture instance key types.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../frame/key_values.dart';
import '../frame/scene_look.dart' show ValueOf, renderScale;

part 'agent_look_textures.dart';

/// A render object's look keys (REPORT-look-re §2.2 fog override, §2.3
/// material constants, §3.4 groups, §4 LightEnv). Defaults are
/// `module_renderable.prop`'s.
class AgentLook {
  AgentLook._(this.agent, this.lightingGroups, ValueOf v)
    : _v = v,
      fogOverride = keyBool(v(agent, 'Fog Override settings'), false),
      fogMeshEnabled = keyBool(v(agent, 'Fog Mesh Enabled'), false),
      fogMeshNear = keyNum(v(agent, 'Fog Mesh Near Plane'), 1),
      fogMeshFar = keyNum(v(agent, 'Fog Mesh Far Plane'), 20),
      fogMeshColor = keyColor(v(agent, 'Fog Mesh Color'), Vector4(1, 1, 1, 1)),
      lightEnv = keyBool(v(agent, 'Render LightEnv Enable'), false),
      visible = keyBool(v(agent, 'Runtime: Visible'), true),
      lightEnvIntensity = keyNum(v(agent, 'Render LightEnv Intensity'), 1),
      lightEnvNode = keySymName(v(agent, 'Render LightEnv Node')) ?? 'head',
      diffuseColor = keyColor(
        v(agent, 'Render Diffuse Color'),
        Vector4(1, 1, 1, 1),
      ),
      emissionColor = keyColor(
        v(agent, 'Render Emission Color'),
        Vector4(0, 0, 0, 0),
      ),
      constantAlpha = keyNum(v(agent, 'Render Constant Alpha'), -1),
      constantAlphaMultiply = keyNum(
        v(agent, 'Render Constant Alpha Multiply'),
        1,
      ),
      alphaRef = keyNum(v(agent, 'Render Sorted Alpha Ref'), 0.5),
      receiveShadowIntensity = keyNum(v(agent, 'Receive Shadow Intensity'), 1),
      specularColor = keyColor(
        v(agent, 'Render Specular Color'),
        Vector4(1, 1, 1, 1),
      ),
      specularIntensity = keyNum(v(agent, 'Render Specular Intensity'), 1),
      castShadow = keyBool(v(agent, 'Cast Shadow'), false),
      receiveShadows = keyBool(v(agent, 'Receive Shadows'), true),
      receiveShadowsDecal = keyBool(v(agent, 'Receive Shadows Decal'), false),
      receiveShadowsDoublesided = keyBool(
        v(agent, 'Receive Shadows Doublesided'),
        false,
      ),
      castGroup = keyGroup(v(agent, 'Render Shadow Cast Group')),
      receiveGroup = keyGroup(v(agent, 'Render Shadow Receive Group')),
      toonOutline = keyBool(v(agent, 'Render Toon Outline'), true),
      overrideToonOutlineColor = keyBool(
        v(agent, 'Override Toon Outline Color'),
        false,
      ),
      toonOutlineColor = keyColor(
        v(agent, 'Toon Outline Color'),
        Vector4(0, 0, 0, 1),
      ),
      renderColorWrite = keyBool(v(agent, 'Render Color Write'), true),
      renderDepthWrite = keyBool(v(agent, 'Render Depth Write'), true),
      renderDepthWriteAlpha = keyBool(
        v(agent, 'Render Depth Write Alpha'),
        false,
      ),
      render3DAlpha = keyBool(v(agent, 'Render 3D Alpha'), false),
      renderForceAsAlpha = keyBool(v(agent, 'Render Force As Alpha'), false),
      renderLayer = keyNum(v(agent, 'Render Layer'), 0).toInt(),
      renderDepthTest = keyBool(v(agent, 'Render Depth Test'), true),
      renderFxColorEnabled = keyBool(v(agent, 'Render FX Color Enabled'), true),
      renderColorCorrection = keyNum(v(agent, 'Render Color Correction'), 0);

  static AgentLook read(String agent, ValueOf v) {
    final groups = <String, String>{};
    final map = v(agent, 'Render Lighting Groups');
    if (map case {r'$map': final List entries}) {
      for (final e in entries.cast<List>()) {
        final k = keySym(e[0]), g = keySym(e[1]);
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

  final _uvEpochs = <String, int>{};
  int _uvCounter = 0;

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

  final _visible = <String, bool>{};

  final _tint = <String, Vector3>{};

  final _instance = <String, TextureInstanceKeys>{};

  final _instanceEpochs = <String, int>{};
  int _instanceCounter = 0;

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

  final _render = <String, TextureRenderKeys?>{};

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
            if (keySymName(e) case final String n
                when n.isNotEmpty && n != '0000000000000000')
              n,
        ],
        _ => const [],
      };

  final _emissive = <String, double>{};

  final _swap = <String, String?>{};

  Map<String, String>? _overrides;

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

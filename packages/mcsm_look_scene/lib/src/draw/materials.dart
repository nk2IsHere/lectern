// The caster fragment replaces the fmat's generated shadow depth surface
// through flutter_scene's internals (0.24.3 is pinned), as shadows.dart does.
// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat_ast.dart' show DepthSurfaceKind;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart' show DrawBlend;

/// The TtMesh material (opaque/alpha-test, or alpha [blend], or [additive]:
/// alpha modes 5 and 8, SRCALPHA/ONE), built from this package's `.fmat` by
/// flutter_scene's build hook. An opaque one casts into the shadow maps
/// through [ttShadowCaster].
Future<PreprocessedMaterial> loadTtMaterial({
  required bool blend,
  bool additive = false,
  bool depthWrite = false,
  gpu.ColorBlendEquation? blendEquation,
  bool depthTest = true,
}) async {
  final m = await loadFmatMaterial(
    ttMeshMaterialAsset(
      blend: blend,
      additive: additive,
      depthWrite: depthWrite,
    ),
    package: 'mcsm_look_scene',
  );
  _ttMesh[m] = true;
  // S1 culls back faces unless the set is DoubleSided, on the alpha path too
  // (flutter_scene P30): the verb backings turned 180° show their back.
  m.translucentDoubleSided = true;
  // The alpha modes "over" can't express (flutter_scene P26).
  if (blend) m.translucentBlendEquation = blendEquation;
  // `Render Depth Test` false: no depth test (flutter_scene P26).
  if (blend && !depthTest) {
    m.depthCompareOverride = gpu.CompareFunction.always;
  }
  if (!blend) {
    final caster = await ttShadowCaster();
    m.setDepthSurfaceShaders({
      for (final kind in DepthSurfaceKind.values)
        kind: ?(kind == DepthSurfaceKind.shadow
            ? caster
            : m.depthSurfaceShader(kind)),
    });
  }
  return m;
}

/// Whether [m] is a TtMesh material ([loadTtMaterial]): its Vertex() only
/// lights (v_tt_light) and moves no vertex, so a pass whose fragment reads
/// none of that may draw it through the geometry's engine vertex shader
/// (the same position; no MaterialParams block to bind per draw).
bool isTtMeshMaterial(Material m) => _ttMesh[m] ?? false;
final _ttMesh = Expando<bool>('TtMesh material');

/// The TtMesh `.fmat` for a draw: opaque, alpha blend (with the effDWA depth
/// write), or add. The add path has no depth-write variant: no Ep101 agent
/// with an additive set sets Render Depth Write Alpha.
String ttMeshMaterialAsset({
  required bool blend,
  bool additive = false,
  bool depthWrite = false,
}) => !blend
    ? 'assets/materials/tt_mesh.fmat'
    : additive
    ? 'assets/materials/tt_mesh_add.fmat'
    : depthWrite
    ? 'assets/materials/tt_mesh_blend_depth.fmat'
    : 'assets/materials/tt_mesh_blend.fmat';

/// The translucent blend a TtMesh draw of [kind] needs besides the shader's
/// output under flutter_scene's premultiplied "over" (P26), as S1's mesh
/// pass sets it (formats/telltale/visual/materials.md "Blend states";
/// mcsm_look's `drawBlendOf`); null for
/// opaque, alpha blend and add. The colour reaching the blend is the
/// shader's (rgb · a, a); the modes listed have no VAR_ALPHA except 9, so
/// a = 1 for the multiplies.
gpu.ColorBlendEquation? ttBlendEquation(DrawBlend kind) => switch (kind) {
  // DESTCOLOR, ZERO.
  DrawBlend.multiply => _multiply,
  // ZERO, INVSRCCOLOR.
  DrawBlend.invMultiply => _invMultiply,
  // REVSUBTRACT with SRCALPHA, ONE: dst − rgb · a.
  DrawBlend.subtract => _subtract,
  _ => null,
};

/// A blend that leaves the target as it is (colour and alpha ZERO, ONE):
/// `Render 3D Alpha`'s depth pre-draw writes depth only (look_binding
/// `_usePreDepth`).
final ttKeepTarget = gpu.ColorBlendEquation(
  colorBlendOperation: gpu.BlendOperation.add,
  sourceColorBlendFactor: gpu.BlendFactor.zero,
  destinationColorBlendFactor: gpu.BlendFactor.one,
  alphaBlendOperation: gpu.BlendOperation.add,
  sourceAlphaBlendFactor: gpu.BlendFactor.zero,
  destinationAlphaBlendFactor: gpu.BlendFactor.one,
);

final _multiply = gpu.ColorBlendEquation(
  colorBlendOperation: gpu.BlendOperation.add,
  sourceColorBlendFactor: gpu.BlendFactor.destinationColor,
  destinationColorBlendFactor: gpu.BlendFactor.zero,
  alphaBlendOperation: gpu.BlendOperation.add,
  sourceAlphaBlendFactor: gpu.BlendFactor.zero,
  destinationAlphaBlendFactor: gpu.BlendFactor.one,
);
final _invMultiply = gpu.ColorBlendEquation(
  colorBlendOperation: gpu.BlendOperation.add,
  sourceColorBlendFactor: gpu.BlendFactor.zero,
  destinationColorBlendFactor: gpu.BlendFactor.oneMinusSourceColor,
  alphaBlendOperation: gpu.BlendOperation.add,
  sourceAlphaBlendFactor: gpu.BlendFactor.zero,
  destinationAlphaBlendFactor: gpu.BlendFactor.one,
);
final _subtract = gpu.ColorBlendEquation(
  colorBlendOperation: gpu.BlendOperation.reverseSubtract,
  sourceColorBlendFactor: gpu.BlendFactor.one,
  destinationColorBlendFactor: gpu.BlendFactor.one,
  alphaBlendOperation: gpu.BlendOperation.add,
  sourceAlphaBlendFactor: gpu.BlendFactor.zero,
  destinationAlphaBlendFactor: gpu.BlendFactor.one,
);

Future<gpu.ShaderLibrary>? _shadowLib;

Future<gpu.ShaderLibrary> _ttShadowLibrary() => _shadowLib ??= () async {
  final lib = await gpu.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey(
      'tt_shadow',
      package: 'mcsm_look_scene',
    ),
  );
  if (lib == null) {
    _shadowLib = null;
    throw StateError('loadTtMaterial: no tt_shadow shader bundle');
  }
  return lib;
}();

Future<gpu.Shader> _ttShadowShader(String name) async {
  final s = (await _ttShadowLibrary())[name];
  if (s == null) throw StateError('tt_shadow shader bundle: no $name');
  return s;
}

/// S1's caster pass for TtMesh (`shaders/tt_shadow_caster.frag`): the light
/// depth plus D3DRS_SLOPESCALEDEPTHBIAS 1.0 · the triangle's depth slope
/// (formats/telltale/visual/shadows.md "First depth and the slope bias"),
/// cut by TtMesh's alpha test. flutter_scene's shadow pass
/// runs a material's shadow depth surface for every caster item it draws.
Future<gpu.Shader> ttShadowCaster() =>
    _ttShadowShader('TtShadowCasterFragment');

/// The occlusion buffer pass for TtMesh surfaces
/// (`shaders/tt_shadow_occlusion.frag`; TtShadows swaps it in as the
/// material's shadow depth surface for that pass).
Future<gpu.Shader> ttShadowOcclusion() =>
    _ttShadowShader('TtShadowOcclusionFragment');

/// FX_OcclusionFilter, one direction (`shaders/tt_shadow_filter.frag`).
Future<gpu.Shader> ttShadowFilter() =>
    _ttShadowShader('TtShadowFilterFragment');

/// The occlusion buffer in the exe's layout (Metal, several targets):
/// [ttShadowOcclusion] and [ttShadowFilter] with the packed depth's bytes in
/// r, g and the unpacked depth in a target of its own, and the occlusion
/// pass that also writes the depth prepass's linear depth (TtShadows' merged
/// pass) (`shaders/tt_shadow_occlusion8*.frag`, `tt_shadow_filter8.frag`).
Future<gpu.Shader> ttShadowOcclusion8() =>
    _ttShadowShader('TtShadowOcclusion8Fragment');
Future<gpu.Shader> ttShadowOcclusion8Depth() =>
    _ttShadowShader('TtShadowOcclusion8DepthFragment');
Future<gpu.Shader> ttShadowFilter8() =>
    _ttShadowShader('TtShadowFilter8Fragment');

/// [ttShadowOcclusion8] and [ttShadowOcclusion8Depth] with the caster rows
/// in the info texture (GLES: `shaders/tt_shadow_occlusion8t*.frag`).
Future<gpu.Shader> ttShadowOcclusion8t() =>
    _ttShadowShader('TtShadowOcclusion8tFragment');
Future<gpu.Shader> ttShadowOcclusion8tDepth() =>
    _ttShadowShader('TtShadowOcclusion8tDepthFragment');

/// The instanced skinned vertex stages (flutter_scene's skinned body
/// with the skin's joint-pool base per instance, P36/P37): the shadow maps'
/// across atlas tiles (`shaders/tt_skinned_tiled.vert`: each instance's tile
/// light matrix and viewport) and the G-buffer pass's
/// (`shaders/tt_skinned_instanced.vert`).
Future<gpu.Shader> ttSkinnedTiledVertex() =>
    _ttShadowShader('TtSkinnedTiledVertex');
Future<gpu.Shader> ttSkinnedInstancedVertex() =>
    _ttShadowShader('TtSkinnedInstancedVertex');

/// The instanced TtMesh colour stages (tt_mesh_instancing.dart;
/// generated by tool/gen_instanced_tt_mesh.dart into shaders/generated/):
/// the fragment, the unskinned and the skinned vertex stage; null without
/// the bundle.
Future<(gpu.Shader, gpu.Shader, gpu.Shader)?> ttMeshInstancedShaders() async {
  final lib = await gpu.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey(
      'tt_mesh_instanced',
      package: 'mcsm_look_scene',
    ),
  );
  if (lib == null) return null;
  final f = lib['TtMeshInstancedFragment'];
  final u = lib['TtMeshInstancedUnskinnedVertex'];
  final s = lib['TtMeshInstancedSkinnedVertex'];
  if (f == null || u == null || s == null) return null;
  return (f, u, s);
}

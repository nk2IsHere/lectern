// The caster fragment replaces the fmat's generated shadow depth surface
// through flutter_scene's internals (0.24.3 is pinned), as shadows.dart does.
// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat_ast.dart' show DepthSurfaceKind;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;

/// The TtMesh material (opaque/alpha-test, or alpha [blend]), built from this
/// package's `.fmat` by flutter_scene's build hook. An opaque one casts into
/// the shadow maps through [ttShadowCaster].
Future<PreprocessedMaterial> loadTtMaterial({
  required bool blend,
  bool depthWrite = false,
}) async {
  final m = await loadFmatMaterial(
    !blend
        ? 'assets/materials/tt_mesh.fmat'
        : depthWrite
        ? 'assets/materials/tt_mesh_blend_depth.fmat'
        : 'assets/materials/tt_mesh_blend.fmat',
    package: 'mcsm_look_scene',
  );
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

Future<gpu.Shader>? _caster;

/// S1's caster pass for TtMesh (`shaders/tt_shadow_caster.frag`): the light
/// depth plus D3DRS_SLOPESCALEDEPTHBIAS 1.0 · the triangle's depth slope
/// [EXE 0x987e1f], cut by TtMesh's alpha test. flutter_scene's shadow pass
/// runs a material's shadow depth surface for every caster item it draws.
Future<gpu.Shader> ttShadowCaster() => _caster ??= () async {
  final lib = await gpu.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey(
      'tt_shadow',
      package: 'mcsm_look_scene',
    ),
  );
  final s = lib?['TtShadowCasterFragment'];
  if (s == null) {
    _caster = null;
    throw StateError('loadTtMaterial: no tt_shadow shader bundle');
  }
  return s;
}();

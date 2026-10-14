import 'package:flutter_scene/scene.dart';

/// The TtMesh material (opaque/alpha-test, or alpha [blend]), built from this
/// package's `.fmat` by flutter_scene's build hook.
Future<PreprocessedMaterial> loadTtMaterial({
  required bool blend,
  bool depthWrite = false,
}) => loadFmatMaterial(
  !blend
      ? 'assets/materials/tt_mesh.fmat'
      : depthWrite
      ? 'assets/materials/tt_mesh_blend_depth.fmat'
      : 'assets/materials/tt_mesh_blend.fmat',
  package: 'mcsm_look_scene',
);

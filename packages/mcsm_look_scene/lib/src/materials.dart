import 'package:flutter_scene/scene.dart';

/// The TtMesh material (opaque/alpha-test, or alpha [blend]), built from this
/// package's `.fmat` by flutter_scene's build hook.
Future<PreprocessedMaterial> loadTtMaterial({required bool blend}) =>
    loadFmatMaterial(
      blend
          ? 'assets/materials/tt_mesh_blend.fmat'
          : 'assets/materials/tt_mesh.fmat',
      package: 'mcsm_look_scene',
    );

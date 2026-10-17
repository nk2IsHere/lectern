import 'dart:math' as math;

import 'package:mcsm_math/libm.dart' as libm;
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

/// S1's outline material (SceneToonOutline2, research/2026-10-11/sp3g/
/// REPORT-outline.txt §2.6): single-sided sets cull front faces (the
/// inverted hull), double-sided ones (flag 0x10) cull nothing, alpha-blend
/// sets draw with the translucent meshes without depth write.
Future<PreprocessedMaterial> loadTtOutline({
  required bool blend,
  required bool doubleSided,
}) => loadFmatMaterial(
  blend
      ? 'assets/materials/tt_outline_blend.fmat'
      : doubleSided
      ? 'assets/materials/tt_outline_2s.fmat'
      : 'assets/materials/tt_outline.fmat',
  package: 'mcsm_look_scene',
);

/// BufferOutline into [m] (§2.3): the silhouette and invert colours and
/// (MinZ, MaxZ, k = size·0.5·0.05); [drawn] is the draw condition (§2.2),
/// [alphaTest] the ALPHA_TEST variant.
void setOutlineBuffer(
  PreprocessedMaterial m,
  OutlineBuffer b, {
  required bool drawn,
  bool alphaTest = false,
}) {
  m.parameters
    ..setVec4('outline_on', Vector4(drawn ? 1 : 0, alphaTest ? 1 : 0, 0, 0))
    ..setVec4('sil_color', b.silColor)
    ..setVec4('sil_invert', b.invertColor)
    ..setVec4(
      'sil_params',
      Vector4(b.params.x, b.params.y, b.params.z * 0.05, 0),
    );
}

/// The render camera into [m], for VS 4002's clip-space push: its screen
/// right/up/forward (flutter_scene's view basis, right = up × forward) and
/// (P00, P11, near, far) for a viewport of [aspect] (width / height).
void setOutlineCamera(
  PreprocessedMaterial m,
  PerspectiveCamera c,
  double aspect,
) {
  final fwd = c.forward;
  final right = c.up.cross(fwd)..normalize();
  final up = fwd.cross(right)..normalize();
  final p11 = 1 / libm.tan(c.fovRadiansY / 2);
  m.parameters
    ..setVec4('cam_right', Vector4(right.x, right.y, right.z, 0))
    ..setVec4('cam_up', Vector4(up.x, up.y, up.z, 0))
    ..setVec4('cam_fwd', Vector4(fwd.x, fwd.y, fwd.z, 0))
    ..setVec4('proj', Vector4(p11 / aspect, p11, c.fovNear, c.fovFar));
}

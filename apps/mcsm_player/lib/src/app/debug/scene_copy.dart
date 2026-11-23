// The frame history's copy: the screen copy of prismarine_scene, which the
// session loads at its start.
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_scene/prismarine_scene.dart' show ScreenCopy;

/// The frame history's copy with the screen copy of prismarine_scene.
final class SceneCopy implements FrameCopy {
  @override
  gpu.RenderPipeline get pipeline => ScreenCopy.loaded!.pipeline;

  @override
  gpu.UniformSlot get source => ScreenCopy.loaded!.source;
}

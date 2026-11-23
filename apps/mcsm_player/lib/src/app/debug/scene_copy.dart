// flutter_scene's side of the frame history. The shim's types are Flutter
// GPU's on native builds. The analyzer sees the shim's stub, so the values
// are cast.
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart' show Scene, baseShaderLibrary;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as shim;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
import 'package:prismarine_debug/prismarine_debug.dart';

/// The frame history's copy with flutter_scene's base shaders, its pipeline
/// from flutter_scene's cache.
final class SceneCopy implements FrameCopy {
  static final shim.Shader _vertex = baseShaderLibrary['FullscreenVertex']!;
  static final shim.Shader _fragment = baseShaderLibrary['CopyFragment']!;

  @override
  gpu.RenderPipeline get pipeline =>
      resolvePipeline(_vertex, _fragment) as gpu.RenderPipeline;

  @override
  late final gpu.UniformSlot source =
      _fragment.getUniformSlot('source_texture') as gpu.UniformSlot;
}

/// The image of [scene]'s last frame.
gpu.Texture? sceneFrame(Scene scene) =>
    scene.surface.lastSwapchainColorTexture(0) as gpu.Texture?;

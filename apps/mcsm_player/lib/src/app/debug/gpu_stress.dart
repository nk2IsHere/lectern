// MCSM_GPU_STRESS=<n> (debug): n full-screen copies into a 4096² target
// after each 3D frame, submitted with the frame's own work, so one player
// makes the GPU fall behind as a second heavy process would (the glitch
// catcher's load test without a second process).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart' show baseShaderLibrary;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart'
    show bindVertexBufferCompat;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show rendererSubmissions;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;

class GpuStress {
  GpuStress._(this.copies);

  static final GpuStress? instance = switch (int.tryParse(
    Platform.environment['MCSM_GPU_STRESS'] ?? '',
  )) {
    final n? when n > 0 => GpuStress._(n),
    _ => null,
  };

  final int copies;
  gpu.Texture? _target;

  static final gpu.Shader _vertex = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.Shader _fragment = baseShaderLibrary['CopyFragment']!;
  static final gpu.UniformSlot _source = _fragment.getUniformSlot(
    'source_texture',
  );
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList(const [
          -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, //
          -1.0, 1.0, 1.0, -1.0, 1.0, 1.0, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );

  /// After a frame drew [source]: the copies.
  void after(gpu.Texture source) {
    final t = _target ??= gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      4096,
      4096,
      format: source.format,
      enableShaderReadUsage: true,
      enableRenderTargetUsage: true,
    );
    final cb = gpu.gpuContext.createCommandBuffer();
    for (var i = 0; i < copies; i++) {
      final pass = cb.createRenderPass(
        gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: t)),
      );
      pass.bindPipeline(resolvePipeline(_vertex, _fragment));
      bindVertexBufferCompat(pass, _quad, 6);
      pass.bindTexture(_source, source, sampler: gpu.SamplerOptions());
      pass.draw(6);
    }
    rendererSubmissions.submit(cb);
  }
}

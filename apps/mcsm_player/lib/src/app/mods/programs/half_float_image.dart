import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;

/// Returns the image of [halves], four half floats a pixel in extended sRGB.
/// The values above 1 reach a display that can show them.
ui.Image halfFloatImage(ByteData halves, int width, int height) {
  final texture = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    width,
    height,
    format: gpu.PixelFormat.r16g16b16a16Float,
  )..overwrite(halves);
  return texture.asImage();
}

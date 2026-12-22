import 'package:flutter_gpu/gpu.dart' as gpu;

/// Returns the message that refuses the GPU when a format that the renderer
/// writes from compute programs cannot be a storage image on it, else null.
/// S2's shadow moments and depth reduction write `rgba16` storage images
/// (`mcsm_look_scene/shaders/effects/compute`).
String? storageFormatProblem() {
  if (gpu.prismarineStorageExtendedFormats) return null;
  final ok = gpu.gpuContext.supportsTextureFormat(
    gpu.PixelFormat.r16g16b16a16UNormInt,
    shaderWrite: true,
  );
  if (ok) return null;
  return 'this GPU cannot write storage images of the format '
      'R16G16B16A16_UNORM (shaderStorageImageExtendedFormats is missing '
      'too): the game needs them for its shadows';
}

/// False when a compute program cannot write a 3D texture of half floats on
/// the GPU, which leaves the fog of a look out (FrameLooks.noVolumesKey).
final bool volumesWritable =
    gpu.prismarineStorageExtendedFormats ||
    gpu.gpuContext.supportsTextureFormat(
      gpu.PixelFormat.r16g16b16a16Float,
      shaderWrite: true,
    );

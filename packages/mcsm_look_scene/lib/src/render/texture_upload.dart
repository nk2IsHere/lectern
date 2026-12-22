import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_render/prismarine_render.dart' show pixelFormat;

/// A slice texture from its KTX2 file on its way to the GPU, every mip of
/// every layer as stored, sRGB when [srgb] (the exe's view of a gamma
/// texture, formats/s2/shaders.md "Surface formats to DXGI"). Its levels go
/// up in their order, a layer's mips after one another, a few per [step].
/// With [group] it is an array of that many textures with a file each, all of
/// the first one's size, format and mips ([wants], [add]).
class TextureUpload {
  TextureUpload(Uint8List bytes, {required bool srgb, this.group})
    : file = Ktx2.fromBytes(bytes) {
    final side = file.info;
    width = side['width'] as int;
    height = side['height'] as int;
    final shipped = side['mipCount'] as int;
    // Impeller allocates chains down to 2 px on the smaller side. Direct3D's
    // run to 1×1 by the larger, so a texture can lose its last level. The
    // known difference only shows past that level's minification.
    final full = gpu.Texture.fullMipCount(width, height);
    mips = shipped < full ? shipped : full;
    layers = group ?? side['layers'] as int;
    final type = switch (side['layout'] as String) {
      _ when group != null => gpu.TextureType.texture2DArray,
      '2dArray' => gpu.TextureType.texture2DArray,
      '3d' => gpu.TextureType.texture3D,
      'cube' => gpu.TextureType.textureCube,
      _ => gpu.TextureType.texture2D,
    };
    texture = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      width,
      height,
      format: pixelFormat(side['rawFormat'] as String, srgb: srgb),
      textureType: type,
      enableRenderTargetUsage: false,
      mipLevelCount: mips,
      layers: type == gpu.TextureType.texture2DArray ? layers : 1,
      depth: type == gpu.TextureType.texture3D ? layers : 1,
    );
  }

  final int? group;

  /// The file of the levels that go up now.
  Ktx2 file;
  late final int width, height, mips, layers;
  late final gpu.Texture texture;
  int _next = 0, _files = 1;

  bool get done => _next >= mips * layers;

  /// The layer of a [group] whose file goes up next and is not here yet, or
  /// null.
  int? get wants =>
      group == null || done || _next < _files * mips ? null : _files;

  /// Takes the file of the layer that [wants] gives.
  void add(Uint8List bytes) {
    file = Ktx2.fromBytes(bytes);
    _files++;
  }

  /// Uploads the next levels until [sw] passed [untilUs], at least one, or
  /// all of them with no limit. It stops at a layer that [wants] a file.
  /// Returns true when every level is up.
  bool step(Stopwatch sw, [int? untilUs]) {
    while (!done && wants == null) {
      final l = _next ~/ mips, m = _next % mips;
      texture.overwrite(
        ByteData.sublistView(file.image(m, group == null ? l : 0)),
        mipLevel: m,
        slice: l,
      );
      _next++;
      if (untilUs != null && sw.elapsedMicroseconds >= untilUs) break;
    }
    return done;
  }

  // alloc-cold: a slow load's line.
  /// The upload for the slow-load line of texture [stem].
  String describe(String stem, int readUs) =>
      'texture $stem ${width}x$height $mips mips $layers layers (read '
      '${(readUs / 1000).toStringAsFixed(1)} ms)';
}

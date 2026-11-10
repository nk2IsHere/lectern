part of 's2_frame_runner.dart';

/// The runner's resources: inline vertices repacked for an input's width,
/// target views typed as shaders declare them, constant textures, buffers
/// and target read-back.
extension S2RunnerResources on S2FrameRunner {
  /// [g]'s vertices repacked for [shader]: each input it reads gets as
  /// many floats as it declares, the missing ones filled with Direct3D's
  /// (0, 0, 0, 1), since the engine fetches the declared width.
  (gpu.VertexLayout, Uint8List) _inlinePacked(
    S2Shader shader,
    S2InlineGeometry g,
    Set<String> dropped,
  ) {
    final inputs = [
      for (final a in shader.attributes)
        if (!dropped.contains(a.name))
          if (g.registers[a.register] case (final f, final offset))
            (a, f, offset),
    ];
    int width(String type) => switch (type) {
      'float' => 1,
      'vec2' => 2,
      'vec3' => 3,
      _ => 4,
    };
    final stride = inputs.fold(0, (n, x) => n + width(x.$1.type)) * 4;
    final vertices = g.bytes.length ~/ g.stride;
    final src = ByteData.sublistView(g.bytes);
    final out = ByteData(stride * vertices);
    final attrs = <gpu.VertexAttribute>[];
    var at = 0;
    for (final (a, f, offset) in inputs) {
      // Floats, or unsigned normalized bytes (the UI texts' colours).
      final (have, bytes) = switch (f) {
        'R32_FLOAT' => (1, false),
        'R32G32_FLOAT' => (2, false),
        'R32G32B32_FLOAT' => (3, false),
        'R32G32B32A32_FLOAT' => (4, false),
        'R8G8B8A8_UNORM' => (4, true),
        _ => throw UnsupportedError('S2 vertex format $f'),
      };
      final n = width(a.type);
      for (var v = 0; v < vertices; v++) {
        for (var k = 0; k < n; k++) {
          final at0 = v * g.stride + offset;
          final x = k >= have
              ? (k == 3 ? 1.0 : 0.0)
              : bytes
              ? src.getUint8(at0 + k) / 255
              : src.getFloat32(at0 + 4 * k, Endian.little);
          out.setFloat32(v * stride + at + 4 * k, x, Endian.little);
        }
      }
      attrs.add(
        gpu.VertexAttribute(
          name: a.name,
          format: switch (n) {
            1 => gpu.VertexFormat.float32,
            2 => gpu.VertexFormat.float32x2,
            3 => gpu.VertexFormat.float32x3,
            _ => gpu.VertexFormat.float32x4,
          },
          offsetInBytes: at,
        ),
      );
      at += n * 4;
    }
    return (
      gpu.VertexLayout(
        buffers: [gpu.VertexBuffer(strideInBytes: stride, attributes: attrs)],
      ),
      out.buffer.asUint8List(),
    );
  }

  /// A slice texture; one the slice lacks reads zeros, as an unbound
  /// Direct3D 11 view does, and is named once, so the frame still draws.
  gpu.Texture _file(S2FileTexture f, String type) {
    if (assets.hasTexture(f.stem)) return assets.texture(f.stem, srgb: f.srgb);
    if (_failedDraws.add('texture ${f.stem}')) {
      warn?.call('s2: no texture ${f.stem} in the slice; it reads zeros');
    }
    return _constant(
      type.startsWith('u') ? 'R32G32B32A32_UINT' : 'R8G8B8A8_UNORM',
      Uint8List(type.startsWith('u') ? 16 : 4),
      type,
    );
  }

  gpu.Texture _texture(S2TextureRef? ref, String type) => switch (ref) {
    // A plan's file textures are often the same objects frame to frame
    // (the frame builder keeps a draw's textures), so the lookup by name
    // runs once per object.
    final S2FileTexture f => _fileTextures[f] ??= _file(f, type),
    // The exe reads its depth target's stencil through a uint view, which
    // the engine can't make: the runner's copy of it (s2_runner_stencil.dart),
    // or, from a slice without the copy's shaders, a stand-in that reads 0
    // in .y, where the depth reduction reads the stencil, so it finds no
    // drawn pixel and the cascades fit an empty range (a known difference).
    final S2TargetTexture t
        when type.startsWith('u') &&
            s2IsDepth(s2PixelFormat(_specs[t.target]!.format)) =>
      _stencilCopies[t.target] ??
          (_standIns['stencil $type'] ??= _constant(
            'R32_UINT',
            Uint8List.fromList([3, 0, 0, 0]),
            type,
          )),
    final S2TargetTexture t when t.srgb && _srgbCapable(t.target) => _twin(
      t.target,
    ),
    final S2TargetTexture t => _view(t, array: type.contains('Array')),
    // Per texel object and type: the plans reuse their constant textures.
    final S2ConstantTexture c =>
      (_constantObjects[c] ??= {})[type] ??= switch ((c.width, c.height)) {
        (final int w, final int h) => _image(c.format, c.texel, w, h),
        _ => _constant(c.format, c.texel, type),
      },
    _ => _standIns['zero $type'] ??= _constant(
      type.startsWith('u') ? 'R32G32B32A32_UINT' : 'R8G8B8A8_UNORM',
      Uint8List(type.startsWith('u') ? 16 : 4),
      type,
    ),
  };

  /// A view of a target's mips and layers, typed as the shader declares
  /// it ([array]: a 2D array, else a 2D texture of one layer).
  gpu.Texture _view(S2TargetTexture t, {required bool array}) {
    final base =
        targets[t.target] ?? (throw StateError('no target ${t.target}'));
    final spec = _specs[t.target]!;
    if (spec.volume || spec.samples > 1) return base;
    if (t.mip == 0 &&
        t.mips >= spec.mips &&
        t.layer == 0 &&
        t.layers >= spec.layers &&
        array == spec.layers > 1) {
      return base;
    }
    return _views['${t.target}|${t.mip}|${t.mips}|${t.layer}|${t.layers}|$array'] ??=
        base.makeView(
          baseMipLevel: t.mip,
          mipLevelCount: t.mips,
          baseLayer: t.layer,
          layers: t.layers,
          textureType: array
              ? gpu.TextureType.texture2DArray
              : gpu.TextureType.texture2D,
        );
  }

  gpu.Texture _constant(String format, Uint8List texel, String type) {
    final key = '$format|$type|${texel.join(',')}';
    return _constants[key] ??= () {
      final f = s2PixelFormat(format);
      final tt = switch (type) {
        'texture2DArray' || 'utexture2DArray' => gpu.TextureType.texture2DArray,
        'texture3D' || 'utexture3D' => gpu.TextureType.texture3D,
        _ => gpu.TextureType.texture2D,
      };
      final t = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        4,
        4,
        format: f,
        textureType: tt,
        enableRenderTargetUsage: false,
      );
      final px = Uint8List(16 * texel.length);
      for (var i = 0; i < 16; i++) {
        px.setRange(i * texel.length, (i + 1) * texel.length, texel);
      }
      t.overwrite(ByteData.sublistView(px));
      return t;
    }();
  }

  /// A [w] × [h] 2D texture of [texels] (a particle file's property map),
  /// one per texel object (the plans keep each map's object).
  gpu.Texture _image(String format, Uint8List texels, int w, int h) {
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      w,
      h,
      format: s2PixelFormat(format),
      enableRenderTargetUsage: false,
    );
    t.overwrite(ByteData.sublistView(texels));
    return t;
  }

  /// A device buffer with [bytes], for a written buffer the plan never
  /// reads back (the host buffer is not for shader writes).
  gpu.BufferView _inline(Uint8List bytes) {
    final b = _inlineBuffers[bytes] ??= gpu.gpuContext
        .createDeviceBufferWithCopy(
          ByteData.sublistView(bytes.isEmpty ? Uint8List(16) : bytes),
        );
    return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes);
  }

  /// A vertex buffer with [bytes], one per bytes object (the repacked
  /// screen quad is the same object every frame).
  gpu.BufferView _inlineVertex(Uint8List bytes) {
    final b = _vertexBuffers[bytes] ??= gpu.gpuContext
        .createDeviceBufferWithCopy(ByteData.sublistView(bytes));
    return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes);
  }

  /// [bytes] as a draw's vertices or indices: their own device buffer once
  /// the same object comes again in a later frame (the repacked screen
  /// quad), else a view in this frame's uniform ring, so bytes a plan makes
  /// anew each frame (an atlas mip's or a text's quads) take no buffer made
  /// for one frame.
  gpu.BufferView _drawBytes(
    Uint8List bytes,
    S2UniformRing host, {
    required bool vertex,
  }) {
    final own = vertex ? _vertexBuffers[bytes] : _inlineBuffers[bytes];
    final first = _firstRun[bytes];
    if (own != null || (first != null && first != _runs)) {
      return vertex ? _inlineVertex(bytes) : _inline(bytes);
    }
    _firstRun[bytes] ??= _runs;
    return _uniform(host, bytes, bytes.length);
  }

  /// [bytes] for input [input] of dispatch [dispatch]:
  /// [_inline]'s buffer once the same object comes again, else the next of
  /// three buffers kept for that input, overwritten, so an input the plan
  /// makes anew each frame (a skinning palette) reuses its buffers instead
  /// of making one a frame. Three, as for the plan's buffers: two frames on
  /// the GPU at most and one recording. A name that comes twice in a frame
  /// (an agent's casters share their cull's name) keeps the buffer to its
  /// first: an overwrite would change what the first dispatch reads.
  gpu.BufferView _frameInline(String dispatch, String input, Uint8List bytes) {
    if (_inlineBuffers[bytes] != null) return _inline(bytes);
    // By dispatch then input name (the same strings each frame): the
    // skinning's hundreds of palettes a frame each looked up a pair.
    final at = (_inlineSlots[dispatch] ??= {})[input] ??= _InlineSlot();
    if (at.usedIn == _runs) return _inline(bytes);
    at.usedIn = _runs;
    final last = at.last;
    at.last = bytes;
    if (identical(last, bytes)) return _inline(bytes);
    final data = bytes.isEmpty ? Uint8List(16) : bytes;
    var b = at.ring[_frame];
    if (b == null || b.sizeInBytes != data.length) {
      b = at.ring[_frame] = gpu.gpuContext.createDeviceBuffer(
        gpu.StorageMode.hostVisible,
        data.length,
      );
    }
    b.overwrite(ByteData.sublistView(data));
    return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: data.length);
  }

  gpu.Texture _imageView(S2ImageRef i, {required bool array}) {
    final spec = _specs[i.target]!;
    if (spec.volume ||
        (i.mip == 0 &&
            i.layer == 0 &&
            spec.mips == 1 &&
            spec.layers == 1 &&
            !array)) {
      return targets[i.target]!;
    }
    // An array UAV covers the layers from its first one on: the shader
    // picks the layer (the moment blurs write cascade and light layers).
    return _view(
      S2TargetTexture(
        i.target,
        mip: i.mip,
        layer: i.layer,
        layers: array ? spec.layers - i.layer : 1,
      ),
      array: array,
    );
  }

  /// Target [name]'s texels as stored (mip [mip], layer [layer]): copied
  /// to a buffer and back into an RGBA8 texture of the same bytes, whose
  /// image Flutter reads without conversion.
  Future<Uint8List> readTarget(
    String name, {
    int mip = 0,
    int layer = 0,
  }) async {
    final t = targets[name]!;
    final w = t.width >> mip, h = t.height >> mip;
    final bpp = s2TexelBytes(t.format);
    final bytes = w * h * bpp;
    final buf = gpu.gpuContext.createDeviceBuffer(
      gpu.StorageMode.devicePrivate,
      bytes,
    );
    // An RGBA8 texture as wide as the row's bytes / 4.
    final rw = w * bpp ~/ 4;
    final rgba = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      rw,
      h,
      enableRenderTargetUsage: false,
    );
    final cb = gpu.gpuContext.createCommandBuffer();
    _srgbSyncBase(cb, name);
    cb.copyTextureRegionToBuffer(
      t,
      buf,
      x: 0,
      y: 0,
      width: w,
      height: h,
      mipLevel: mip,
      slice: layer,
    );
    cb.copyBufferToTexture(
      gpu.BufferView(buf, offsetInBytes: 0, lengthInBytes: bytes),
      gpu.TextureRegion(rgba),
    );
    final done = Completer<bool>();
    cb.submit(completionCallback: done.complete);
    await done.future;
    final img = rgba.asImage();
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// A dispatch input's per-frame buffers ([S2RunnerResources._frameInline]):
/// the bytes it bound last, the run that bound it, three buffers in turn.
final class _InlineSlot {
  Uint8List? last;
  int usedIn = -1;
  final ring = List<gpu.DeviceBuffer?>.filled(3, null);
}

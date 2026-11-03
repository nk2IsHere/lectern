import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

import 's2_assets.dart';
import 's2_gpu_state.dart';

/// The slice's empty pixel shader, for depth-only draws (Direct3D's draws
/// without a pixel shader; tools/mcsm slice_shaders.dart).
const s2NullPixel = 'mcsm_null';

/// Runs an [S2FramePlan] on the GPU: creates its targets, then each pass in
/// order with the translated shaders bound as the exe binds its own
/// (constant buffers by block, textures and samplers apart, texel buffers),
/// on one command buffer.
class S2FrameRunner {
  S2FrameRunner(this.assets);

  final S2Assets assets;

  /// Problems worth a log line.
  void Function(String)? warn;
  final _failed = <String>{};

  /// Prints each draw as it is recorded (`MCSM_S2_TRACE=1`).
  static final trace = Platform.environment['MCSM_S2_TRACE'] == '1';
  final targets = <String, gpu.Texture>{};
  final _specs = <String, S2TargetSpec>{};
  final _pipelines = <String, gpu.RenderPipeline>{};
  final _constants = <String, gpu.Texture>{};
  final _views = <String, gpu.Texture>{};
  gpu.HostBuffer? _host;

  /// Every shader id [plan] uses.
  static Set<String> shadersOf(S2FramePlan plan) => {
    for (final p in plan.passes)
      ...switch (p) {
        final S2RenderPassPlan r => [
          for (final d in r.draws) ...[d.vertex, d.pixel ?? s2NullPixel],
        ],
        final S2DispatchPlan c => [c.shader],
      },
  };

  void _ensureTargets(S2FramePlan plan) {
    for (final MapEntry(key: name, value: s) in plan.targets.entries) {
      final had = _specs[name];
      if (had != null &&
          had.width == s.width &&
          had.height == s.height &&
          had.format == s.format &&
          had.layers == s.layers &&
          had.mips == s.mips &&
          had.samples == s.samples &&
          had.storage == s.storage &&
          had.volume == s.volume) {
        continue;
      }
      final f = s2PixelFormat(s.format);
      try {
        targets[name] = _create(s, f);
      } catch (e) {
        throw StateError(
          'target $name (${s.width}x${s.height} ${s.format}, ${s.layers} '
          'layers, ${s.mips} mips, ${s.samples} samples'
          '${s.storage ? ', storage' : ''}${s.volume ? ', 3D' : ''}): $e',
        );
      }
      _specs[name] = s;
      _views.removeWhere((k, _) => k.startsWith('$name|'));
    }
  }

  gpu.Texture _create(S2TargetSpec s, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        s.width,
        s.height,
        format: f,
        sampleCount: s.samples,
        textureType: s.samples > 1
            ? gpu.TextureType.texture2DMultisample
            : s.volume
            ? gpu.TextureType.texture3D
            : (s.layers > 1 ? gpu.TextureType.texture2DArray : null),
        layers: s.volume ? 1 : s.layers,
        depth: s.volume ? s.layers : 1,
        mipLevelCount: s.mips,
        enableShaderWriteUsage: s.storage,
        // A 3D texture is only written by compute (the light grid).
        enableRenderTargetUsage: !s.volume,
      );

  /// Records [plan] and submits it; completes when the GPU is done.
  Future<bool> run(S2FramePlan plan) async {
    await assets.loadShaders(shadersOf(plan));
    _ensureTargets(plan);
    final host = _host ??= gpu.gpuContext.createHostBuffer();
    host.reset();
    final cb = gpu.gpuContext.createCommandBuffer();
    for (final p in plan.passes) {
      switch (p) {
        case final S2RenderPassPlan r:
          _render(cb, r, host);
        case final S2DispatchPlan c:
          if (trace) warn?.call('s2 dispatch ${c.name} ${c.shader}');
          _dispatch(cb, c, host);
      }
    }
    final done = Completer<bool>();
    cb.submit(completionCallback: done.complete);
    return done.future;
  }

  void _render(gpu.CommandBuffer cb, S2RenderPassPlan r, gpu.HostBuffer host) {
    final colors = [
      for (final c in r.colors)
        gpu.ColorAttachment(
          texture: targets[c.target]!,
          mipLevel: c.mip,
          slice: c.layer,
          loadAction: c.clear != null
              ? gpu.LoadAction.clear
              : gpu.LoadAction.load,
          clearValue: c.clear == null
              ? null
              : Vector4(c.clear![0], c.clear![1], c.clear![2], c.clear![3]),
        ),
    ];
    // The exe keeps its depth target bound through passes that never test
    // it (post passes read it as a texture meanwhile); Metal's tiles make a
    // texture read while it is also an attachment undefined, so such a pass
    // gets no depth attachment.
    final d = r.draws.any((x) => x.state.depthTest || x.state.depthWrite)
        ? r.depth
        : null;
    final pass = cb.createRenderPass(
      gpu.RenderTarget(
        colorAttachments: colors,
        depthStencilAttachment: d == null
            ? null
            : gpu.DepthStencilAttachment(
                texture: targets[d.target]!,
                mipLevel: d.mip,
                slice: d.layer,
                depthLoadAction: d.clearDepth != null
                    ? gpu.LoadAction.clear
                    : gpu.LoadAction.load,
                depthStoreAction: gpu.StoreAction.store,
                depthClearValue: d.clearDepth ?? 0,
                stencilLoadAction: d.clearStencil != null
                    ? gpu.LoadAction.clear
                    : gpu.LoadAction.load,
                stencilStoreAction: gpu.StoreAction.store,
                stencilClearValue: d.clearStencil ?? 0,
              ),
      ),
    );
    for (final draw in r.draws) {
      if (trace) {
        warn?.call('s2 draw ${draw.label} ${draw.vertex} ${draw.pixel}');
      }
      _draw(pass, draw, host);
    }
  }

  void _draw(gpu.RenderPass pass, S2DrawPlan d, gpu.HostBuffer host) {
    final vs = assets.shader(d.vertex);
    final fs = d.pixel == null ? null : assets.shader(d.pixel!);
    final g = d.geometry;
    return _drawWith(pass, d, host, vs, fs, g);
  }

  void _drawWith(
    gpu.RenderPass pass,
    S2DrawPlan d,
    gpu.HostBuffer host,
    gpu.Shader vs,
    gpu.Shader? fs,
    S2Geometry g,
  ) {
    gpu.VertexLayout? layout;
    List<gpu.DeviceBuffer> slots = const [];
    S2GpuMesh? mesh;
    Uint8List? inlineVertices;
    var geometryKey = '-';
    if (g is S2MeshGeometry) {
      mesh = assets.mesh(g.mesh);
      (layout, slots) = mesh.layoutFor(
        d.vertex,
        assets.index.shaders[d.vertex]!,
      );
      geometryKey = g.mesh;
    } else if (g is S2InlineGeometry) {
      final Uint8List packed;
      (layout, packed) = _inlinePacked(
        assets.index.shaders[d.vertex]!,
        g,
        assets.droppedInputs[d.vertex] ?? const {},
      );
      inlineVertices = packed;
      geometryKey =
          'inline${g.stride}:${g.registers.entries.map((e) => '${e.key}=${e.value}').join(',')}';
    } else {
      layout = const gpu.VertexLayout(buffers: []);
    }
    final key = '${d.vertex}|${d.pixel}|$geometryKey';
    gpu.RenderPipeline pipeline;
    try {
      pipeline = _pipelines[key] ??= gpu.gpuContext.createRenderPipeline(
        vs,
        fs ?? assets.shader(s2NullPixel),
        vertexLayout: layout,
      );
    } on Exception catch (e) {
      // An input the translation declares but the compiled stage dropped
      // (unread, so spirv-opt removed it): leave it out of the layout.
      final m = RegExp(
        r"VertexAttribute name '(\w+)' does not match",
      ).firstMatch('$e');
      if (m == null) rethrow;
      if (!assets.dropInput(d.vertex, m[1]!)) rethrow;
      _drawWith(pass, d, host, vs, fs, g);
      return;
    }
    pass.clearBindings();
    pass.bindPipeline(pipeline);
    final s = d.state;
    pass
      ..setCullMode(s2Cull(s.cull))
      // D3D's front faces wind clockwise unless FrontCounterClockwise; the
      // engine's winding names the opposite sense (Impeller's NDC has y up
      // where D3D's window y runs down), so D3D clockwise is the engine's
      // counter-clockwise (checked against the exe's G-buffer pass).
      ..setWindingOrder(
        s.frontCounterClockwise
            ? gpu.WindingOrder.clockwise
            : gpu.WindingOrder.counterClockwise,
      )
      ..setPrimitiveType(
        s.topology == 'triangleStrip'
            ? gpu.PrimitiveType.triangleStrip
            : gpu.PrimitiveType.triangle,
      )
      ..setDepthWriteEnable(s.depthTest && s.depthWrite)
      ..setDepthCompareOperation(
        s.depthTest ? s2Compare(s.depthFunc) : gpu.CompareFunction.always,
      )
      ..setViewport(
        gpu.Viewport(
          x: d.viewport[0].round(),
          y: d.viewport[1].round(),
          width: d.viewport[2].round(),
          height: d.viewport[3].round(),
          depthRange: gpu.DepthRange(
            zNear: d.viewport.length > 4 ? d.viewport[4] : 0,
            zFar: d.viewport.length > 5 ? d.viewport[5] : 1,
          ),
        ),
      );
    for (var i = 0; i < s.blends.length; i++) {
      final b = s.blends[i];
      pass.setColorBlendEnable(b.enabled, colorAttachmentIndex: i);
      if (b.enabled) {
        pass.setColorBlendEquation(
          gpu.ColorBlendEquation(
            sourceColorBlendFactor: s2BlendFactor(b.color[0]),
            destinationColorBlendFactor: s2BlendFactor(b.color[1]),
            colorBlendOperation: s2BlendOp(b.color[2]),
            sourceAlphaBlendFactor: s2BlendFactor(b.alpha[0]),
            destinationAlphaBlendFactor: s2BlendFactor(b.alpha[1]),
            alphaBlendOperation: s2BlendOp(b.alpha[2]),
          ),
          colorAttachmentIndex: i,
        );
      }
    }
    _bind(pass, vs, d.vertex, d.vertexResources, host);
    if (fs != null) _bind(pass, fs, d.pixel!, d.pixelResources, host);
    if (g is S2MeshGeometry) {
      for (var k = 0; k < slots.length; k++) {
        final b = slots[k];
        pass.bindVertexBuffer(
          gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes),
          slot: k,
        );
      }
      final ib = mesh!.indexBuffers[g.ibuffer];
      pass.bindIndexBuffer(
        gpu.BufferView(
          ib,
          offsetInBytes: g.firstIndex * 2,
          lengthInBytes: g.indexCount * 2,
        ),
        gpu.IndexType.int16,
      );
      pass.drawIndexed(g.indexCount, instanceCount: g.instances);
    } else if (g is S2InlineGeometry) {
      // Own buffers: a vertex or index view at an offset into the host
      // buffer read from its start on this engine.
      pass.bindVertexBuffer(_inlineVertex(inlineVertices!), slot: 0);
      if (g.indices case final idx?) {
        pass.bindIndexBuffer(_inline(idx), gpu.IndexType.int16);
        pass.drawIndexed(g.vertexCount, instanceCount: g.instances);
      } else {
        pass.draw(g.vertexCount, instanceCount: g.instances);
      }
    } else if (g is S2ScreenGeometry) {
      pass.draw(g.vertexCount, instanceCount: g.instances);
    }
  }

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
      final have = switch (f) {
        'R32_FLOAT' => 1,
        'R32G32_FLOAT' => 2,
        'R32G32B32_FLOAT' => 3,
        'R32G32B32A32_FLOAT' => 4,
        _ => throw UnsupportedError('S2 vertex format $f'),
      };
      final n = width(a.type);
      for (var v = 0; v < vertices; v++) {
        for (var k = 0; k < n; k++) {
          final x = k < have
              ? src.getFloat32(v * g.stride + offset + 4 * k, Endian.little)
              : (k == 3 ? 1.0 : 0.0);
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

  void _bind(
    gpu.RenderPass pass,
    gpu.Shader shader,
    String id,
    S2Resources res,
    gpu.HostBuffer host,
  ) {
    final info = assets.index.shaders[id]!;
    for (final b in info.blocks) {
      final bytes = res.blocks[b.name];
      // The declared rows only: the exe's buffers may be longer.
      final want = b.rows * 16;
      final data = Uint8List(want);
      if (bytes != null) {
        data.setRange(0, bytes.length < want ? bytes.length : want, bytes);
      }
      pass.bindUniform(
        shader.getUniformSlot(b.name),
        host.emplace(ByteData.sublistView(data)),
      );
    }
    for (final t in info.textures) {
      final ref = res.textures[t.name];
      if (t.type == 'textureBuffer' || t.type == 'utextureBuffer') {
        final (bytes, format) = switch (ref) {
          final S2BufferTexture b => (b.bytes, b.format),
          _ => (Uint8List(16), 'R32G32B32A32_FLOAT'),
        };
        pass.bindTexelBuffer(
          shader.getTexelBufferSlot(t.name),
          _inline(bytes),
          s2PixelFormat(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        shader.getSeparateTextureSlot(t.name),
        _texture(ref, t.type),
      );
    }
    for (final (slot, comparison) in info.samplers) {
      final s =
          res.samplers[slot] ??
          S2SamplerState(compare: comparison ? 'lessEqual' : null);
      pass.bindSeparateSampler(
        shader.getSeparateSamplerSlot('s$slot'),
        s2Sampler(s),
      );
    }
  }

  gpu.Texture _texture(S2TextureRef? ref, String type) => switch (ref) {
    final S2FileTexture f => assets.texture(f.stem, srgb: f.srgb),
    // The exe reads its depth target's stencil through a uint view, which
    // the engine can't make: the G-buffer's stencil value (3, every opaque
    // draw's reference) stands in (a known difference: sky pixels count).
    final S2TargetTexture t
        when type.startsWith('u') &&
            s2IsDepth(s2PixelFormat(_specs[t.target]!.format)) =>
      _constant('R32_UINT', Uint8List.fromList([3, 0, 0, 0]), type),
    final S2TargetTexture t => _view(t, array: type.contains('Array')),
    final S2ConstantTexture c => _constant(c.format, c.texel, type),
    _ => _constant(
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

  final _computePipelines = <String, gpu.ComputePipeline>{};

  void _dispatch(gpu.CommandBuffer cb, S2DispatchPlan c, gpu.HostBuffer host) {
    final shader = assets.shader(c.shader);
    final info = assets.index.shaders[c.shader]!;
    final pipeline = _computePipelines[c.shader] ??= gpu.gpuContext
        .createComputePipeline(shader);
    final pass = cb.createComputePass()..bindPipeline(pipeline);
    final res = c.resources;
    for (final b in info.blocks) {
      final bytes = res.blocks[b.name];
      final data = Uint8List(b.rows * 16);
      if (bytes != null) {
        data.setRange(
          0,
          bytes.length < data.length ? bytes.length : data.length,
          bytes,
        );
      }
      pass.bindUniform(
        shader.getUniformSlot(b.name),
        host.emplace(ByteData.sublistView(data)),
      );
    }
    for (final t in info.textures) {
      final ref = res.textures[t.name];
      if (t.type == 'textureBuffer' || t.type == 'utextureBuffer') {
        final (bytes, format) = switch (ref) {
          final S2BufferTexture b => (b.bytes, b.format),
          _ => (Uint8List(16), 'R32G32B32A32_FLOAT'),
        };
        pass.bindTexelBuffer(
          shader.getTexelBufferSlot(t.name),
          _inline(bytes),
          s2PixelFormat(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        shader.getSeparateTextureSlot(t.name),
        _texture(ref, t.type),
      );
    }
    for (final (slot, comparison) in info.samplers) {
      final s =
          res.samplers[slot] ??
          S2SamplerState(compare: comparison ? 'lessEqual' : null);
      pass.bindSeparateSampler(
        shader.getSeparateSamplerSlot('s$slot'),
        s2Sampler(s),
      );
    }
    for (final MapEntry(key: name, value: ref) in res.storage.entries) {
      switch (ref) {
        case final S2ImageRef i:
          pass.bindStorageImage(
            shader.getStorageImageSlot(name),
            _imageView(i, array: (info.storage[name] ?? '').contains('Array')),
          );
        case final S2InlineBuffer b when b.format != null:
          pass.bindTexelBuffer(
            shader.getTexelBufferSlot(name),
            _inline(b.bytes),
            s2PixelFormat(b.format!),
          );
        case final S2InlineBuffer b:
          pass.bindStorageBuffer(
            shader.getStorageBufferSlot(name),
            _inline(b.bytes),
          );
      }
    }
    try {
      pass.dispatch(c.groups[0], c.groups[1], c.groups[2]);
    } on Exception catch (e) {
      // Reported once per shader; the frame goes on without its output.
      if (_failed.add(c.shader)) warn?.call('S2 dispatch ${c.shader}: $e');
    }
    pass.barrier();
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

  final _inlineBuffers = Expando<gpu.DeviceBuffer>('S2 inline buffer');

  /// A vertex buffer with [bytes] (a fresh one per draw: the repacked
  /// vertices are made per draw).
  gpu.BufferView _inlineVertex(Uint8List bytes) {
    final b = gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(bytes),
    );
    return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes);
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
    final cb = gpu.gpuContext.createCommandBuffer()
      ..copyTextureRegionToBuffer(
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

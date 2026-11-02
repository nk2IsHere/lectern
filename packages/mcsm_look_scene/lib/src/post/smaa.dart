// S1's SMAA (docs/formats/visual.md "Anti-aliasing"): the shipped PC game's
// default final anti-aliasing (post entry 0x11 at render quality level 0
// with the prefs' "FX anti-aliasing" on and type 0, 0x66c8f0). Three post
// entries after FX_PostColor, last in the frame [EXE 0x66d0f1–0x66d1bd]:
// 15 FX_SMAA_EdgeDetect (the frame → RT38 SMAA_Edges, cleared), 16
// FX_SMAA_BlendWeight (RT38 → RT39 SMAA_Blend, cleared), 17 FX_SMAA_Final
// (the frame + RT39 → the back buffer). RT38/39 are full-size RGBA8
// (0x984a0c, 0x984ab2). The lookups are the game's own smaa_area_lookup
// (160 × 560, DXT5, bilinear) and smaa_search_lookup (66 × 33, L8, point),
// carried in the slice's textures/.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
// ignore: implementation_imports
import 'package:flutter_scene/src/shader_uniform_bindings.dart';
import 'package:vector_math/vector_math.dart' show Vector4;
import '../draw/shared_targets.dart';

/// The SMAA chain as the last render pass of the frame (after the
/// after-tone-mapping effects, so after FX_PostColor as in S1). [enabled]
/// is driven per frame by the player (the prefs, the level and which scene
/// takes the frame's anti-aliasing).
class TtSmaa extends CustomRenderPass {
  TtSmaa._(gpu.ShaderLibrary lib, this._area, this._search)
    : _edges = lib['TtSmaaEdgesFragment']!,
      _weights = lib['TtSmaaWeightsFragment']!,
      _blend = lib['TtSmaaBlendFragment']!;

  /// Loads the shaders and the slice's two lookups; null (with [warn])
  /// when the slice has no `textures/smaa_area_lookup.png` or
  /// `smaa_search_lookup.png` (sliced before the slicer carried them).
  static Future<TtSmaa?> load(
    String slice, {
    void Function(String)? warn,
  }) async {
    final shared = await (_shared[slice] ??= _loadShared(slice));
    if (shared == null) {
      warn?.call(
        'look: the slice has no textures/smaa_area_lookup.png / '
        'smaa_search_lookup.png (sliced before SMAA): no SMAA',
      );
      return null;
    }
    return TtSmaa._(shared.lib, shared.area, shared.search);
  }

  /// The shaders and lookups, loaded once per slice (every scene host has
  /// its own pass and targets).
  static final _shared =
      <
        String,
        Future<({gpu.ShaderLibrary lib, gpu.Texture area, gpu.Texture search})?>
      >{};

  static Future<
    ({gpu.ShaderLibrary lib, gpu.Texture area, gpu.Texture search})?
  >
  _loadShared(String slice) async {
    final area = File('$slice/textures/smaa_area_lookup.png');
    final search = File('$slice/textures/smaa_search_lookup.png');
    if (!area.existsSync() || !search.existsSync()) return null;
    final lib = await gpu.loadShaderLibraryAsync(
      await bundles.resolveShaderBundleKey(
        'tt_smaa',
        package: 'mcsm_look_scene',
      ),
    );
    if (lib == null) throw StateError('TtSmaa: no tt_smaa bundle');
    return (
      lib: lib,
      area: _upload(readRgbaPng(area.readAsBytesSync())),
      search: _upload(readRgbaPng(search.readAsBytesSync())),
    );
  }

  final gpu.Shader _edges, _weights, _blend;
  final gpu.Texture _area, _search;

  @override
  String get name => 'TtSmaa';

  @override
  RenderStage get stage => RenderStage.afterAntiAliasing;

  static gpu.Texture _upload(({int width, int height, Uint8List rgba}) img) {
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      img.width,
      img.height,
      format: gpu.PixelFormat.r8g8b8a8UNormInt,
    );
    t.overwrite(ByteData.sublistView(img.rgba));
    return t;
  }

  static gpu.Texture _target(int w, int h) => gpu.gpuContext.createTexture(
    gpu.StorageMode.devicePrivate,
    w < 1 ? 1 : w,
    h < 1 ? 1 : h,
    format: gpu.PixelFormat.r8g8b8a8UNormInt,
    enableRenderTargetUsage: true,
    enableShaderReadUsage: true,
  );

  gpu.Texture? _edgesRt, _blendRt;
  static final _targets =
      SharedBySize<(int, int), (gpu.Texture, gpu.Texture)>();

  static final gpu.Shader _vertex = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList([
          -1, -1, 1, -1, -1, 1, //
          -1, 1, 1, -1, 1, 1, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );
  static final _linear = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  static final _point = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  void _draw(
    gpu.Texture target,
    gpu.Shader fragment,
    ByteData info,
    Map<String, (gpu.Texture, gpu.SamplerOptions)> textures,
  ) {
    final cb = _run.next(); // mcsm7: one command buffer per run
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(
          texture: target,
          loadAction: gpu.LoadAction.clear,
          clearValue: Vector4.zero(),
        ),
      ),
    );
    pass.bindPipeline(resolvePipeline(_vertex, fragment));
    pass.setColorBlendEnable(false);
    bindVertexBufferCompat(pass, _quad, 6);
    final b = ShaderUniformBindings()..setUniformBlock('SmaaInfo', info);
    for (final MapEntry(:key, value: (t, s)) in textures.entries) {
      b.setTexture(key, t, sampler: s);
    }
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    _run.done(cb);
  }

  final _run = PassRun();

  /// The edges and weights passes for a [w] × [h] frame; returns the
  /// shaders' `SmaaInfo` (c8 = 1/w, 1/h of the pass's target).
  ByteData _edgesAndWeights(gpu.Texture color, int w, int h) {
    // One pair per size for every host (shared_targets.dart).
    final (edges, blend) = _targets.get((
      w,
      h,
    ), () => (_target(w, h), _target(w, h)));
    _edgesRt = edges;
    _blendRt = blend;
    final info = ByteData.sublistView(
      Float32List.fromList([1 / w, 1 / h, w.toDouble(), h.toDouble()]),
    );
    _draw(_edgesRt!, _edges, info, {'input_color': (color, _linear)});
    _draw(_blendRt!, _weights, info, {
      'edges_texture': (_edgesRt!, _linear),
      'area_texture': (_area, _linear),
      'search_texture': (_search, _point),
    });
    return info;
  }

  @override
  void execute(RenderPassContext ctx) {
    final w = ctx.dimensions.width.toInt(), h = ctx.dimensions.height.toInt();
    if (w < 1 || h < 1) return;
    final info = _edgesAndWeights(ctx.currentColor, w, h);
    _run.submit();
    ctx.applyShader(
      _blend,
      textures: {'blend_weights': _blendRt!},
      samplers: {'blend_weights': _linear},
      uniforms: {'SmaaInfo': info},
    );
  }

  /// The whole chain on [color] into [target] (same size, RGBA8), outside
  /// a scene: the tests and the oracle comparison run it on fixed images.
  void runOn(gpu.Texture color, gpu.Texture target) {
    final info = _edgesAndWeights(color, color.width, color.height);
    _draw(target, _blend, info, {
      'input_color': (color, _linear),
      'blend_weights': (_blendRt!, _linear),
    });
    _run.submit();
  }
}

/// Decodes an 8-bit RGBA, non-interlaced PNG (what the slicer writes) to
/// its exact bytes. `dart:ui`'s decoder goes through premultiplied alpha,
/// which would zero the area lookup's red where its alpha is 0.
({int width, int height, Uint8List rgba}) readRgbaPng(Uint8List png) {
  final d = ByteData.sublistView(png);
  var p = 8;
  int? width, height;
  final idat = BytesBuilder(copy: false);
  while (p + 8 <= png.length) {
    final len = d.getUint32(p);
    final type = String.fromCharCodes(png, p + 4, p + 8);
    final body = Uint8List.sublistView(png, p + 8, p + 8 + len);
    if (type == 'IHDR') {
      width = d.getUint32(p + 8);
      height = d.getUint32(p + 12);
      if (body[8] != 8 || body[9] != 6 || body[12] != 0) {
        throw FormatException('readRgbaPng: not 8-bit RGBA non-interlaced');
      }
    } else if (type == 'IDAT') {
      idat.add(body);
    } else if (type == 'IEND') {
      break;
    }
    p += 12 + len;
  }
  final w = width!, h = height!;
  final raw = ZLibDecoder().convert(idat.takeBytes());
  final stride = w * 4;
  final out = Uint8List(stride * h);
  for (var y = 0; y < h; y++) {
    final f = raw[y * (stride + 1)];
    final row = y * (stride + 1) + 1;
    for (var x = 0; x < stride; x++) {
      final v = raw[row + x];
      final a = x >= 4 ? out[y * stride + x - 4] : 0;
      final b = y > 0 ? out[(y - 1) * stride + x] : 0;
      final c = x >= 4 && y > 0 ? out[(y - 1) * stride + x - 4] : 0;
      final pred = switch (f) {
        0 => 0,
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        4 => _paeth(a, b, c),
        _ => throw FormatException('readRgbaPng: filter $f'),
      };
      out[y * stride + x] = (v + pred) & 0xff;
    }
  }
  return (width: w, height: h, rgba: out);
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  return pb <= pc ? b : c;
}

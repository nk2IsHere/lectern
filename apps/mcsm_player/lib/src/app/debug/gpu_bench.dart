// `mcsm_player --gpu-bench`: what one Flutter GPU draw costs on the UI thread
// (perf phase D, docs/superpowers/plans/2026-10-15-perf-d-draw-cost.md).
// Synthetic draws into a small offscreen target, timed on the CPU: the base
// cost of a draw, of each binding the engine re-sends at every draw, of each
// bind call, and of a pipeline switch. Prints a table and exits.
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart' show Scene, baseShaderLibrary;
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart';

/// One timed configuration: [setup] once per pass, [draw] per draw.
class _Case {
  _Case(this.name, this.setup, this.draw);
  final String name;
  final void Function(gpu.RenderPass pass) setup;
  final void Function(gpu.RenderPass pass) draw;
}

/// Runs the benchmark; returns the report lines.
Future<List<String>> runGpuBench({int draws = 2000, int rounds = 7}) async {
  await Scene.initializeStaticResources();
  final lib = await bundles.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey('tt_glow', package: 'mcsm_look_scene'),
  );
  if (lib == null) return ['gpu-bench: no tt_glow bundle'];
  try {
    return _run(lib, draws, rounds);
  } catch (e, st) {
    return ['gpu-bench: $e', '$st'];
  }
}

List<String> _run(bundles.ShaderLibrary lib, int draws, int rounds) {
  // FullscreenVertex: vec2 position → v_uv. Fragments by binding count:
  // rgbm 1 texture; blur 1 texture + 1 block; prepare 2 textures + 1 block;
  // composite 5 textures.
  final vertex =
      (baseShaderLibrary['FullscreenVertex'] as Object) as gpu.Shader;
  final rgbm = lib['TtGlowRgbmFragment']!;
  final blur = lib['TtGlowBlurFragment']!;
  final prepare = lib['TtGlowPrepareFragment']!;
  final composite = lib['TtGlowCompositeFragment']!;
  final ctx = gpu.gpuContext;
  gpu.RenderPipeline pipe(gpu.Shader f) => ctx.createRenderPipeline(vertex, f);
  final pRgbm = pipe(rgbm), pBlur = pipe(blur);
  final pPrepare = pipe(prepare), pComposite = pipe(composite);
  final quad = ctx.createDeviceBufferWithCopy(
    ByteData.sublistView(
      Float32List.fromList([-1, -1, 1, -1, -1, 1, -1, 1, 1, -1, 1, 1]),
    ),
  );
  final vb = gpu.BufferView(quad, offsetInBytes: 0, lengthInBytes: 48);
  final indexBuffer = ctx.createDeviceBufferWithCopy(
    ByteData.sublistView(Uint16List.fromList([0, 1, 2, 3, 4, 5])),
  );
  final ib = gpu.BufferView(indexBuffer, offsetInBytes: 0, lengthInBytes: 12);
  final ubo = ctx.createDeviceBufferWithCopy(ByteData(256));
  final block = gpu.BufferView(ubo, offsetInBytes: 0, lengthInBytes: 16);
  final textures = [
    for (var i = 0; i < 5; i++)
      ctx.createTexture(
        gpu.StorageMode.hostVisible,
        4,
        4,
        format: gpu.PixelFormat.r8g8b8a8UNormInt,
      )..overwrite(ByteData(64)),
  ];
  final sampler = gpu.SamplerOptions();
  final target = ctx.createTexture(
    gpu.StorageMode.devicePrivate,
    64,
    64,
    format: gpu.PixelFormat.r8g8b8a8UNormInt,
    enableRenderTargetUsage: true,
  );

  void tex(gpu.RenderPass p, gpu.Shader s, String name, int i) =>
      p.bindTexture(s.getUniformSlot(name), textures[i], sampler: sampler);
  // Uniform slots resolved once (flutter_scene caches them per shader too).
  final rgbmTex = rgbm.getUniformSlot('scene_color');
  final blurTex = blur.getUniformSlot('source_level');
  final blurInfo = blur.getUniformSlot('GlowBlurInfo');
  final compositeNames = ['rgbm_color', 'level1', 'level2', 'level3', 'level4'];
  final compositeSlots = [
    for (final n in compositeNames) composite.getUniformSlot(n),
  ];
  void bindComposite(gpu.RenderPass p) {
    for (var i = 0; i < 5; i++) {
      p.bindTexture(compositeSlots[i], textures[i], sampler: sampler);
    }
  }

  final cases = <_Case>[
    _Case('draw only, 1 texture bound once', (p) {
      p.bindPipeline(pRgbm);
      p.bindVertexBuffer(vb);
      p.bindTexture(rgbmTex, textures[0], sampler: sampler);
    }, (p) => p.draw(6)),
    _Case('draw only, 5 textures bound once', (p) {
      p.bindPipeline(pComposite);
      p.bindVertexBuffer(vb);
      bindComposite(p);
    }, (p) => p.draw(6)),
    _Case('draw only, 1 texture + 1 block bound once', (p) {
      p.bindPipeline(pBlur);
      p.bindVertexBuffer(vb);
      p.bindTexture(blurTex, textures[0], sampler: sampler);
      p.bindUniform(blurInfo, block);
    }, (p) => p.draw(6)),
    _Case(
      'indexed: bind index buffer + drawIndexed per draw',
      (p) {
        p.bindPipeline(pRgbm);
        p.bindVertexBuffer(vb);
        p.bindTexture(rgbmTex, textures[0], sampler: sampler);
      },
      (p) {
        p.bindIndexBuffer(ib, gpu.IndexType.int16);
        p.drawIndexed(6);
      },
    ),
    _Case(
      'indexed, as flutter_scene calls it (dynamic, try/on)',
      (p) {
        p.bindPipeline(pRgbm);
        p.bindVertexBuffer(vb);
        p.bindTexture(rgbmTex, textures[0], sampler: sampler);
      },
      (p) {
        try {
          (p as dynamic).bindIndexBuffer(ib, gpu.IndexType.int16);
        } on NoSuchMethodError {
          (p as dynamic).bindIndexBuffer(ib, gpu.IndexType.int16, 6);
        }
        try {
          (p as dynamic).drawIndexed(6);
        } on NoSuchMethodError {
          (p as dynamic).draw();
        }
      },
    ),
    _Case(
      '+ vertex buffer per draw (1 texture)',
      (p) {
        p.bindPipeline(pRgbm);
        p.bindTexture(rgbmTex, textures[0], sampler: sampler);
      },
      (p) {
        p.bindVertexBuffer(vb);
        p.draw(6);
      },
    ),
    _Case(
      '+ 1 texture bind per draw',
      (p) {
        p.bindPipeline(pRgbm);
      },
      (p) {
        p.bindVertexBuffer(vb);
        p.bindTexture(rgbmTex, textures[0], sampler: sampler);
        p.draw(6);
      },
    ),
    _Case(
      '+ 5 texture binds per draw',
      (p) {
        p.bindPipeline(pComposite);
      },
      (p) {
        p.bindVertexBuffer(vb);
        bindComposite(p);
        p.draw(6);
      },
    ),
    _Case(
      '+ 5 texture binds per draw, uncached slots',
      (p) {
        p.bindPipeline(pComposite);
      },
      (p) {
        p.bindVertexBuffer(vb);
        for (var i = 0; i < 5; i++) {
          tex(p, composite, compositeNames[i], i);
        }
        p.draw(6);
      },
    ),
    _Case(
      '+ 1 texture + 1 block bind per draw',
      (p) {
        p.bindPipeline(pBlur);
      },
      (p) {
        p.bindVertexBuffer(vb);
        p.bindTexture(blurTex, textures[0], sampler: sampler);
        p.bindUniform(blurInfo, block);
        p.draw(6);
      },
    ),
    _Case(
      '+ clearBindings, 5 texture binds per draw',
      (p) {
        p.bindPipeline(pComposite);
      },
      (p) {
        p.clearBindings();
        p.bindVertexBuffer(vb);
        bindComposite(p);
        p.draw(6);
      },
    ),
    _Case(
      'pipeline switch per draw (rgbm, blur alternating)',
      (p) {
        p.bindVertexBuffer(vb);
        p.bindTexture(rgbmTex, textures[0], sampler: sampler);
        p.bindTexture(blurTex, textures[0], sampler: sampler);
        p.bindUniform(blurInfo, block);
      },
      (p) {
        _flip = !_flip;
        p.bindPipeline(_flip ? pRgbm : pBlur);
        p.draw(6);
      },
    ),
  ];
  // Unused pipelines still compile (warm the library's cache).
  pPrepare.hashCode;
  final lines = <String>[
    'gpu-bench: $draws draws per pass, best of $rounds (µs per draw, CPU)',
  ];
  for (final c in cases) {
    var best = double.infinity;
    for (var r = 0; r < rounds; r++) {
      final cb = ctx.createCommandBuffer();
      final pass = cb.createRenderPass(
        gpu.RenderTarget.singleColor(
          gpu.ColorAttachment(texture: target, clearValue: Vector4.zero()),
        ),
      );
      final sw = Stopwatch()..start();
      c.setup(pass);
      for (var i = 0; i < draws; i++) {
        c.draw(pass);
      }
      final us = sw.elapsedMicroseconds / draws;
      cb.submit();
      if (r > 0 && us < best) best = us;
    }
    lines.add('${best.toStringAsFixed(3).padLeft(8)}  ${c.name}');
  }
  return lines;
}

bool _flip = false;

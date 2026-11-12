import 'dart:typed_data';

import '../../render/constant_block.dart';
import '../../render/frame_plan.dart';
import '../hbao_buffers.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// HBAO's deinterleaved 4 × 4 path (presets 5–7): the linear depth and the
/// G-buffer's normals split into 16 layers, AO per layer, the layers put
/// back together through the atlas, reinterleaved and blurred into
/// [TargetNames.hbao] for the main pass (formats/s2/frame.md "HBAO",
/// "The pass list"). Off when the scene's "HBAO Enabled" is or the
/// settings turn it off; the 1× and 2× paths are not built.
void addHbao(BuildFrame f) {
  final cam = f.cameraState;
  final settings = HbaoSettings.of(f.prefs);
  final blocks = buildBufferHbao(
    HbaoFrame(
      scene: f.source.sceneKeys,
      camera: cam.keys,
      near: cam.near,
      far: cam.far,
      width: f.context.width,
      height: f.context.height,
      prefs: f.prefs,
    ),
    f.index.members[25]!,
  );
  final c = f.context;
  if (settings == null) {
    if (hbaoOn(f)) _hbaoCleared(f);
    return;
  }
  if (blocks.isEmpty) return;
  final d = PostDraws(f);
  final n = settings.layersPerSide;
  final w = c.width, h = c.height;
  // The layers cover the size padded to a multiple of the layer count.
  final pw = w + (w % n == 0 ? 0 : n - w % n);
  final ph = h + (h % n == 0 ? 0 : n - h % n);
  final lw = pw ~/ n, lh = ph ~/ n;
  final down = settings.blurDownsampled ? 2 : 1;
  final bw = w ~/ settings.resolutionDivisor ~/ down;
  final bh = h ~/ settings.resolutionDivisor ~/ down;
  final deinterleave = switch (settings.deinterleaving) {
    1 => 'HBAO_DEINTERLEAVED_2X',
    _ => 'HBAO_DEINTERLEAVED_4X',
  };
  final normals = [if (settings.normals != 0) 'HBAO_RECONSTRUCT_NORMALS'];
  final layers = n * n;
  String layer(String kind, int k, String format) =>
      d.target('hbao$kind$k', lw, lh, format);
  final depth = [
    for (var k = 0; k < layers; k++) layer('Depth', k, 'R32_FLOAT'),
  ];
  final normal = [
    for (var k = 0; k < layers; k++) layer('Normal', k, 'R8G8B8A8_UNORM'),
  ];
  final ao = [
    for (var k = 0; k < layers; k++) layer('Ao', k, 'R8G8B8A8_UNORM'),
  ];
  final atlas = d.target('hbaoAtlas', pw, ph, 'R8G8B8A8_UNORM');
  final full = d.target('hbaoFull', w, h, 'R8G8B8A8_UNORM');
  final blurH = d.target('hbaoBlurH', bw, bh, 'R8G8B8A8_UNORM');
  // The result's size follows the preset's resolution and blur.
  c.targets[TargetNames.hbao] = TargetSpec(bw, bh, 'R8G8B8A8_UNORM');
  var i = 0;
  Map<String, Uint8List> next() => {'BufferHBAO': blocks[i++].block.bytes};
  final group = layers ~/ 4;
  for (var p = 0; p < group; p++) {
    d.draw(
      'hbaoDeinterleaveDepth$p',
      d.program('FX_HBAO_DeinterleaveDepth', [deinterleave]),
      colors: [for (var k = 0; k < 4; k++) PostDraws.cleared(depth[p * 4 + k])],
      blocks: next(),
      textures: {
        'Sampler_sLinearDepthMap': PostDraws.tex(TargetNames.linearDepth),
      },
    );
  }
  for (var p = 0; p < group; p++) {
    d.draw(
      'hbaoDeinterleaveNormals$p',
      d.program('FX_HBAO_DeinterleaveNormals', [deinterleave]),
      colors: [
        for (var k = 0; k < 4; k++) PostDraws.cleared(normal[p * 4 + k]),
      ],
      blocks: next(),
      textures: {'Sampler_sPostInput0': PostDraws.tex(TargetNames.gbuffer)},
    );
  }
  final aoProgram = d.program(blocks[i].effect, [
    ...normals,
    'HBAO_DEINTERLEAVED',
  ]);
  for (var k = 0; k < layers; k++) {
    d.draw(
      'hbaoLayer$k',
      aoProgram,
      colors: [PostDraws.cleared(ao[k])],
      blocks: next(),
      textures: {
        'Sampler_sPostInput0': PostDraws.tex(depth[k]),
        'Sampler_sPostInput1': PostDraws.tex(normal[k]),
      },
    );
  }
  // Every layer draws into its place in the atlas from its own block.
  final atlasProgram = d.program('FX_HBAO_Atlas', [...normals, deinterleave]);
  final pass = atlasProgram == null
      ? null
      : c.renderPass('hbaoAtlas', [PostDraws.cleared(atlas)]);
  for (var k = 0; k < layers; k++) {
    final b = next();
    if (pass == null) continue;
    d.draw(
      'hbaoAtlas$k',
      atlasProgram,
      into: pass,
      blocks: b,
      textures: {'Sampler_sPostInput0': PostDraws.tex(ao[k])},
    );
  }
  d.draw(
    'hbaoReinterleave',
    d.program('FX_HBAO_Reinterleave', [...normals, deinterleave]),
    colors: [PostDraws.cleared(full)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': PostDraws.tex(atlas)},
  );
  d.draw(
    'hbaoBlurH',
    d.program(blocks[i].effect),
    colors: [PostDraws.cleared(blurH)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': PostDraws.tex(full)},
  );
  d.draw(
    'hbaoBlurV',
    d.program(blocks[i].effect),
    colors: [PostDraws.cleared(TargetNames.hbao)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': PostDraws.tex(blurH)},
  );
}

/// Whether the main pass reads HBAO's result this frame: the scene's
/// "HBAO Enabled". With the settings' HBAO off (preset 3) its programs stay
/// the HBAO ones over a target cleared to zero ([_hbaoCleared]), so no
/// program without the HBAO bit is needed.
bool hbaoOn(BuildFrame f) =>
    f.hbaoOn ??= keyBool(f.source.sceneKeys, 'HBAO Enabled', false);

/// HBAO off by the settings: [TargetNames.hbao] cleared to zero and no pass
/// drawing into it. The Mesh effect's term is `min(1 - texel, 1)`, exactly
/// 1 over a zero texel, as the programs without the HBAO bit give it
/// (effects/mesh.glsl `ambientOcclusion`). The target covers the texels
/// that term reads: half size (BufferCamera's sHBAOBufferParams) and one
/// more for the bilinear neighbours.
void _hbaoCleared(BuildFrame f) {
  final c = f.context;
  final w = (c.width + 1) ~/ 2 + 1, h = (c.height + 1) ~/ 2 + 1;
  c.targets[TargetNames.hbao] = TargetSpec(w, h, 'R8G8B8A8_UNORM');
  c.renderPass('hbaoCleared', [PostDraws.cleared(TargetNames.hbao)]);
}

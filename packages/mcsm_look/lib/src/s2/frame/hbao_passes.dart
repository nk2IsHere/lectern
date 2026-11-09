import 'dart:typed_data';

import '../constant_block.dart';
import '../frame_plan.dart';
import '../hbao_buffers.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// HBAO's deinterleaved 4 × 4 path (presets 5–7): the linear depth and the
/// G-buffer's normals split into 16 layers, AO per layer, the layers put
/// back together through the atlas, reinterleaved and blurred into
/// [S2Targets.hbao] for the main pass (formats/s2/frame.md "HBAO",
/// "The pass list"). Off when the scene's "HBAO Enabled" is or the
/// settings turn it off; the 1× and 2× paths are not built.
void s2AddHbao(S2Frame f) {
  final cam = f.cameraState;
  final settings = S2HbaoSettings.of(f.prefs);
  final blocks = buildS2BufferHbao(
    S2HbaoFrame(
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
  if (settings == null || blocks.isEmpty) return;
  final d = S2PostDraws(f);
  final c = f.context;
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
  c.targets[S2Targets.hbao] = S2TargetSpec(bw, bh, 'R8G8B8A8_UNORM');
  var i = 0;
  Map<String, Uint8List> next() => {'BufferHBAO': blocks[i++].block.bytes};
  final group = layers ~/ 4;
  for (var p = 0; p < group; p++) {
    d.draw(
      'hbaoDeinterleaveDepth$p',
      d.program('FX_HBAO_DeinterleaveDepth', [deinterleave]),
      colors: [
        for (var k = 0; k < 4; k++) S2PostDraws.cleared(depth[p * 4 + k]),
      ],
      blocks: next(),
      textures: {
        'Sampler_sLinearDepthMap': S2PostDraws.tex(S2Targets.linearDepth),
      },
    );
  }
  for (var p = 0; p < group; p++) {
    d.draw(
      'hbaoDeinterleaveNormals$p',
      d.program('FX_HBAO_DeinterleaveNormals', [deinterleave]),
      colors: [
        for (var k = 0; k < 4; k++) S2PostDraws.cleared(normal[p * 4 + k]),
      ],
      blocks: next(),
      textures: {'Sampler_sPostInput0': S2PostDraws.tex(S2Targets.gbuffer)},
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
      colors: [S2PostDraws.cleared(ao[k])],
      blocks: next(),
      textures: {
        'Sampler_sPostInput0': S2PostDraws.tex(depth[k]),
        'Sampler_sPostInput1': S2PostDraws.tex(normal[k]),
      },
    );
  }
  // Every layer draws into its place in the atlas from its own block.
  final atlasProgram = d.program('FX_HBAO_Atlas', [...normals, deinterleave]);
  final pass = atlasProgram == null
      ? null
      : c.renderPass('hbaoAtlas', [S2PostDraws.cleared(atlas)]);
  for (var k = 0; k < layers; k++) {
    final b = next();
    if (pass == null) continue;
    d.draw(
      'hbaoAtlas$k',
      atlasProgram,
      into: pass,
      blocks: b,
      textures: {'Sampler_sPostInput0': S2PostDraws.tex(ao[k])},
    );
  }
  d.draw(
    'hbaoReinterleave',
    d.program('FX_HBAO_Reinterleave', [...normals, deinterleave]),
    colors: [S2PostDraws.cleared(full)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': S2PostDraws.tex(atlas)},
  );
  d.draw(
    'hbaoBlurH',
    d.program(blocks[i].effect),
    colors: [S2PostDraws.cleared(blurH)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': S2PostDraws.tex(full)},
  );
  d.draw(
    'hbaoBlurV',
    d.program(blocks[i].effect),
    colors: [S2PostDraws.cleared(S2Targets.hbao)],
    blocks: next(),
    textures: {'Sampler_sPostInput0': S2PostDraws.tex(blurH)},
  );
}

/// Whether HBAO draws this frame (the main pass binds its result only
/// then).
bool s2HbaoOn(S2Frame f) => _hbaoOn[f] ??=
    S2HbaoSettings.of(f.prefs) != null &&
    s2Bool(f.source.sceneKeys, 'HBAO Enabled', false);

/// [s2HbaoOn] per frame: every mesh draw's program asks it.
final _hbaoOn = Expando<bool>('s2 hbao on');

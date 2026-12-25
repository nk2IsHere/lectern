import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../buffers/hbao_buffers.dart';
import '../constant_block.dart';
import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'post_draws.dart';
import 'view_occlusion.dart';

/// HBAO's deinterleaved 4 × 4 path (presets 5–7): the linear depth and the
/// G-buffer's normals split into 16 layers, AO per layer, the layers put
/// back together through the atlas, reinterleaved and blurred into
/// [TargetNames.hbao] for the main pass (formats/s2/frame.md "HBAO",
/// "The pass list"). Off when the scene's "HBAO Enabled" is or the
/// settings turn it off; the 1× and 2× paths are not built. With
/// RenderPrefs.hbaoWork 2 the whole chain runs as for a view of half the
/// size, its deinterleave taking every second pixel of the full-size
/// linear depth and normals; the main pass finds the smaller result by
/// BufferCamera's sHBAOBufferParams. The surfaces of a look take an occlusion
/// of their own ([addViewOcclusion]).
void addHbao(BuildFrame f) {
  final cam = f.cameraState;
  final settings = HbaoSettings.of(f.prefs);
  final c = f.context;
  // The size the AO works at: the view's, or half of it (rounded up),
  // every pass below as for a view of that size.
  final work = f.prefs.hbaoWorkDivisor;
  final w = (c.width + work - 1) ~/ work, h = (c.height + work - 1) ~/ work;
  final blocks = buildBufferHbao(
    HbaoFrame(
      scene: f.source.sceneKeys,
      camera: cam.keys,
      near: cam.near,
      far: cam.far,
      width: w,
      height: h,
      prefs: f.prefs,
      halved: work == 2,
    ),
    f.index.members[25]!,
  );
  if (settings == null) {
    if (hbaoOn(f)) _hbaoCleared(f);
    return;
  }
  if (f.surfaces != null && hbaoOn(f)) {
    final light = f.builder.surfaceLight;
    final none =
        light != null && light.occlusion <= 0 && light.skinOcclusion <= 0;
    return none ? _hbaoCleared(f) : addViewOcclusion(f);
  }
  if (blocks.isEmpty) return;
  final d = PostDraws(f);
  final k = _HbaoKey(f.index, settings, w, h);
  final shape = _shape != null && _shape!.key.same(k)
      ? _shape!
      : (_shape = _HbaoShape(k));
  for (var t = 0; t < shape.targets.length; t++) {
    final (name, spec) = shape.targets[t];
    c.target(name, spec);
  }
  // The result's size follows the preset's resolution and blur.
  c.targets[TargetNames.hbao] = shape.result;
  var i = 0;
  // One map refilled per draw: a draw copies what it keeps.
  Map<String, Uint8List> next() =>
      _blocks..['BufferHBAO'] = blocks[i++].block.bytes;
  final layers = shape.layers, group = layers ~/ 4;
  for (var p = 0; p < group; p++) {
    d.effect(
      shape.depthNames[p],
      shape.depthProgram,
      'FX_HBAO_DeinterleaveDepth',
      features: shape.deinterleave,
      colors: shape.depthColors[p],
      blocks: next(),
      textures: _linearDepth,
    );
  }
  for (var p = 0; p < group; p++) {
    d.effect(
      shape.normalNames[p],
      shape.normalProgram,
      'FX_HBAO_DeinterleaveNormals',
      features: shape.deinterleave,
      colors: shape.normalColors[p],
      blocks: next(),
      textures: _gbuffer,
    );
  }
  // Each layer's AO straight into its cell of the atlas, in one pass: the
  // exe draws a layer into a target of its own and FX_HBAO_Atlas copies it
  // to that cell texel for texel, 32 passes for the same atlas (perf: a
  // pass's own cost was a third of a layer's 0.07 ms at 3600 x 2025).
  final aoEffect = blocks[i].effect;
  final aoProgram = shape.aoProgram(aoEffect);
  final atlas = c.renderPass('hbaoAtlas', shape.atlasColors);
  for (var k = 0; k < layers; k++) {
    final b = next();
    d.effect(
      shape.layerNames[k],
      aoProgram,
      aoEffect,
      features: shape.aoFeatures,
      into: atlas,
      viewport: shape.layerViewports[k],
      blocks: b,
      textures: shape.layerTextures[k],
    );
  }
  // The copies' blocks go unused.
  i += layers;
  d.effect(
    'hbaoReinterleave',
    shape.reinterleaveProgram,
    'FX_HBAO_Reinterleave',
    features: shape.withNormals,
    colors: shape.fullColors,
    blocks: next(),
    textures: shape.fullInput,
  );
  d.effect(
    'hbaoBlurH',
    _blurProgram(blocks[i].effect),
    blocks[i].effect,
    colors: shape.blurHColors,
    blocks: next(),
    textures: shape.blurHInput,
  );
  d.effect(
    'hbaoBlurV',
    _blurProgram(blocks[i].effect),
    blocks[i].effect,
    colors: shape.resultColors,
    blocks: next(),
    textures: shape.blurVInput,
  );
}

final _blocks = <String, Uint8List>{};
final _linearDepth = {
  'Sampler_sLinearDepthMap': PostDraws.tex(TargetNames.linearDepth),
};
final _gbuffer = {'Sampler_sPostInput0': PostDraws.tex(TargetNames.gbuffer)};

/// What HBAO's passes are made of for one slice, settings and size.
final class _HbaoKey {
  _HbaoKey(this.index, this.settings, this.w, this.h);
  final Object index;
  final HbaoSettings settings;
  final int w, h;

  bool same(_HbaoKey o) =>
      identical(index, o.index) &&
      w == o.w &&
      h == o.h &&
      settings.layersPerSide == o.settings.layersPerSide &&
      settings.blurDownsampled == o.settings.blurDownsampled &&
      settings.resolutionDivisor == o.settings.resolutionDivisor &&
      settings.deinterleaving == o.settings.deinterleaving &&
      settings.normals == o.settings.normals;
}

_HbaoShape? _shape;

/// HBAO's names, targets, attachments, texture maps and programs, made
/// once per [_HbaoKey] (perf: some 200 strings, lists and maps a frame,
/// the same each frame). Nothing here is written after it is made.
final class _HbaoShape {
  _HbaoShape(this.key) {
    final settings = key.settings, w = key.w, h = key.h;
    final n = settings.layersPerSide;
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
    layers = n * n;
    String layer(String kind, int k, String format) =>
        _target('hbao$kind$k', lw, lh, format);
    final depth = [
      for (var k = 0; k < layers; k++) layer('Depth', k, 'R32_FLOAT'),
    ];
    final normal = [
      for (var k = 0; k < layers; k++) layer('Normal', k, 'R8G8B8A8_UNORM'),
    ];
    final atlas = _target('hbaoAtlas', pw, ph, 'R8G8B8A8_UNORM');
    final full = _target('hbaoFull', w, h, 'R8G8B8A8_UNORM');
    final blurH = _target('hbaoBlurH', bw, bh, 'R8G8B8A8_UNORM');
    result = TargetSpec(bw, bh, 'R8G8B8A8_UNORM');
    final group = layers ~/ 4;
    depthNames = [for (var p = 0; p < group; p++) 'hbaoDeinterleaveDepth$p'];
    normalNames = [for (var p = 0; p < group; p++) 'hbaoDeinterleaveNormals$p'];
    layerNames = [for (var k = 0; k < layers; k++) 'hbaoLayer$k'];
    List<Attachment> four(List<String> of, int p) => List.unmodifiable([
      for (var k = 0; k < 4; k++) PostDraws.cleared(of[p * 4 + k]),
    ]);
    depthColors = [for (var p = 0; p < group; p++) four(depth, p)];
    normalColors = [for (var p = 0; p < group; p++) four(normal, p)];
    // Layer k's cell of the atlas, as the exe's copy places it
    // (hbao_buffers.dart sLayerOffset).
    layerViewports = [
      for (var k = 0; k < layers; k++)
        List.unmodifiable([
          (((k & 1) + ((k >> 1) & 2)) * lw).toDouble(),
          ((((k >> 2) & ~1) + ((k >> 1) & 1)) * lh).toDouble(),
          lw.toDouble(),
          lh.toDouble(),
          0.0,
          1.0,
        ]),
    ];
    layerTextures = [
      for (var k = 0; k < layers; k++)
        {
          'Sampler_sPostInput0': PostDraws.tex(depth[k]),
          'Sampler_sPostInput1': PostDraws.tex(normal[k]),
        },
    ];
    atlasColors = List.unmodifiable([PostDraws.cleared(atlas)]);
    fullColors = List.unmodifiable([PostDraws.cleared(full)]);
    blurHColors = List.unmodifiable([PostDraws.cleared(blurH)]);
    resultColors = List.unmodifiable([PostDraws.cleared(TargetNames.hbao)]);
    fullInput = {'Sampler_sPostInput0': PostDraws.tex(atlas)};
    blurHInput = {'Sampler_sPostInput0': PostDraws.tex(full)};
    blurVInput = {'Sampler_sPostInput0': PostDraws.tex(blurH)};
    this.deinterleave = List.unmodifiable([deinterleave]);
    withNormals = List.unmodifiable([...normals, deinterleave]);
    aoFeatures = List.unmodifiable([...normals, 'HBAO_DEINTERLEAVED']);
    // DEINTERLEAVE 1 is a cell of 2 pixels a side, 2 one of 4.
    final cells = [settings.deinterleaving == 1 ? 1 : 2];
    depthProgram = _deinterleaveDepth.program(const [], cells);
    normalProgram = _deinterleaveNormals.program(const [0], cells);
    reinterleaveProgram = _reinterleave.program(const [], cells);
    _normals = normals.isEmpty ? 0 : 1;
  }

  final _HbaoKey key;
  late final int layers;
  final targets = <(String, TargetSpec)>[];
  late final TargetSpec result;
  late final List<String> depthNames, normalNames, layerNames;
  late final List<List<Attachment>> depthColors, normalColors;
  late final List<List<double>> layerViewports;
  late final List<Attachment> atlasColors, fullColors, blurHColors;
  late final List<Attachment> resultColors;
  late final List<Map<String, TextureRef>> layerTextures;
  late final Map<String, TextureRef> fullInput, blurHInput, blurVInput;
  late final List<String> deinterleave, withNormals, aoFeatures;

  String _target(String name, int w, int h, String format) {
    targets.add((name, TargetSpec(w, h, format)));
    return name;
  }

  late final EffectProgram depthProgram, normalProgram, reinterleaveProgram;
  late final int _normals;
  final _aoPrograms = <String, EffectProgram>{};

  /// The occlusion's program for Minecraft2.exe's effect [exe], one of
  /// FX_HBAOLowestQuality to FX_HBAOHighestQuality, deinterleaved and with
  /// the normals rebuilt where the settings ask.
  EffectProgram aoProgram(String exe) =>
      _aoPrograms[exe] ??= _ao.program([1, _normals], [_aoQuality[exe]!]);
}

final _deinterleaveDepth = EffectForms(effectTable['hbao/deinterleave_depth']!);
final _deinterleaveNormals = EffectForms(
  effectTable['hbao/deinterleave_normals']!,
);
final _reinterleave = EffectForms(effectTable['hbao/reinterleave']!);
final _ao = EffectForms(effectTable['hbao/ao']!);
final _blur = EffectForms(effectTable['hbao/blur']!);

/// The occlusion's QUALITY by Minecraft2.exe's effect.
const _aoQuality = {
  'FX_HBAOLowestQuality': 0,
  'FX_HBAOLowQuality': 1,
  'FX_HBAOMediumQuality': 2,
  'FX_HBAOHighQuality': 3,
  'FX_HBAOHighestQuality': 4,
};

final _blurs = <String, EffectProgram>{};

/// The blur's program for Minecraft2.exe's effect [exe], one of
/// FX_HBAOBlurHorizontalNarrow to FX_HBAOBlurVerticalExtraWide: VERTICAL,
/// and WIDTH 0 to 3 for medium, narrow, wide and extra wide.
EffectProgram _blurProgram(String exe) =>
    _blurs[exe] ??= _blur.program(const [], [
      exe.startsWith('FX_HBAOBlurVertical') ? 1 : 0,
      exe.endsWith('ExtraWide')
          ? 3
          : exe.endsWith('Wide')
          ? 2
          : exe.endsWith('Narrow')
          ? 1
          : 0,
    ]);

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

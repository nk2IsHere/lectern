import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'mesh_passes.dart' show alphaMeshDepth;
import 'post_draws.dart';
import 'post_rules.dart';
import 'screen_quads.dart';

/// The engine's transparent black default texture, which the depth of
/// field binds for the alpha meshes' linear depth no pass here writes
/// [ORACLE2 A2 capture].
final _black = ConstantTexture('R8G8B8A8_UNORM', Uint8List(4));

/// The depth of field's reach map: its draws with what they bind, the same
/// every frame.
class _ReachMap {
  static const _near4Target = 'dofNear4',
      _near16Target = 'dofNear16',
      reachTarget = 'dofReach';
  static final _near4Colors = [PostDraws.cleared(_near4Target)];
  static final _near16Colors = [PostDraws.cleared(_near16Target)];
  static final _reachColors = [PostDraws.cleared(reachTarget)];
  static final _near4Textures = <String, TextureRef>{};
  static final _near16Textures = <String, TextureRef>{
    'Mcsm_DofSource': PostDraws.tex(_near4Target),
  };
  static final _reachTextures = <String, TextureRef>{
    'Mcsm_DofNear': PostDraws.tex(_near16Target),
  };
  static final _nearForms = EffectForms(effectTable['post/dof_near']!);
  static final _near4 = _nearForms.program();
  static final _near16 = _nearForms.program(const [1]);
  static final _reach = EffectForms(effectTable['post/dof_reach']!).program();

  /// Draws the reach map of the blurs' input [half] ([fw] x [fh]) into
  /// [reachTarget]: near pixels by blocks of 4 x 4 texels, then by tiles
  /// of 16 x 16, then each tile's reach ([blocks]: the blurs' BufferPost).
  static void draw(
    PostDraws d,
    TargetTexture half,
    int fw,
    int fh,
    Map<String, Uint8List> blocks,
  ) {
    const format = 'R8G8B8A8_UNORM';
    final qw = (fw + 3) >> 2, qh = (fh + 3) >> 2;
    final tw = (qw + 3) >> 2, th = (qh + 3) >> 2;
    d.target(_near4Target, qw, qh, format);
    d.effect(
      _near4Target,
      _near4,
      _blurRowsExe,
      colors: _near4Colors,
      textures: _near4Textures..['Mcsm_DofSource'] = half,
    );
    d.target(_near16Target, tw, th, format);
    d.effect(
      _near16Target,
      _near16,
      _blurRowsExe,
      colors: _near16Colors,
      textures: _near16Textures,
    );
    d.target(reachTarget, tw, th, format);
    d.effect(
      reachTarget,
      _reach,
      _blurRowsExe,
      colors: _reachColors,
      blocks: blocks,
      textures: _reachTextures,
    );
  }
}

const _blurRowsExe = 'FX_DepthOfFieldBlurH1x',
    _blurColumnsExe = 'FX_DepthOfFieldBlurV1x';
final _blurRows = EffectForms(effectTable['post/dof_blur_rows']!).program();
final _blurColumns = EffectForms(
  effectTable['post/dof_blur_columns']!,
).program();
final _dofHalf = EffectForms(effectTable['post/dof_half']!).program();
const _prepareExe = 'FX_NewDepthOfFieldPrepareAndMerge';

/// FX_NewDepthOfFieldPrepareAndMerge at full size, the half-size copy, and
/// the near and far blurs together (the MRT path); fills [textures] with
/// what FX_PostColor reads.
///
/// The blurs are ours: the game's arithmetic over the taps that can
/// count. The game's program takes every tap of the
/// largest blur's width at every pixel (61 texels a pixel and pass on a
/// 3600-wide view, 3.5 ms of GPU in a shot with 4 % of it out of focus);
/// most add exactly zero. A reach map (16 x 16 texel tiles: is a near
/// pixel within the near radius) and the pixel's own circle of confusion
/// tell which.
void depthOfField(
  BuildFrame f,
  PostDraws d,
  PostChoice choice,
  String colour,
  Map<String, TextureRef> textures,
  Uint8List postFull,
  Uint8List postHalf,
) {
  final c = f.context;
  final camHalf = d.camera(c.width ~/ 2, c.height ~/ 2);
  final w = c.width, h = c.height;
  final fw = (w * choice.dofFraction).floor();
  final fh = (h * choice.dofFraction).floor();
  final full = d.target('dofFull', w, h, 'R16G16B16A16_FLOAT');
  // Through our prepare program (dof_prepare.frag), with the merge of the
  // transparent layer and the samplers FX_NewDepthOfFieldPrepareAndMerge's
  // records give.
  c
      .renderPass('dofPrepare', [PostDraws.cleared(full)])
      .draws
      .add(_prepareDraw(f, d, colour, postFull));
  final half = d.target('dofHalf', fw, fh, 'R16G16B16A16_FLOAT');
  d.effect(
    'dofHalf',
    _dofHalf,
    'FX_NewDepthOfFieldPrepareHalf',
    colors: [PostDraws.cleared(half)],
    // Its pixel shader is byte-identical to FX_HBAO_Atlas's, which the
    // capture names (DXVK keeps one module per hash), but its binding
    // table reads parameter 70, NewDepthOfField. [ORACLE2 ep201 Treasure
    // Room Intro]
    textures: {'Sampler_NewDepthOfField': PostDraws.tex(full)},
  );
  final nearH = d.target('dofNearH', fw, fh, 'R16G16B16A16_FLOAT');
  final farH = d.target('dofFarH', fw, fh, 'R16G16B16A16_FLOAT');
  final halfBlocks = {'BufferCamera': camHalf, 'BufferPost': postHalf};
  _ReachMap.draw(d, PostDraws.tex(half), fw, fh, halfBlocks);
  final reachMap = PostDraws.tex(_ReachMap.reachTarget);
  d.effect(
    'dofBlurH',
    _blurRows,
    _blurRowsExe,
    colors: [PostDraws.cleared(nearH), PostDraws.cleared(farH)],
    blocks: halfBlocks,
    textures: {
      'Sampler_NewDepthOfFieldHalf': PostDraws.tex(half),
      'Mcsm_DofReach': reachMap,
    },
  );
  final nearV = d.target('dofNearV', fw, fh, 'R16G16B16A16_FLOAT');
  final farV = d.target('dofFarV', fw, fh, 'R16G16B16A16_FLOAT');
  d.effect(
    'dofBlurV',
    _blurColumns,
    _blurColumnsExe,
    colors: [PostDraws.cleared(nearV), PostDraws.cleared(farV)],
    blocks: halfBlocks,
    textures: {
      'Sampler_NewDofNearH': PostDraws.tex(nearH),
      'Sampler_NewDofFarH1x': PostDraws.tex(farH),
      'Mcsm_DofReach': reachMap,
    },
  );
  textures
    ..['Sampler_NewDepthOfField'] = PostDraws.tex(full)
    ..['Sampler_NewDofNearV'] = PostDraws.tex(nearV)
    ..['Sampler_NewDofFarV1x'] = PostDraws.tex(farV);
}

/// The depth of field's prepare through our program over [colour]: last
/// frame's draw while its BufferPost bytes, exposure, program and inputs
/// are last frame's, else one made anew and kept.
DrawPlan _prepareDraw(
  BuildFrame f,
  PostDraws d,
  String colour,
  Uint8List post,
) {
  final exposedAt = f.index.members[0]!['sBufferToExposedColor']!.offset;
  // alloc: a view of the frame's camera block, for its exposure scale
  final exposed = Float32List.sublistView(f.camera)[exposedAt];
  final layer = alphaMeshDepth(f);
  final m = _prepared;
  if (m != null &&
      identical(m.post, post) &&
      m.exposed == exposed &&
      m.colour == colour &&
      m.layer == layer &&
      m.width == f.context.width &&
      m.height == f.context.height) {
    f.context.screens?.giveAgain(m.draw, f.context.frameBlocks);
    return m.draw;
  }
  return _makePrepareDraw(f, d, colour, post, exposed, layer);
}

// alloc-cold: a prepare draw whose inputs changed.
DrawPlan _makePrepareDraw(
  BuildFrame f,
  PostDraws d,
  String colour,
  Uint8List post,
  double exposed,
  String? layer,
) {
  final c = f.context;
  final p = Float32List.sublistView(post);
  final members = f.index.members[13]!;
  double m(String name) => switch (members[name]) {
    final b? => p[b.offset],
    null => 0,
  };
  final source = PostDraws.tex(colour);
  final depth = PostDraws.tex(TargetNames.linearDepth);
  final TextureRef over = layer == null ? _black : PostDraws.tex(layer);
  final block = Float32List.fromList([
    m('sDofNearBlurryPlaneZ'), m('sDofNearSharpPlaneZ'), //
    m('sDofFarSharpPlaneZ'), m('sDofFarBlurryPlaneZ'),
    m('sDofNearScale'), m('sDofFarScale'), 0, 0,
    m('sZRange'), m('sZNearClip'), m('sForceLinearDepthOffset'), 1,
    exposed, 0, 0, 0,
  ]).buffer.asUint8List();
  final made = fullScreenDraw(
    label: 'dofPrepare',
    pixel: dofPrepareProgram,
    blocks: {'FrameDofPrepare': block},
    textures: {'source': source, 'linearDepth': depth, 'layerDepth': over},
    samplers: {
      0: d.samplerOfExe(_prepareExe, const [], 'Sampler_sPostInput0', source),
      1: d.samplerOfExe(
        _prepareExe,
        const [],
        'Sampler_sLinearDepthMap',
        depth,
      ),
      2: d.samplerOfExe(
        _prepareExe,
        const [],
        'Sampler_sAlphaMeshLinearDepth',
        over,
      ),
    },
    width: c.width,
    height: c.height,
  );
  final draw = c.screens?.kept('dofPrepare', 0, made, c.frameBlocks) ?? made;
  _prepared = (
    post: post,
    exposed: exposed,
    colour: colour,
    layer: layer,
    width: c.width,
    height: c.height,
    draw: draw,
  );
  return draw;
}

/// The last prepare draw and what it was made from ([_prepareDraw]).
({
  Uint8List post,
  double exposed,
  String colour,
  String? layer,
  int width,
  int height,
  DrawPlan draw,
})?
_prepared;

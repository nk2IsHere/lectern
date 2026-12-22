import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../../post/extended_range.dart' show extendedFramePost;
import '../buffers/post_buffers.dart';
import '../constant_block.dart';
import '../tables/effect_table.g.dart';
import 'effect_look.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'post_color_draws.dart';
import 'post_dof.dart';
import 'post_draws.dart';
import 'post_rules.dart';
import 'screen_quads.dart';
import 'ui_cursor.dart';
import 'ui_passes.dart';
import 'ui_screen_overlays.dart';
import 'upscale_pass.dart';
import 'world_text.dart';

export 'depth_passes.dart';
export 'hbao_passes.dart';

/// Each builder's motion blur gate: the camera it last saw (MotionBlurGate).
final _blurGates = Expando<MotionBlurGate>('s2 motion blur gate');

/// The radial blur's half-size target (addPost), and its draw's
/// attachments, blocks and textures, refilled each frame it draws.
const radialTarget = 'hdrRadial';
// alloc: once
final _radialColors = [PostDraws.cleared(radialTarget)];
// alloc: once
final _finalColors = [PostDraws.cleared(TargetNames.backbuffer, srgb: true)];

/// The glow chain's names, attachments and inputs, which hold from frame to
/// frame. The chain is the prepare pass at half size, three blur pairs that
/// each read the pass before and the composite of the blurred levels over
/// the scene.
const _glowRows = ['glowH0', 'glowH1', 'glowH2'];
const _glowColumns = ['glowV0', 'glowV1', 'glowV2'];
// alloc: once
final _glowPrepareColors = [PostDraws.cleared('glowPrepare')];
// alloc: once
final _glowRowColors = [
  for (final t in _glowRows) [PostDraws.cleared(t)],
];
// alloc: once
final _glowColumnColors = [
  for (final t in _glowColumns) [PostDraws.cleared(t)],
];
// alloc: once
final _glowRowInputs = [
  for (final t in ['glowPrepare', ..._glowColumns.take(2)])
    {'Sampler_sPostInput0': PostDraws.tex(t)},
];
// alloc: once
final _glowColumnInputs = [
  for (final t in _glowRows) {'Sampler_sPostInput0': PostDraws.tex(t)},
];
// alloc: once
final _glowColors = [PostDraws.cleared('hdrGlow')];
// alloc: once
final _glowInputs = {
  'Sampler_sPostInput0': PostDraws.tex(TargetNames.hdr),
  'Sampler_sPostInput1': PostDraws.tex('glowPrepare'),
  for (var k = 0; k < 3; k++)
    'Sampler_sPostInput${k + 2}': PostDraws.tex(_glowColumns[k]),
};

/// The glow passes' blocks and the prepare pass's textures, refilled each
/// frame.
final class _GlowMaps {
  final prepareBlocks = <String, Uint8List>{};
  final prepareTextures = <String, TextureRef>{
    'Sampler_sPostInput0': PostDraws.tex(TargetNames.hdr),
  };
  final blurBlocks = [for (var k = 0; k < 3; k++) <String, Uint8List>{}];
  final glowBlocks = <String, Uint8List>{};
}

// alloc: once
final _glowMaps = _GlowMaps();

/// The final resolve's depth, kept while its target is the same.
Attachment? _finalDepth;
// alloc: once
final _radialBlocks = <String, Uint8List>{};
// alloc: once
final _radialTextures = <String, TextureRef>{};
// alloc: once
final _radialInput = PostDraws.tex(radialTarget);

/// The frame's post choice, its motion blur gated by the camera's motion
/// since the last frame the builder saw (MotionBlurGate); asked once a
/// frame, before the main pass.
PostChoice postChoiceFor(BuildFrame f) {
  final cam = f.cameraState;
  // alloc: once per builder
  final gate = _blurGates[f.memory] ??= MotionBlurGate();
  return PostChoice.of(
    f.source.sceneKeys,
    cam.keys,
    f.prefs,
    motionAllowed: gate.allow(
      cam.agent,
      cam.keys,
      cam.position,
      cam.rotation,
      f.source.step,
    ),
  );
}

/// The glow over the scene's colour. It takes the bright parts at half size
/// through three Gaussian pairs. Returns the target of the composite.
String _addGlow(BuildFrame f, PostDraws d, Uint8List postHalf) {
  final w = f.context.width, h = f.context.height, hw = w ~/ 2, hh = h ~/ 2;
  final camFull = f.camera, camHalf = d.camera(hw, hh);
  d.target('glowPrepare', hw, hh, 'R8G8B8A8_UNORM');
  final g = _glowMaps;
  d.effect(
    'glowPrepare',
    _glowPrepare,
    'FX_GlowPrepare',
    colors: _glowPrepareColors,
    blocks: g.prepareBlocks
      ..['BufferCamera'] = camHalf
      ..['BufferPost'] = postHalf,
    textures: g.prepareTextures
      ..['Sampler_sPostInput1'] = PostDraws.tex(f.glowMask),
  );
  // The three blur pairs at halving sizes, each pass reading the one before.
  for (var k = 0, gw = hw ~/ 2, gh = hh ~/ 2; k < 3; k++, gw ~/= 2, gh ~/= 2) {
    final camK = g.blurBlocks[k]..['BufferCamera'] = d.camera(gw, gh);
    d.target(_glowRows[k], gw, gh, 'R8G8B8A8_UNORM');
    d.target(_glowColumns[k], gw, gh, 'R8G8B8A8_UNORM');
    d
      ..effect(
        _glowRows[k],
        _gaussianRows,
        'FX_GaussianBlur',
        colors: _glowRowColors[k],
        blocks: camK,
        textures: _glowRowInputs[k],
      )
      ..effect(
        _glowColumns[k],
        _gaussianColumns,
        'FX_GaussianBlur',
        colors: _glowColumnColors[k],
        blocks: camK,
        textures: _glowColumnInputs[k],
      );
  }
  final colour = d.target('hdrGlow', w, h, 'R11G11B10_FLOAT');
  d.effect(
    'glow',
    _glow,
    'FX_Glow',
    colors: _glowColors,
    depth: const Attachment(TargetNames.depth),
    blocks: g.glowBlocks..['BufferCamera'] = camFull,
    textures: _glowInputs,
  );
  return colour;
}

/// Composites the depth of field and the radial blur into a target of its
/// own for a look, which grades one colour. Returns [colour] for a frame with
/// neither.
String _lens(
  BuildFrame f,
  PostDraws d,
  List<String> features,
  String colour,
  Map<String, TextureRef> dofTextures,
  Uint8List post,
) {
  final lens = _lensFeatures(features);
  if (lens.isEmpty) return colour;
  final c = f.context;
  final out = d.target(_lensTarget, c.width, c.height, 'R11G11B10_FLOAT');
  c
      .renderPass('lens', _lensColors)
      .draws
      .add(_gradeDraw(f, d, lens, colour, dofTextures, post, 'lens'));
  return out;
}

const _lensTarget = 'hdrLens';
// alloc: once
final _lensColors = [PostDraws.cleared(_lensTarget)];

/// The features of [features] that [_lens] draws, kept while [features]
/// hold.
List<String> _lensFeatures(List<String> features) {
  if (_sameNames(_lensOf, features)) return _lensKept;
  _lensOf = features;
  // alloc: a change of the frame's grading features
  return _lensKept = [
    for (final n in features)
      if (n == 'POST_RADIAL_BLUR' || n.startsWith('POST_NEW_DEPTH_OF_FIELD')) n,
  ];
}

List<String> _lensOf = const [], _lensKept = const [];

/// S2's post chain after the main pass, in the exe's order
/// (formats/s2/frame.md "The pass list", "Which post passes run"): glow,
/// motion blur, depth of field, FX_PostColor, SMAA and FinalResolve into
/// the back buffer.
void addPost(BuildFrame f) {
  final d = PostDraws(f);
  final c = f.context;
  final cam = f.cameraState;
  final w = c.width, h = c.height, hw = w ~/ 2, hh = h ~/ 2;
  final choice = f.postChoice;
  Object? gathered;
  // The back buffer as a window of the work size would have it: the exe
  // sizes the depth of field's blur radii by it, and at a render scale the
  // 3D view is that smaller window's frame.
  final b = f.builder;
  final scaled = w != b.width || h != b.height;
  final screenWidth = scaled
      ? (b.backWidth * w / b.width).round()
      : b.backWidth;
  final screenHeight = scaled
      ? (b.backHeight * h / b.height).round()
      : b.backHeight;
  Uint8List post(int pw, int ph) {
    final frame = PostFrame(
      scene: f.source.sceneKeys,
      camera: cam.keys,
      near: cam.near,
      far: cam.far,
      fovDegrees: cam.fovDegrees,
      width: pw,
      height: ph,
      screenWidth: screenWidth,
      screenHeight: screenHeight,
      frameDelta: f.source.step,
      prefs: f.prefs,
    );
    // The keys read once for both sizes.
    return buildBufferPost(
      frame,
      f.index.members[13]!,
      gathered: gathered ??= postGather(frame),
      ring: f.context.slots?.frame,
    );
  }

  final postFull = post(w, h), postHalf = post(hw, hh);
  final camFull = f.camera, camHalf = d.camera(hw, hh);
  final sceneDepth = const Attachment(TargetNames.depth);

  final look = f.builder.look;
  var colour = look == null
      ? _addGlow(f, d, postHalf)
      : lookBeforePost(f, look);

  if (choice.motionBlur) {
    // The motion vectors are the G-buffer's [INF formats/s2/frame.md
    // "Which post passes run": no oracle frame draws it].
    final out = d.target('hdrMotion', w, h, 'R11G11B10_FLOAT');
    d.effect(
      'motionBlur',
      _motionBlur,
      'FX_MotionBlur',
      colors: [PostDraws.cleared(out)],
      blocks: {'BufferCamera': camFull, 'BufferPost': postFull},
      textures: {
        'Sampler_sPostInput0': PostDraws.tex(colour),
        'Sampler_sPostInput1': PostDraws.tex(TargetNames.gbuffer),
      },
    );
    colour = out;
  }

  final dofTextures = <String, TextureRef>{};
  if (choice.dof) {
    depthOfField(f, d, choice, colour, dofTextures, postFull, postHalf);
  }
  if (choice.bokeh) c.warnings.add('Bokeh is not built');

  final features = choice.postColorFeatures(f.source.sceneKeys, cam.keys);
  // The radial blur's zoom-blurred copy of FX_PostColor's own input, at
  // half size: FX_PostColor's program reads it as its second input when
  // the camera's radial blur is on, and Minecraft2.exe's pass table makes
  // that input (its buffer 0x2e) with FX_RadialBlur first, run from the
  // same pass on the same inputs (formats/s2/frame.md "Which post passes
  // run").
  if (features.contains('POST_RADIAL_BLUR')) {
    d.target(radialTarget, hw, hh, 'R11G11B10_FLOAT');
    _radialBlocks
      ..['BufferCamera'] = camHalf
      ..['BufferPost'] = postHalf;
    _radialTextures['Sampler_sPostInput0'] = PostDraws.tex(colour);
    d.effect(
      'radialBlur',
      _radialBlur,
      'FX_RadialBlur',
      colors: _radialColors,
      blocks: _radialBlocks,
      textures: _radialTextures,
    );
    dofTextures['Sampler_sPostInput1'] = _radialInput;
  }

  final extended = f.prefs.extendedRange;
  if (look != null) {
    colour = _lens(f, d, features, colour, dofTextures, postFull);
  }
  final graded = d.target(
    'postColor',
    w,
    h,
    TargetNames.colour(extended: extended),
  );
  // Through our grading program (post_color_draws.dart), with what
  // FX_PostColor would bind and the samplers its records give. Written
  // through an sRGB view: SMAA's final pass and FinalResolve read the
  // result through sRGB views and the capture's texels are encoded, while
  // the edge pass reads them as stored. [ORACLE2 A2 capture: R8G8B8A8_SRGB
  // views of these targets in passes 81 and 85, UNORM in 79; FinalResolve's
  // output equals its input texel for texel]
  final pass = c.renderPass('postColor', [
    PostDraws.cleared(graded, srgb: true),
  ], depth: sceneDepth);
  if (look == null) {
    pass.draws.add(_gradeDraw(f, d, features, colour, dofTextures, postFull));
  } else {
    lookGrade(f, look, colour, pass, features, postFull);
  }
  addWorldTexts(f, pass);
  addAfterPostMeshes(f, pass);
  var resolved = _smaa(d, graded, camFull, sceneDepth, extended: extended);
  // At a render scale under 100 % the picture is scaled up to the view
  // here, after its anti-aliasing: the UI scenes draw at the view's own
  // pixels, over a depth of that size.
  if (scaled) {
    OwnUpscale.draw(f, d, resolved, h, b.width, b.height, extended: extended);
    resolved = OwnUpscale.target;
  }
  addUiViews(f, resolved, depth: scaled ? OwnUpscale.depth : TargetNames.depth);
  _finalResolve(f, d, resolved);
  addScreenOverlays(f);
  addCursor(f);
}

// alloc-cold: once per scene listing (SceneWarm).
/// The grading draws a scene could make, for the runner to make ready
/// before its first frame (SceneWarm): our grading program once and the
/// radial blur where a feature set of [f]'s camera and [cameras] (the
/// scene's cameras' keys) has it, over [f]'s
/// own context, with no blocks or textures (the runner makes ready only
/// what a draw needs ahead: its shard, pipeline and states).
List<DrawPlan> postColorDraws(BuildFrame f, List<KeyValue> cameras) {
  final d = PostDraws(f);
  final c = f.context;
  final graded = d.target(
    'postColor',
    c.width,
    c.height,
    TargetNames.colour(extended: f.prefs.extendedRange),
  );
  final scene = f.source.sceneKeys;
  final seen = <String>{};
  final out = <DrawPlan>[];
  for (final cam in [f.cameraState.keys, ...cameras]) {
    final features = PostChoice.of(
      scene,
      cam,
      f.prefs,
    ).postColorFeatures(scene, cam);
    if (!seen.add(features.join(','))) continue;
    // Our grading program: one pipeline whatever the features.
    if (seen.length == 1) {
      final draw = postColorDraw(
        label: 'postColor',
        source: PostDraws.tex(graded),
        sampler: const SamplerState(),
        post: Uint8List(framePostVec4s * 16),
        width: c.width,
        height: c.height,
      );
      c
          .renderPass('postColor', [PostDraws.cleared(graded, srgb: true)])
          .draws
          .add(draw);
      out.add(draw);
    }
    if (features.contains('POST_RADIAL_BLUR')) {
      final radial = d.target(
        radialTarget,
        c.width ~/ 2,
        c.height ~/ 2,
        'R11G11B10_FLOAT',
      );
      out.add(
        d.effect(
          'radialBlur',
          _radialBlur,
          'FX_RadialBlur',
          colors: [PostDraws.cleared(radial)],
        ),
      );
    }
  }
  return out;
}

/// A frame with no 3D view (EffectPasses's UI-only frame): the drawn UI
/// scenes over the post output cleared to black, then FinalResolve, the
/// screen overlays and the cursor, as after a 3D frame's post.
/// [ORACLE2 ep201 BeaconTown free walk, the pause menu: letterboxed, black
/// bars] [INF the clear colour under the UI: the pause menu's background
/// covers it]
void addUiOnlyPost(BuildFrame f) {
  final d = PostDraws(f);
  final c = f.context;
  final out = d.target(
    'smaaOut',
    c.width,
    c.height,
    TargetNames.colour(extended: f.prefs.extendedRange),
  );
  c.renderPass('uiClear', [
    Attachment(out, clear: const [0, 0, 0, 1], srgb: true),
  ]);
  addUiViews(f, out);
  _finalResolve(f, d, out);
  addScreenOverlays(f);
  addCursor(f);
}

/// SMAA's edge detection, blend weights and neighbourhood blend at full
/// size; returns the anti-aliased target. The exe's first two passes mark
/// and test edges in the stencil (reference 1); without it the blend
/// weights pass computes zero weights off the edges, the same result.
String _smaa(
  PostDraws d,
  String graded,
  Uint8List camFull,
  Attachment sceneDepth, {
  required bool extended,
}) {
  final c = d.context;
  final w = c.width, h = c.height;
  final cam = {'BufferCamera': camFull};
  final edges = d.target('smaaEdges', w, h, 'R8G8B8A8_UNORM');
  // Through our edge program (smaa_edges.frag), with the sampler
  // FX_SMAA_EdgeDetect's records give.
  c
      .renderPass('smaaEdges', [PostDraws.cleared(edges)], depth: sceneDepth)
      .draws
      .add(_edgesDraw(d, graded, w, h, extended));
  final weights = d.target('smaaWeights', w, h, 'R8G8B8A8_UNORM');
  d.effect(
    'smaaWeights',
    _smaaWeights,
    'FX_SMAA_BlendWeight',
    colors: [PostDraws.cleared(weights)],
    depth: sceneDepth,
    blocks: cam,
    textures: {
      'Sampler_sSMAAAreaLookup': const FileTexture('smaa_area_lookup'),
      'Sampler_sSMAASearchLookup': const FileTexture('smaa_search_lookup'),
      'Sampler_sPostInput0': PostDraws.tex(edges),
    },
    stencilRef: 1,
  );
  final out = d.target('smaaOut', w, h, TargetNames.colour(extended: extended));
  d.effect(
    'smaaFinal',
    _smaaFinal,
    'FX_SMAA_Final',
    colors: [PostDraws.cleared(out, srgb: true)],
    depth: sceneDepth,
    blocks: cam,
    textures: {
      'Sampler_sPostInput0': PostDraws.tex(graded, srgb: true),
      'Sampler_sPostInput1': PostDraws.tex(weights),
    },
  );
  return out;
}

/// FinalResolve letterboxes the frame into the back buffer: offset by
/// half the spare size less one texel, rounded toward zero [ORACLE2 A2
/// capture: 1280 × 720 in 1280 × 800 at y = 39; INF the rule from that one
/// frame]. It draws with the effect `final_resolve` of the app, its
/// EXTENDED_RANGE on in the extended range.
void _finalResolve(BuildFrame f, PostDraws d, String resolved) {
  final c = f.context;
  final bw = f.builder.backWidth, bh = f.builder.backHeight;
  // The view's size, which the 3D view's work size is under at a render
  // scale ([resolved] is the view's either way).
  final vw = f.builder.width, vh = f.builder.height;
  final x = (bw - vw - 1) ~/ 2, y = (bh - vh - 1) ~/ 2;
  final depth = c.target('backbufferDepth', TargetSpec(bw, bh, 'D24S8'));
  if (_finalDepth?.target != depth) {
    // alloc: once per depth target
    _finalDepth = Attachment(depth, clearDepth: 1, clearStencil: 0);
  }
  final program = _resolveForms.program(
    const [],
    f.prefs.extendedRange ? const [1] : const [],
  );
  final source = PostDraws.tex(resolved, srgb: true);
  _resolveBlocks['BufferScene'] = f.scene;
  _resolveTextures['source'] = source;
  _resolveSamplers[0] = d.samplerOf(source);
  _resolveViewport
    ..[0] = x.toDouble()
    ..[1] = y.toDouble()
    ..[2] = vw.toDouble()
    ..[3] = vh.toDouble();
  c.screenOf(
    'finalResolve',
    program.vertex,
    program.pixel,
    constants: program.constants,
    colors: _finalColors,
    depth: _finalDepth,
    blocks: _resolveBlocks,
    textures: _resolveTextures,
    samplers: _resolveSamplers,
    viewport: _resolveViewport,
  );
}

final _resolveForms = EffectForms(effectTable['post/final_resolve']!);

EffectProgram _plain(String effect) =>
    EffectForms(effectTable[effect]!).program();

final _glowPrepare = _plain('post/glow_prepare');
final _glow = _plain('post/glow');
final _gaussianForms = EffectForms(effectTable['post/gaussian_blur']!);
final _gaussianRows = _gaussianForms.program();
final _gaussianColumns = _gaussianForms.program(const [], const [1]);
final _motionBlur = _plain('post/motion_blur');
final _radialBlur = _plain('post/radial_blur');
final _smaaWeights = _plain('post/smaa_weights');
final _smaaFinal = _plain('post/smaa_final');

/// Whether [a] and [b] hold the same names in the same order.
bool _sameNames(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// alloc: once
final _resolveBlocks = <String, Uint8List>{};
// alloc: once
final _resolveTextures = <String, TextureRef>{};
// alloc: once
final _resolveSamplers = <int, SamplerState>{};
// alloc: once
final _resolveViewport = Float64List(6)..[5] = 1;

/// FX_PostColor's grading through our program over [colour]: last frame's
/// draw while its block's bytes (the same object while they hold), the
/// exposure, the program and the inputs are last frame's (perf: a block and
/// a draw a frame), else one made anew and kept as the post's screen draws
/// are, as the first draw of the pass [slot].
DrawPlan _gradeDraw(
  BuildFrame f,
  PostDraws d,
  List<String> features,
  String colour,
  Map<String, TextureRef> dofTextures,
  Uint8List post, [
  String slot = 'postColor',
]) {
  final exposedAt = f.index.members[0]!['sBufferToExposedColor']!.offset;
  // alloc: a view of the frame's camera block, for its exposure scale
  final exposed = Float32List.sublistView(f.camera)[exposedAt];
  final m = _graded;
  final extended = f.prefs.extendedRange;
  if (m != null &&
      m.extended == extended &&
      identical(m.post, post) &&
      _sameNames(m.features, features) &&
      m.exposed == exposed &&
      m.colour == colour &&
      m.width == f.context.width &&
      m.height == f.context.height &&
      identical(m.stored, dofTextures['Sampler_NewDepthOfField']) &&
      identical(m.far, dofTextures['Sampler_NewDofFarV1x']) &&
      identical(m.near, dofTextures['Sampler_NewDofNearV']) &&
      identical(m.radial, dofTextures['Sampler_sPostInput1'])) {
    // Its roles (a block the keep binds by role) take their bytes again.
    f.context.screens?.giveAgain(m.draw, f.context.frameBlocks);
    return m.draw;
  }
  return _makeGradeDraw(
    f,
    d,
    features,
    colour,
    dofTextures,
    post,
    exposed,
    extended,
    slot,
  );
}

// alloc-cold: a grading draw whose inputs changed.
DrawPlan _makeGradeDraw(
  BuildFrame f,
  PostDraws d,
  List<String> features,
  String colour,
  Map<String, TextureRef> dofTextures,
  Uint8List post,
  double exposed,
  bool extended,
  String slot,
) {
  final c = f.context;
  final source = PostDraws.tex(colour);
  final stored = dofTextures['Sampler_NewDepthOfField'];
  final far = dofTextures['Sampler_NewDofFarV1x'];
  final near = dofTextures['Sampler_NewDofNearV'];
  final radial = dofTextures['Sampler_sPostInput1'];
  SamplerState sampler(String name, TextureRef? t) =>
      d.samplerOfExe('FX_PostColor', features, name, t ?? source);
  final made = postColorDraw(
    label: 'postColor',
    source: source,
    sampler: sampler('Sampler_sPostInput0', source),
    post: switch (framePostOfExe(
      post,
      f.index.members[13]!,
      exposed,
      features,
    )) {
      final sdr when extended => extendedFramePost(sdr),
      final sdr => sdr,
    },
    width: c.width,
    height: c.height,
    dofStored: stored,
    dofFar: far,
    dofNear: near,
    radialInput: radial,
    samplers: {
      0: sampler('Sampler_sPostInput0', source),
      1: sampler('Sampler_NewDepthOfField', stored),
      2: sampler('Sampler_NewDofFarV1x', far),
      3: sampler('Sampler_NewDofNearV', near),
      4: sampler('Sampler_sPostInput1', radial),
    },
  );
  final draw = c.screens?.kept(slot, 0, made, c.frameBlocks) ?? made;
  _graded = (
    extended: extended,
    post: post,
    features: features,
    exposed: exposed,
    colour: colour,
    width: c.width,
    height: c.height,
    stored: stored,
    far: far,
    near: near,
    radial: radial,
    draw: draw,
  );
  return draw;
}

/// The last grading draw and what it was made from ([_gradeDraw]).
({
  bool extended,
  Uint8List post,
  List<String> features,
  double exposed,
  String colour,
  int width,
  int height,
  TextureRef? stored,
  TextureRef? far,
  TextureRef? near,
  TextureRef? radial,
  DrawPlan draw,
})?
_graded;

/// SMAA's edge detection through our program over [graded], kept from
/// frame to frame while the input and size hold.
DrawPlan _edgesDraw(PostDraws d, String graded, int w, int h, bool extended) {
  final m = _edged;
  if (m != null &&
      m.extended == extended &&
      m.graded == graded &&
      m.width == w &&
      m.height == h) {
    return m.draw;
  }
  return _makeEdgesDraw(d, graded, w, h, extended);
}

// alloc-cold: an edge draw whose input or size changed.
DrawPlan _makeEdgesDraw(
  PostDraws d,
  String graded,
  int w,
  int h,
  bool extended,
) {
  final source = PostDraws.tex(graded);
  // In the extended range the edges come from linear light encoded to sRGB,
  // clamped and rounded to 8 bits, as the SDR picture's texels hold it.
  final metrics = Float32List.fromList([
    1 / w,
    1 / h,
    w.toDouble(),
    h.toDouble(),
    if (extended) ...[2, 0, 0, 0],
  ]).buffer.asUint8List();
  final draw = fullScreenDraw(
    label: 'smaaEdges',
    pixel: smaaEdgesProgram,
    blocks: {'FrameSmaa': metrics},
    textures: {'source': source},
    samplers: {
      0: d.samplerOfExe(
        'FX_SMAA_EdgeDetect',
        const [],
        'Sampler_sPostInput0',
        source,
      ),
    },
    width: w,
    height: h,
  );
  _edged = (
    extended: extended,
    graded: graded,
    width: w,
    height: h,
    draw: draw,
  );
  return draw;
}

/// The last edge draw and what it was made from ([_edgesDraw]).
({bool extended, String graded, int width, int height, DrawPlan draw})? _edged;

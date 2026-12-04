import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../../post/extended_range.dart' show extendedFramePost;
import '../buffers/post_buffers.dart';
import '../constant_block.dart';
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'mesh_passes.dart' show alphaMeshDepth;
import 'post_color_draws.dart';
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

/// The final resolve's depth, kept while its target is the same.
Attachment? _finalDepth;
// alloc: once
final _radialBlocks = <String, Uint8List>{};
// alloc: once
final _radialTextures = <String, TextureRef>{};
// alloc: once
final _radialInput = PostDraws.tex(radialTarget);

/// The engine's transparent black default texture, which the depth of
/// field binds for the alpha meshes' linear depth no pass here writes
/// [ORACLE2 A2 capture].
final _black = ConstantTexture('R8G8B8A8_UNORM', Uint8List(4));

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

  // Glow: the bright parts at half size, three Gaussian pairs, composited
  // over the scene colour.
  final prep = d.target('glowPrepare', hw, hh, 'R8G8B8A8_UNORM');
  d.draw(
    'glowPrepare',
    d.program('FX_GlowPrepare'),
    colors: [PostDraws.cleared(prep)],
    blocks: {'BufferCamera': camHalf, 'BufferPost': postHalf},
    textures: {
      'Sampler_sPostInput0': PostDraws.tex(TargetNames.hdr),
      'Sampler_sPostInput1': PostDraws.tex(f.glowMask),
    },
  );
  final gauss = d.program('FX_GaussianBlur');
  final blurred = <String>[];
  var from = prep;
  for (var k = 0, gw = hw ~/ 2, gh = hh ~/ 2; k < 3; k++, gw ~/= 2, gh ~/= 2) {
    final camK = {'BufferCamera': d.camera(gw, gh)};
    final a = d.target('glowH$k', gw, gh, 'R8G8B8A8_UNORM');
    final b = d.target('glowV$k', gw, gh, 'R8G8B8A8_UNORM');
    for (final (pass, src, dst) in [(0, from, a), (1, a, b)]) {
      d.draw(
        'glow${pass == 0 ? 'H' : 'V'}$k',
        gauss,
        colors: [PostDraws.cleared(dst)],
        blocks: camK,
        textures: {'Sampler_sPostInput0': PostDraws.tex(src)},
        pass: pass,
      );
    }
    blurred.add(b);
    from = b;
  }
  var colour = d.target('hdrGlow', w, h, 'R11G11B10_FLOAT');
  d.draw(
    'glow',
    d.program('FX_Glow'),
    colors: [PostDraws.cleared(colour)],
    depth: sceneDepth,
    blocks: {'BufferCamera': camFull},
    textures: {
      'Sampler_sPostInput0': PostDraws.tex(TargetNames.hdr),
      'Sampler_sPostInput1': PostDraws.tex(prep),
      for (var k = 0; k < 3; k++)
        'Sampler_sPostInput${k + 2}': PostDraws.tex(blurred[k]),
    },
  );

  if (choice.motionBlur) {
    // The motion vectors are the G-buffer's [INF formats/s2/frame.md
    // "Which post passes run": no oracle frame draws it].
    final out = d.target('hdrMotion', w, h, 'R11G11B10_FLOAT');
    d.draw(
      'motionBlur',
      d.program('FX_MotionBlur'),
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
    _depthOfField(f, d, choice, colour, dofTextures, postFull, postHalf);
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
    d.draw(
      'radialBlur',
      d.program('FX_RadialBlur'),
      colors: _radialColors,
      blocks: _radialBlocks,
      textures: _radialTextures,
    );
    dofTextures['Sampler_sPostInput1'] = _radialInput;
  }

  final extended = f.prefs.extendedRange;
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
  final exe = d.program('FX_PostColor', features);
  if (exe != null) {
    final pass = c.renderPass('postColor', [
      PostDraws.cleared(graded, srgb: true),
    ], depth: sceneDepth);
    pass.draws.add(
      _gradeDraw(f, d, exe, features, colour, dofTextures, postFull),
    );
    addWorldTexts(f, pass);
    addAfterPostMeshes(f, pass);
  }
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
      final blur = d.draw(
        'radialBlur',
        d.program('FX_RadialBlur'),
        colors: [PostDraws.cleared(radial)],
      );
      if (blur != null) out.add(blur);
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

/// Our own depth of field passes: each pixel stage as a program with the
/// vertex stage and sampler records of the game's blur it stands for, and
/// the reach map's draws with what they bind, the same every frame.
class _OwnDof {
  _OwnDof._(Program h, Program v)
    : _near4 = _with(h, dofNear4Shader),
      _near16 = _with(h, dofNear16Shader),
      _reach = _with(h, dofReachShader),
      blurH = _with(h, dofBlurHShader),
      blurV = _with(v, dofBlurVShader);
  final Program _near4, _near16, _reach, blurH, blurV;

  static Program _with(Program p, String pixel) => Program(
    p.key,
    [ProgramPass(p.passes[0].vertex, pixel, null, const [])],
    p.samplers,
    effectName: pixel,
  );

  static const _near4Target = 'dofNear4',
      _near16Target = 'dofNear16',
      reachTarget = 'dofReach';
  final _near4Colors = [PostDraws.cleared(_near4Target)];
  final _near16Colors = [PostDraws.cleared(_near16Target)];
  final _reachColors = [PostDraws.cleared(reachTarget)];
  final _near4Textures = <String, TextureRef>{};
  final _near16Textures = <String, TextureRef>{
    'Mcsm_DofSource': PostDraws.tex(_near4Target),
  };
  final _reachTextures = <String, TextureRef>{
    'Mcsm_DofNear': PostDraws.tex(_near16Target),
  };

  /// The reach map of the blurs' input [half] ([fw] x [fh]) into
  /// [reachTarget]: near pixels by blocks of 4 x 4 texels, then by tiles
  /// of 16 x 16, then each tile's reach ([blocks]: the blurs' BufferPost).
  void reachMap(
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
    d.draw(
      _near4Target,
      _near4,
      colors: _near4Colors,
      textures: _near4Textures..['Mcsm_DofSource'] = half,
    );
    d.target(_near16Target, tw, th, format);
    d.draw(
      _near16Target,
      _near16,
      colors: _near16Colors,
      textures: _near16Textures,
    );
    d.target(reachTarget, tw, th, format);
    d.draw(
      reachTarget,
      _reach,
      colors: _reachColors,
      blocks: blocks,
      textures: _reachTextures,
    );
  }

  /// A slice's, made once; null for a slice from before these passes,
  /// which draws the game's blurs.
  static _OwnDof? of(ShaderIndex index, Program h, Program v) {
    final had = _made[index];
    if (had != null) return had is _OwnDof ? had : null;
    final own = index.shaders.containsKey(dofBlurHShader) ? _make(h, v) : null;
    _made[index] = own ?? false;
    return own;
  }

  // alloc-cold: once per slice
  static _OwnDof _make(Program h, Program v) => _OwnDof._(h, v);

  static final _made = Expando<Object>('own depth of field');
}

/// FX_NewDepthOfFieldPrepareAndMerge at full size, the half-size copy, and
/// the near and far blurs together (the MRT path); fills [textures] with
/// what FX_PostColor reads.
///
/// The blurs are ours where the slice has them: the game's arithmetic over
/// the taps that can count. The game's program takes every tap of the
/// largest blur's width at every pixel (61 texels a pixel and pass on a
/// 3600-wide view, 3.5 ms of GPU in a shot with 4 % of it out of focus);
/// most add exactly zero. A reach map (16 x 16 texel tiles: is a near
/// pixel within the near radius) and the pixel's own circle of confusion
/// tell which.
void _depthOfField(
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
  final exe = d.program('FX_NewDepthOfFieldPrepareAndMerge');
  if (exe != null) {
    c
        .renderPass('dofPrepare', [PostDraws.cleared(full)])
        .draws
        .add(_prepareDraw(f, d, exe, colour, postFull));
  }
  final half = d.target('dofHalf', fw, fh, 'R16G16B16A16_FLOAT');
  d.draw(
    'dofHalf',
    d.program('FX_NewDepthOfFieldPrepareHalf'),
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
  final blurH = d.program('FX_DepthOfFieldBlurH1x');
  final blurV = d.program('FX_DepthOfFieldBlurV1x');
  final own = blurH == null || blurV == null
      ? null
      : _OwnDof.of(f.index, blurH, blurV);
  // The reach map is bound only by our blurs, which declare it.
  var reachMap = _black as TextureRef;
  if (own != null) {
    final halfTexture = PostDraws.tex(half);
    own.reachMap(d, halfTexture, fw, fh, halfBlocks);
    reachMap = PostDraws.tex(_OwnDof.reachTarget);
  }
  d.draw(
    'dofBlurH',
    own?.blurH ?? blurH,
    colors: [PostDraws.cleared(nearH), PostDraws.cleared(farH)],
    blocks: halfBlocks,
    textures: {
      'Sampler_NewDepthOfFieldHalf': PostDraws.tex(half),
      'Mcsm_DofReach': reachMap,
    },
  );
  final nearV = d.target('dofNearV', fw, fh, 'R16G16B16A16_FLOAT');
  final farV = d.target('dofFarV', fw, fh, 'R16G16B16A16_FLOAT');
  d.draw(
    'dofBlurV',
    own?.blurV ?? blurV,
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
  if (d.program('FX_SMAA_EdgeDetect') case final exe?) {
    c
        .renderPass('smaaEdges', [PostDraws.cleared(edges)], depth: sceneDepth)
        .draws
        .add(_edgesDraw(d, exe, graded, w, h, extended));
  }
  final weights = d.target('smaaWeights', w, h, 'R8G8B8A8_UNORM');
  d.draw(
    'smaaWeights',
    d.program('FX_SMAA_BlendWeight'),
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
  d.draw(
    'smaaFinal',
    d.program('FX_SMAA_Final'),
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

final _resolveForms = EffectForms(effectTable['final_resolve']!);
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
/// are.
DrawPlan _gradeDraw(
  BuildFrame f,
  PostDraws d,
  Program exe,
  List<String> features,
  String colour,
  Map<String, TextureRef> dofTextures,
  Uint8List post,
) {
  final exposedAt = f.index.members[0]!['sBufferToExposedColor']!.offset;
  // alloc: a view of the frame's camera block, for its exposure scale
  final exposed = Float32List.sublistView(f.camera)[exposedAt];
  final m = _graded;
  final extended = f.prefs.extendedRange;
  if (m != null &&
      m.extended == extended &&
      identical(m.post, post) &&
      identical(m.exe, exe) &&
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
    exe,
    features,
    colour,
    dofTextures,
    post,
    exposed,
    extended,
  );
}

// alloc-cold: a grading draw whose inputs changed.
DrawPlan _makeGradeDraw(
  BuildFrame f,
  PostDraws d,
  Program exe,
  List<String> features,
  String colour,
  Map<String, TextureRef> dofTextures,
  Uint8List post,
  double exposed,
  bool extended,
) {
  final c = f.context;
  final source = PostDraws.tex(colour);
  final stored = dofTextures['Sampler_NewDepthOfField'];
  final far = dofTextures['Sampler_NewDofFarV1x'];
  final near = dofTextures['Sampler_NewDofNearV'];
  final radial = dofTextures['Sampler_sPostInput1'];
  SamplerState sampler(String name, TextureRef? t) =>
      d.samplerFor(exe, name, t ?? source);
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
  final draw = c.screens?.kept('postColor', 0, made, c.frameBlocks) ?? made;
  _graded = (
    extended: extended,
    post: post,
    exe: exe,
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
  Program exe,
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

/// The depth of field's prepare through our program over [colour]: last
/// frame's draw while its BufferPost bytes, exposure, program and inputs
/// are last frame's, else one made anew and kept.
DrawPlan _prepareDraw(
  BuildFrame f,
  PostDraws d,
  Program exe,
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
      identical(m.exe, exe) &&
      m.exposed == exposed &&
      m.colour == colour &&
      m.layer == layer &&
      m.width == f.context.width &&
      m.height == f.context.height) {
    f.context.screens?.giveAgain(m.draw, f.context.frameBlocks);
    return m.draw;
  }
  return _makePrepareDraw(f, d, exe, colour, post, exposed, layer);
}

// alloc-cold: a prepare draw whose inputs changed.
DrawPlan _makePrepareDraw(
  BuildFrame f,
  PostDraws d,
  Program exe,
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
      0: d.samplerFor(exe, 'Sampler_sPostInput0', source),
      1: d.samplerFor(exe, 'Sampler_sLinearDepthMap', depth),
      2: d.samplerFor(exe, 'Sampler_sAlphaMeshLinearDepth', over),
    },
    width: c.width,
    height: c.height,
  );
  final draw = c.screens?.kept('dofPrepare', 0, made, c.frameBlocks) ?? made;
  _prepared = (
    post: post,
    exe: exe,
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
  Program exe,
  double exposed,
  String colour,
  String? layer,
  int width,
  int height,
  DrawPlan draw,
})?
_prepared;

/// SMAA's edge detection through our program over [graded], kept from
/// frame to frame while the input and size hold.
DrawPlan _edgesDraw(
  PostDraws d,
  Program exe,
  String graded,
  int w,
  int h,
  bool extended,
) {
  final m = _edged;
  if (m != null &&
      m.extended == extended &&
      identical(m.exe, exe) &&
      m.graded == graded &&
      m.width == w &&
      m.height == h) {
    return m.draw;
  }
  return _makeEdgesDraw(d, exe, graded, w, h, extended);
}

// alloc-cold: an edge draw whose input or size changed.
DrawPlan _makeEdgesDraw(
  PostDraws d,
  Program exe,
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
    samplers: {0: d.samplerFor(exe, 'Sampler_sPostInput0', source)},
    width: w,
    height: h,
  );
  _edged = (
    extended: extended,
    exe: exe,
    graded: graded,
    width: w,
    height: h,
    draw: draw,
  );
  return draw;
}

/// The last edge draw and what it was made from ([_edgesDraw]).
({
  bool extended,
  Program exe,
  String graded,
  int width,
  int height,
  DrawPlan draw,
})?
_edged;

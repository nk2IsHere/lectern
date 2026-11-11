import 'dart:math' as math;
import 'dart:typed_data';

import '../frame_plan.dart';
import '../post_buffers.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'post_draws.dart';
import 'post_rules.dart';
import 'ui_cursor.dart';
import 'ui_passes.dart';
import 'ui_screen_overlays.dart';
import 'world_text.dart';

export 'depth_passes.dart';
export 'hbao_passes.dart';

/// The camera placement each builder last saw, for the motion blur's
/// movement and rotation thresholds.
final _lastCamera = Expando<(List<double>, List<double>)>('s2 last camera');

/// The engine's transparent black default texture, which the depth of
/// field binds for the alpha meshes' linear depth no pass here writes
/// [ORACLE2 A2 capture].
final _black = S2ConstantTexture('R8G8B8A8_UNORM', Uint8List(4));

/// S2's post chain after the main pass, in the exe's order
/// (formats/s2/frame.md "The pass list", "Which post passes run"): glow,
/// motion blur, depth of field, FX_PostColor, SMAA and FinalResolve into
/// the back buffer.
/// The frame's post choice, from the camera's movement since the last
/// frame the builder saw (s2AddPost records it).
S2PostChoice s2PostChoiceFor(S2Frame f) {
  final cam = f.cameraState;
  final last = _lastCamera[f.memory];
  return S2PostChoice.of(
    f.source.sceneKeys,
    cam.keys,
    f.prefs,
    moved: last == null ? 0 : _distance(last.$1, cam.position),
    turnedDegrees: last == null ? 0 : s2TurnDegrees(last.$2, cam.rotation),
  );
}

void s2AddPost(S2Frame f) {
  final d = S2PostDraws(f);
  final c = f.context;
  final cam = f.cameraState;
  final w = c.width, h = c.height, hw = w ~/ 2, hh = h ~/ 2;
  final choice = f.postChoice;
  _lastCamera[f.memory] = (cam.position, cam.rotation);
  Uint8List post(int pw, int ph) => buildS2BufferPost(
    S2PostFrame(
      scene: f.source.sceneKeys,
      camera: cam.keys,
      near: cam.near,
      far: cam.far,
      fovDegrees: cam.fovDegrees,
      width: pw,
      height: ph,
      screenWidth: f.builder.backWidth,
      screenHeight: f.builder.backHeight,
      frameDelta: f.source.step,
      prefs: f.prefs,
    ),
    f.index.members[13]!,
  ).bytes;
  final postFull = post(w, h), postHalf = post(hw, hh);
  final camFull = f.camera, camHalf = d.camera(hw, hh);
  final sceneDepth = const S2Attachment(S2Targets.depth);

  // Glow: the bright parts at half size, three Gaussian pairs, composited
  // over the scene colour.
  final prep = d.target('glowPrepare', hw, hh, 'R8G8B8A8_UNORM');
  d.draw(
    'glowPrepare',
    d.program('FX_GlowPrepare'),
    colors: [S2PostDraws.cleared(prep)],
    blocks: {'BufferCamera': camHalf, 'BufferPost': postHalf},
    textures: {
      'Sampler_sPostInput0': S2PostDraws.tex(S2Targets.hdr),
      'Sampler_sPostInput1': S2PostDraws.tex(f.glowMask),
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
        colors: [S2PostDraws.cleared(dst)],
        blocks: camK,
        textures: {'Sampler_sPostInput0': S2PostDraws.tex(src)},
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
    colors: [S2PostDraws.cleared(colour)],
    depth: sceneDepth,
    blocks: {'BufferCamera': camFull},
    textures: {
      'Sampler_sPostInput0': S2PostDraws.tex(S2Targets.hdr),
      'Sampler_sPostInput1': S2PostDraws.tex(prep),
      for (var k = 0; k < 3; k++)
        'Sampler_sPostInput${k + 2}': S2PostDraws.tex(blurred[k]),
    },
  );

  if (choice.motionBlur) {
    // The motion vectors are the G-buffer's [INF formats/s2/frame.md
    // "Which post passes run": no oracle frame draws it].
    final out = d.target('hdrMotion', w, h, 'R11G11B10_FLOAT');
    d.draw(
      'motionBlur',
      d.program('FX_MotionBlur'),
      colors: [S2PostDraws.cleared(out)],
      blocks: {'BufferCamera': camFull, 'BufferPost': postFull},
      textures: {
        'Sampler_sPostInput0': S2PostDraws.tex(colour),
        'Sampler_sPostInput1': S2PostDraws.tex(S2Targets.gbuffer),
      },
    );
    colour = out;
  }

  final dofTextures = <String, S2TextureRef>{};
  if (choice.dof) {
    _depthOfField(f, d, choice, colour, dofTextures, postFull, postHalf);
  }
  if (choice.bokeh) c.warnings.add('Bokeh is not built');

  final graded = d.target('postColor', w, h, 'R8G8B8A8_UNORM');
  final postColor = d.draw(
    'postColor',
    d.program(
      'FX_PostColor',
      choice.postColorFeatures(f.source.sceneKeys, cam.keys),
    ),
    // Written through an sRGB view: SMAA's final pass and FinalResolve
    // read the result through sRGB views and the capture's texels are
    // encoded, while the edge pass reads them as stored. [ORACLE2 A2
    // capture: R8G8B8A8_SRGB views of these targets in passes 81 and 85,
    // UNORM in 79; FinalResolve's output equals its input texel for texel]
    colors: [S2PostDraws.cleared(graded, srgb: true)],
    depth: sceneDepth,
    blocks: {'BufferCamera': camFull, 'BufferPost': postFull},
    textures: {...dofTextures, 'Sampler_sPostInput0': S2PostDraws.tex(colour)},
  );
  if (postColor != null) s2AddWorldTexts(f, c.passes.last as S2RenderPassPlan);
  final resolved = _smaa(d, graded, camFull, sceneDepth);
  s2AddUiViews(f, resolved);
  _finalResolve(f, d, resolved);
  s2AddScreenOverlays(f);
  s2AddCursor(f);
}

/// A frame with no 3D view (S2FrameBuilder's UI-only frame): the drawn UI
/// scenes over the post output cleared to black, then FinalResolve, the
/// screen overlays and the cursor, as after a 3D frame's post.
/// [ORACLE2 ep201 BeaconTown free walk, the pause menu: letterboxed, black
/// bars] [INF the clear colour under the UI: the pause menu's background
/// covers it]
void s2AddUiOnlyPost(S2Frame f) {
  final d = S2PostDraws(f);
  final c = f.context;
  final out = d.target('smaaOut', c.width, c.height, 'R8G8B8A8_UNORM');
  c.renderPass('uiClear', [
    S2Attachment(out, clear: const [0, 0, 0, 1], srgb: true),
  ]);
  s2AddUiViews(f, out);
  _finalResolve(f, d, out);
  s2AddScreenOverlays(f);
  s2AddCursor(f);
}

double _distance(List<double> a, List<double> b) => math.sqrt(
  math.pow(a[0] - b[0], 2) +
      math.pow(a[1] - b[1], 2) +
      math.pow(a[2] - b[2], 2),
);

/// FX_NewDepthOfFieldPrepareAndMerge at full size, the half-size copy, and
/// the near and far blurs together (the MRT path); fills [textures] with
/// what FX_PostColor reads.
void _depthOfField(
  S2Frame f,
  S2PostDraws d,
  S2PostChoice choice,
  String colour,
  Map<String, S2TextureRef> textures,
  Uint8List postFull,
  Uint8List postHalf,
) {
  final c = f.context;
  final camHalf = d.camera(c.width ~/ 2, c.height ~/ 2);
  final w = c.width, h = c.height;
  final fw = (w * choice.dofFraction).floor();
  final fh = (h * choice.dofFraction).floor();
  final full = d.target('dofFull', w, h, 'R16G16B16A16_FLOAT');
  d.draw(
    'dofPrepare',
    d.program('FX_NewDepthOfFieldPrepareAndMerge'),
    colors: [S2PostDraws.cleared(full)],
    blocks: {'BufferCamera': f.camera, 'BufferPost': postFull},
    textures: {
      'Sampler_sAlphaMeshLinearDepth': _black,
      'Sampler_sLinearDepthMap': S2PostDraws.tex(S2Targets.linearDepth),
      'Sampler_sPostInput0': S2PostDraws.tex(colour),
    },
  );
  final half = d.target('dofHalf', fw, fh, 'R16G16B16A16_FLOAT');
  d.draw(
    'dofHalf',
    d.program('FX_NewDepthOfFieldPrepareHalf'),
    colors: [S2PostDraws.cleared(half)],
    // Its pixel shader is byte-identical to FX_HBAO_Atlas's, which the
    // capture names (DXVK keeps one module per hash), but its binding
    // table reads parameter 70, NewDepthOfField. [ORACLE2 ep201 Treasure
    // Room Intro]
    textures: {'Sampler_NewDepthOfField': S2PostDraws.tex(full)},
  );
  final nearH = d.target('dofNearH', fw, fh, 'R16G16B16A16_FLOAT');
  final farH = d.target('dofFarH', fw, fh, 'R16G16B16A16_FLOAT');
  final halfBlocks = {'BufferCamera': camHalf, 'BufferPost': postHalf};
  d.draw(
    'dofBlurH',
    d.program('FX_DepthOfFieldBlurH1x'),
    colors: [S2PostDraws.cleared(nearH), S2PostDraws.cleared(farH)],
    blocks: halfBlocks,
    textures: {'Sampler_NewDepthOfFieldHalf': S2PostDraws.tex(half)},
  );
  final nearV = d.target('dofNearV', fw, fh, 'R16G16B16A16_FLOAT');
  final farV = d.target('dofFarV', fw, fh, 'R16G16B16A16_FLOAT');
  d.draw(
    'dofBlurV',
    d.program('FX_DepthOfFieldBlurV1x'),
    colors: [S2PostDraws.cleared(nearV), S2PostDraws.cleared(farV)],
    blocks: halfBlocks,
    textures: {
      'Sampler_NewDofNearH': S2PostDraws.tex(nearH),
      'Sampler_NewDofFarH1x': S2PostDraws.tex(farH),
    },
  );
  textures
    ..['Sampler_NewDepthOfField'] = S2PostDraws.tex(full)
    ..['Sampler_NewDofNearV'] = S2PostDraws.tex(nearV)
    ..['Sampler_NewDofFarV1x'] = S2PostDraws.tex(farV);
}

/// SMAA's edge detection, blend weights and neighbourhood blend at full
/// size; returns the anti-aliased target. The exe's first two passes mark
/// and test edges in the stencil (reference 1); without it the blend
/// weights pass computes zero weights off the edges, the same result.
String _smaa(
  S2PostDraws d,
  String graded,
  Uint8List camFull,
  S2Attachment sceneDepth,
) {
  final c = d.context;
  final w = c.width, h = c.height;
  final cam = {'BufferCamera': camFull};
  final edges = d.target('smaaEdges', w, h, 'R8G8B8A8_UNORM');
  d.draw(
    'smaaEdges',
    d.program('FX_SMAA_EdgeDetect'),
    colors: [S2PostDraws.cleared(edges)],
    depth: sceneDepth,
    blocks: cam,
    textures: {'Sampler_sPostInput0': S2PostDraws.tex(graded)},
    stencilRef: 1,
  );
  final weights = d.target('smaaWeights', w, h, 'R8G8B8A8_UNORM');
  d.draw(
    'smaaWeights',
    d.program('FX_SMAA_BlendWeight'),
    colors: [S2PostDraws.cleared(weights)],
    depth: sceneDepth,
    blocks: cam,
    textures: {
      'Sampler_sSMAAAreaLookup': const S2FileTexture('smaa_area_lookup'),
      'Sampler_sSMAASearchLookup': const S2FileTexture('smaa_search_lookup'),
      'Sampler_sPostInput0': S2PostDraws.tex(edges),
    },
    stencilRef: 1,
  );
  final out = d.target('smaaOut', w, h, 'R8G8B8A8_UNORM');
  d.draw(
    'smaaFinal',
    d.program('FX_SMAA_Final'),
    colors: [S2PostDraws.cleared(out, srgb: true)],
    depth: sceneDepth,
    blocks: cam,
    textures: {
      'Sampler_sPostInput0': S2PostDraws.tex(graded, srgb: true),
      'Sampler_sPostInput1': S2PostDraws.tex(weights),
    },
  );
  return out;
}

/// FX_FinalResolve letterboxes the frame into the back buffer: offset by
/// half the spare size less one texel, rounded toward zero [ORACLE2 A2
/// capture: 1280 × 720 in 1280 × 800 at y = 39; INF the rule from that one
/// frame].
void _finalResolve(S2Frame f, S2PostDraws d, String resolved) {
  final c = f.context;
  final bw = f.builder.backWidth, bh = f.builder.backHeight;
  final x = (bw - c.width - 1) ~/ 2, y = (bh - c.height - 1) ~/ 2;
  final depth = c.target('backbufferDepth', S2TargetSpec(bw, bh, 'D24S8'));
  d.draw(
    'finalResolve',
    d.program('FX_FinalResolve'),
    colors: [S2PostDraws.cleared(S2Targets.backbuffer, srgb: true)],
    depth: S2Attachment(depth, clearDepth: 1, clearStencil: 0),
    blocks: {'BufferScene': f.scene},
    textures: {'Sampler_sPostInput0': S2PostDraws.tex(resolved, srgb: true)},
    viewport: [
      x.toDouble(),
      y.toDouble(),
      c.width.toDouble(),
      c.height.toDouble(),
      0,
      1,
    ],
  );
}

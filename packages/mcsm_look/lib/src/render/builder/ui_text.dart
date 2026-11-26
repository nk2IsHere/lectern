import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import '../../text/text2_params.dart';
import '../../text/text_layout.dart';
import '../buffers/camera_buffer.dart';
import '../buffers/scene_buffers.dart' show gammaToLinearChannel;
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../frame_source.dart';
import 'frame_builder.dart';
import 'mesh_resources.dart';
import 'text_draws.dart';

// A UI scene's Text2 agents as Minecraft2.exe draws them in its UI view:
// the layout's quads (drop shadows, then glyphs) in one vertex buffer of
// position, UV and colour, drawn twice per font page, the shadows with
// SceneSimple_Texture_AlphaOnly (the page's alpha in the vertex colour) and
// the glyphs with SceneSimple_Texture, both with VERTEX_COLOR, blended over
// the frame without depth. A Screen text (orientation 0) projects its
// anchor through the view's camera into the reference screen and draws
// through an orthographic camera over it; a WorldXYZ text draws through the
// view's camera. [ORACLE2 ep201 Treasure Room Intro, first choice: eids
// 3327, 3343] (formats/s2/frame.md "UI scene views")

/// One text's draws, with what the UI view sorts them by.
class UiTextDraws {
  UiTextDraws(this.layer, this.depth, this.box, this.shadows, this.glyphs);

  /// `Text Render Layer` and the anchor's view depth (a kept world text's
  /// set again each frame from the camera; its users read it at once).
  final int layer;
  double depth;

  /// The Text Background box, drawn before the shadows.
  final DrawPlan? box;
  final List<DrawPlan> shadows, glyphs;
}

final _fonts = <String, TextFont?>{};

TextFont? _font(String dir, String file) =>
    _fonts.putIfAbsent('$dir|$file', () {
      final f = File(sliceFile(dir, 'fonts/${_stem(file)}.json'));
      if (!f.existsSync()) return null;
      return TextFont.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
      );
    });

String _stem(String file) {
  final slash = file.lastIndexOf('/');
  final name = slash < 0 ? file : file.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? name : name.substring(0, dot);
}

/// The exe's text state: no culling or depth, the colour blended by its
/// alpha with the target's alpha kept. [ORACLE2 first choice, eid 3327]
const _textState = DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  blends: [
    Blend(
      enabled: true,
      color: ['srcAlpha', 'invSrcAlpha', 'add'],
      alpha: ['zero', 'zero', 'add'],
      writeMask: 7,
    ),
  ],
);

/// A 3D scene's text state: tested against the scene's depth (reversed,
/// GreaterEqual) without writing it, a constant depth bias of 16 (which
/// the engine cannot set, so its texts draw through a camera that does the
/// bias's work, _depthBiasedCameraRole), blended as the UI's.
/// [ORACLE2
/// ep201 BeaconTown opening credits, cs_radarTalk_1 4.533 s: eids
/// 2876–2886]
const _worldTextState = DrawState(
  cull: 'none',
  depthTest: true,
  depthWrite: false,
  depthFunc: 'greaterEqual',
  depthBias: 16,
  blends: [
    Blend(
      enabled: true,
      color: ['srcAlpha', 'invSrcAlpha', 'add'],
      alpha: ['zero', 'zero', 'add'],
      writeMask: 7,
    ),
  ],
);

/// The draws of Text2 agent [a] in UI view [u], or null when it draws
/// nothing (no text and no background, no font, hidden, or fully
/// transparent). A background draws without text: `ui_overlay`'s fades are
/// an empty text's box, its colour's alpha keyed by ui_overlay_fadeIn and
/// ui_overlay_fadeOut. [LOCAL ui_overlay_fadeOut.chore, ui_overlay_text.prop]
///
/// With [inScene] the text is one of a 3D scene's, drawn into its post
/// colour ([addWorldTexts]): its font pages read through their own colour
/// space and it tests the scene's depth. [ORACLE2 ep201 BeaconTown opening
/// credits: BC3_SRGB views there, BC3_UNORM in the subtitles' UI view]
UiTextDraws? uiTextDraws(BuildFrame u, SceneAgent a, {bool inScene = false}) {
  if (!a.visible) return null;
  // Last frame's draws in this view while what they are made of holds
  // (perf: every draw, its index bytes, resources and blocks, and the
  // placement's camera block, made each frame for the keep to find them
  // the same).
  final keeps = (inScene ? _sceneTextKeeps : _textKeeps)[u.source] ??= {};
  final keep = keeps[a.name] ??= _TextKeep();
  if (keep.holds(u, a)) return keep.again(u);
  final warned = u.context.warnings.length;
  _placedWorld = false;
  _placedBiased = false;
  final made = _textDraws(u, a, inScene);
  // A text that warned is made again each frame, so it warns each frame.
  if (u.context.warnings.length == warned) {
    keep.take(u, a, made);
  } else {
    keep.made = false;
  }
  return made;
}

/// A text's draws in a view as last made, with what they were made from:
/// the agent's keys (by version), text, line, world, the view's camera
/// block and the render size.
final class _TextKeep {
  int? keysVersion;
  Object? keysSet;
  String? text;
  double? line;
  final world = Float32List(16);
  Uint8List? camera;
  int cameraVersion = -1;
  int width = 0, height = 0;
  bool made = false;
  UiTextDraws? draws;

  /// Placed in the world (a WorldXYZ text): it binds the camera by role
  /// and only its depth follows the camera, from its [anchor] (perf: a
  /// scene's signs were made again each frame the camera moved).
  bool inWorld = false;

  /// Drawn through the depth-biased camera (a 3D scene's depth-tested
  /// text): that role, not the plain camera's, needs this frame's bytes
  /// when the draws are given again.
  bool biased = false;
  final anchor = Float64List(3);

  bool holds(BuildFrame u, SceneAgent a) {
    final v = a.keysVersion;
    if (!made ||
        v == null ||
        v != keysVersion ||
        !identical(a.keysSet, keysSet) ||
        (!inWorld &&
            (u.cameraVersion >= 0
                ? u.cameraVersion != cameraVersion
                : !identical(u.camera, camera))) ||
        u.view.width != width ||
        u.view.height != height ||
        a.textLine != line) {
      return false;
    }
    final t = a.text;
    if (!(identical(t, text) || t == text)) return false;
    final w = a.world, kw = world;
    for (var i = 0; i < 16; i++) {
      if (w[i] != kw[i]) return false;
    }
    return true;
  }

  void take(BuildFrame u, SceneAgent a, UiTextDraws? d) {
    made = true;
    keysVersion = a.keysVersion;
    keysSet = a.keysSet;
    text = a.text;
    line = a.textLine;
    world.setAll(0, a.world);
    camera = u.camera;
    cameraVersion = u.cameraVersion;
    width = u.view.width;
    height = u.view.height;
    draws = d;
    inWorld = _placedWorld;
    biased = _placedBiased;
    anchor.setAll(0, _anchor);
  }

  /// [draws] again, their roles given last frame's bytes.
  UiTextDraws? again(BuildFrame u) {
    final d = draws;
    if (d != null && inWorld) {
      // The role the kept draws bind gets this frame's camera: without it
      // the biased one had none after the text's first frame, and the
      // peek's "Stay in Beacontown" (Ep205 #43) drew nowhere.
      biased ? _depthBiasedCameraRole(u) : u.cameraRole();
      d.depth = _viewDepth(u, anchor[0], anchor[1], anchor[2]);
    }
    final screens = u.context.screens;
    if (d == null || screens == null) return d;
    final fb = u.context.frameBlocks;
    if (d.box case final b?) screens.giveAgain(b, fb);
    for (var i = 0; i < d.shadows.length; i++) {
      screens.giveAgain(d.shadows[i], fb);
    }
    for (var i = 0; i < d.glyphs.length; i++) {
      screens.giveAgain(d.glyphs[i], fb);
    }
    return d;
  }
}

final _textKeeps = Expando<Map<String, _TextKeep>>('ui text keeps');
final _sceneTextKeeps = Expando<Map<String, _TextKeep>>('scene text keeps');

UiTextDraws? _textDraws(BuildFrame u, SceneAgent a, bool inScene) {
  // Its layout keys, read again only when its keys may have changed.
  final made = agentMemo(u, a, 'text params', () => Text2Params.read(a.keys));
  // The agent's last params object while its keys give the same values:
  // the layouts are kept by it, and the keys change with values a text
  // doesn't read (an alpha fading every frame laid it out again; perf).
  final last = _params[a.name];
  final p = last != null && (identical(last, made) || last.same(made))
      ? last
      : _params[a.name] = made;
  final text = a.text ?? '';
  if (text.isEmpty && !p.background) return null;
  final fontFile = p.fontFile;
  if (fontFile == null) return null;
  final font = _font(u.builder.assets.dir, fontFile);
  if (font == null) {
    u.context.warnings.add('${a.name}: no font $fontFile');
    return null;
  }
  // The layouts of this parameter object's text, by page, while the text
  // and font hold (perf: a text laid out, and decoded, every frame).
  var memo = _layouts[p];
  if (memo == null ||
      !identical(memo.font, font) ||
      !(identical(memo.raw, text) || memo.raw == text)) {
    if (_layouts.length > 256) _layouts.clear();
    // Lua strings are bytes: the dialog text is UTF-8.
    memo = _layouts[p] = _TextMemo(
      text,
      utf8.decode(latin1.encode(text), allowMalformed: true),
      font,
    );
  }
  final decoded = memo.text;
  // Drawn while its colour's alpha (times Text Alpha Multiply) shows or it
  // has a background, as Text2's draw does (formats/telltale/visual/
  // text.md "Draw state").
  final alpha = p.style.color.w * keyFloat(a.keys, 'Text Alpha Multiply', 1);
  if (!p.background && alpha < 1e-6) return null;
  // The playback: a subtitle shows as much of its page as its line has
  // played (formats/telltale/visual/text.md "Playback"), as S1's do.
  // [ORACLE2 ep201 recap: the exe's frames type the line out]
  final line = a.textLine;
  final playback = textPlayback(
    keyFloat(a.keys, 'Text Percent To Display', 1),
    line,
  );
  var layout = memo.pages[0] ??= _layout(u, p, decoded, font, 0);
  final page = textPage(layout.pageQuads, playback, linked: line != null);
  if (page != layout.page) {
    layout = memo.pages[page] ??= _layout(u, p, decoded, font, page);
  }
  final limit = textQuadLimit(
    layout,
    playback,
    keyFloat(a.keys, 'Text Playback Speed', 5),
  );
  if (layout.quads.isEmpty && !p.background) return null;
  // A 3D scene's text tests the scene's depth unless its Text Depth Test is
  // off (the Cell Xara peek's choice labels draw over Nurm). [INF the key
  // read as its name says; the exe's frame of it is not captured]
  final tested = inScene && keyBool(a.keys, 'Text Depth Test', true);
  final state = tested ? _worldTextState : _textState;
  final camera = _placement(u, a, p, biased: tested);
  if (camera == null) return null;
  final (world, cam, depth) = camera;
  final object = simpleObject(u.index.members[3]!, world);
  // Text Alpha Multiply in the colour's alpha. [INF: the capture's texts
  // all have 1]
  final alphaMul = keyFloat(a.keys, 'Text Alpha Multiply', 1);
  final simple = _simpleBlock(u.index.members[11]!, alphaMul);
  final blocks = {
    'BufferCamera': cam,
    'BufferObject': object,
    'BufferSimple': simple,
    // Our text program's blocks: the glyphs', the shadows' (text_draws).
    'FrameText': _frameText(alphaMul, shadow: false),
    'FrameText shadow': _frameText(alphaMul, shadow: true),
  };
  final shadows = <DrawPlan>[], glyphs = <DrawPlan>[];
  // The pages' and images' vertices, kept with the text while its layout
  // and quad limit hold (perf: every page's quads and vertex bytes a frame).
  if (!identical(memo.drawnLayout, layout) || memo.drawnLimit != limit) {
    memo
      ..drawnLayout = layout
      ..drawnLimit = limit
      ..drawn = _pageVertices(layout, limit)
      ..drawnImages = _imageVertices(layout, limit);
  }
  // The pages' stems and draw labels made once per drawn pages, font and
  // agent (perf: three strings per page a frame).
  final drawn = memo.drawn;
  if (!identical(memo.labelsOf, drawn) ||
      memo.labelsFont != fontFile ||
      memo.labelsAgent != a.name) {
    memo
      ..labelsOf = drawn
      ..labelsFont = fontFile
      ..labelsAgent = a.name
      ..labels = [
        for (final (pf, pg, _, _, _) in drawn) ...[
          '${_stem(pf ?? fontFile)}_page$pg',
          '${a.name} shadows ${pf == null ? '' : '${_stem(pf)} '}p$pg',
          '${a.name} glyphs ${pf == null ? '' : '${_stem(pf)} '}p$pg',
        ],
      ];
  }
  final labels = memo.labels;
  for (var di = 0; di < drawn.length; di++) {
    final (_, _, bytes, shadowCount, quadCount) = drawn[di];
    final glyphCount = quadCount - shadowCount;
    final stem = labels[di * 3];
    final info = u.builder.assets.texture(stem);
    if (info == null) {
      u.context.warnings.add('${a.name}: no font page texture $stem');
      continue;
    }
    // Sampled through a UNORM view, whatever the page's gamma flag.
    // [ORACLE2 first choice, eid 3327: BC3_UNORM]
    final texture = _fileTexture(stem, inScene && info.srgb);
    final sampler = textureSampler(info.samplerState);
    // Shadows then glyphs, without a list of records (perf).
    for (var si = 0; si < 2; si++) {
      final shadow = si == 0;
      final first = shadow ? 0 : shadowCount;
      final count = shadow ? shadowCount : glyphCount;
      if (count == 0) continue;
      _draws(
        shadow ? shadows : glyphs,
        u,
        labels[di * 3 + 1 + si],
        shadow ? 'SceneSimple_Texture_AlphaOnly' : 'SceneSimple_Texture',
        bytes,
        first,
        count,
        blocks,
        texture,
        sampler,
        state,
      );
    }
  }
  // Each inline image draws as a glyph page of its own texture, after the
  // font pages, its drop shadow with the shadows. [INF: the order among
  // a text's pages and images is not captured]
  for (final (name, _, bytes, shadowCount, quadCount) in memo.drawnImages) {
    final stem = _stem(name!);
    final info = u.builder.assets.texture(stem);
    if (info == null) continue;
    final sampler = textureSampler(info.samplerState);
    for (final (shadow, first, count) in [
      (true, 0, shadowCount),
      (false, shadowCount, quadCount - shadowCount),
    ]) {
      if (count == 0) continue;
      _draws(
        shadow ? shadows : glyphs,
        u,
        '${a.name} ${shadow ? 'shadows' : 'glyphs'} $stem',
        shadow ? 'SceneSimple_Texture_AlphaOnly' : 'SceneSimple_Texture',
        bytes,
        first,
        count,
        blocks,
        FileTexture(stem, srgb: info.srgb),
        sampler,
        state,
      );
    }
  }
  // Each draw last frame's again while it draws the same (its label is
  // its slot; perf: a text's quads were new bytes, decoded and bound anew,
  // every frame).
  for (var i = 0; i < shadows.length; i++) {
    shadows[i] = _kept(u, shadows[i]);
  }
  for (var i = 0; i < glyphs.length; i++) {
    glyphs[i] = _kept(u, glyphs[i]);
  }
  final box = p.background ? _box(u, a, p, layout, blocks) : null;
  return UiTextDraws(
    keyFloat(a.keys, 'Text Render Layer', 0).toInt(),
    // A Screen text sorts at the screen's depth. [INF]
    p.orientation == 0 ? 0 : depth,
    box == null ? null : _kept(u, box),
    shadows,
    glyphs,
  );
}

/// [u]'s camera with its clip depth raised by 16 · 2⁻²³ of itself, by role:
/// a 3D scene's texts draw with a constant depth bias of 16 in the exe, 16
/// steps of a 32-bit float depth's mantissa at its exponent, which this
/// scale gives or at most doubles, and the engine has no bias to set
/// (the world text state). Without it a text laid on its page (the Admin
/// Cabin's journal) fights the page for its depth.
Uint8List _depthBiasedCameraRole(BuildFrame u) => _biasedRoles[u] ??= u.context
    .role(u.viewRole('BufferCamera depth biased'), _depthBiased(u.camera));

final _biasedRoles = Expando<Uint8List>('world text camera');

Uint8List _depthBiased(Uint8List camera) {
  // alloc: a frame with a world text, once
  final out = Uint8List.fromList(camera);
  // sViewProjectionMatrix first, row-major for row vectors: its third
  // column is the clip depth (formats/s2/frame.md "BufferCamera").
  // alloc: a frame with a world text, once
  final m = Float32List.sublistView(out, 0, 64);
  for (var r = 0; r < 4; r++) {
    m[r * 4 + 2] *= 1 + 16 / 8388608;
  }
  return out;
}

DrawPlan _kept(BuildFrame u, DrawPlan d) =>
    u.context.screens?.kept(d.label, 0, d, u.context.frameBlocks) ?? d;

/// The text's world matrix (Matrix4 storage), the BufferCamera it draws
/// through and its anchor's view depth: the anchor is the agent's place
/// plus Text Offset and, for any vertical alignment, the snap to the
/// middle, top or bottom of its Extents box (formats/telltale/visual/
/// text.md "Placement"; the subtitle sits 0.8 above its agent [ORACLE2 ep201
/// recap, cs_Enter_16 16.03 s: eid 3685 at y 84.81]); a Screen text's anchor projected
/// into the reference screen (bottom left at the origin) with Text Scale ·
/// Non-Proportional; a WorldXYZ text on its agent, over Pixels Per World
/// Unit. Null when a Screen anchor is behind the camera.
(Float32List, Uint8List, double)? _placement(
  BuildFrame u,
  SceneAgent a,
  Text2Params p, {
  bool biased = false,
}) {
  final w = a.world;
  final off = _vec3(a.keys('Text Offset'));
  if (p.vAlign >= 1 && p.vAlign <= 3) {
    final lo = _vec3(a.keys('Extents Min')), hi = _vec3(a.keys('Extents Max'));
    off.y += (lo.y + hi.y) / 2;
    if (p.vAlign == 1) off.y += (hi.y - lo.y) / 2;
    if (p.vAlign == 3) off.y -= (hi.y - lo.y) / 2;
  }
  final ax = off.x * w[0] + off.y * w[4] + off.z * w[8] + w[12];
  final ay = off.x * w[1] + off.y * w[5] + off.z * w[9] + w[13];
  final az = off.x * w[2] + off.y * w[6] + off.z * w[10] + w[14];
  final vp = Float32List.sublistView(u.camera, 0, 64);
  // Row vectors: clip = (x, y, z, 1) · viewProj.
  final cx = ax * vp[0] + ay * vp[4] + az * vp[8] + vp[12];
  final cy = ax * vp[1] + ay * vp[5] + az * vp[9] + vp[13];
  final cw = _viewDepth(u, ax, ay, az);
  final np = p.nonProportional;
  if (p.orientation != 0) {
    _placedWorld = true;
    _placedBiased = biased;
    _anchor
      ..[0] = ax
      ..[1] = ay
      ..[2] = az;
    final s =
        p.textScale / (p.pixelsPerWorldUnit == 0 ? 100 : p.pixelsPerWorldUnit);
    final m = Float32List(16);
    for (var k = 0; k < 3; k++) {
      final f = [np.x, np.y, np.z][k] * s;
      for (var j = 0; j < 3; j++) {
        m[k * 4 + j] = w[k * 4 + j] * f;
      }
    }
    m
      ..[12] = ax
      ..[13] = ay
      ..[14] = az
      ..[15] = 1;
    return (m, biased ? _depthBiasedCameraRole(u) : u.cameraRole(), cw);
  }
  if (cw <= 1e-6) return null;
  // The reference screen's height holds; its width follows the view's
  // aspect, so a 4:3 reference (module_text2's 800 x 600, the crafting
  // table's Create) draws its glyphs unstretched. [ORACLE2 ep201 Cave Wonders
  // crafting table: the Create label 0.75 the width of an 800-wide screen's]
  final rh = _referenceHeight(a);
  final rw = rh * u.builder.width / u.builder.height;
  final tx = (cx / cw + 1) / 2 * rw, ty = (cy / cw + 1) / 2 * rh;
  final s = p.textScale;
  final m = Float32List(16)
    ..[0] = s * np.x
    ..[5] = s * np.y
    ..[10] = s * np.z
    ..[12] = tx
    ..[13] = ty
    ..[15] = 1;
  return (m, _screenCamera(u, rw, rh), cw);
}

/// The anchor (ax, ay, az)'s clip w through [u]'s camera: its view depth.
double _viewDepth(BuildFrame u, double ax, double ay, double az) {
  final c = u.camera;
  final vp = Float32List.sublistView(c, 0, 64);
  return ax * vp[3] + ay * vp[7] + az * vp[11] + vp[15];
}

/// The last [_placement]'s anchor, whether it placed a world text and
/// whether through the depth-biased camera
/// ([_TextKeep.take] reads them after the text's draws are made).
var _placedWorld = false, _placedBiased = false;
final _anchor = Float64List(3);

/// `Text Reference Screen Size`'s height, S2's default 1080. [ORACLE2 first
/// choice: the button labels' ortho camera] [INF the default]
double _referenceHeight(SceneAgent a) =>
    switch (a.keys('Text Reference Screen Size')) {
      [final num x, final num y, ...] when x > 0 && y > 0 => y.toDouble(),
      _ => 1080,
    };

Vector3 _vec3(Object? v) => switch (v) {
  [final num x, final num y, final num z, ...] => Vector3(
    x.toDouble(),
    y.toDouble(),
    z.toDouble(),
  ),
  {'x': final num x, 'y': final num y, 'z': final num z} => Vector3(
    x.toDouble(),
    y.toDouble(),
    z.toDouble(),
  ),
  final Vector3 x => x,
  _ => Vector3.zero(),
};

/// BufferCamera of the orthographic screen view over a [w] × [h] reference
/// screen: an identity view, depth 0–100, and the exe's screen-camera
/// values (clip planes −1, a field of view of 1 game unit, last view the
/// default camera's). [ORACLE2 first choice, eid 3327]
Uint8List _screenCamera(BuildFrame u, double w, double h) {
  // The size of the target the text's view draws into: the UI views' is
  // the view's, a 3D scene's own texts' the size it is worked out at.
  final b = u.view;
  final (block, _) = buildBufferCamera(
    u.index.members[0]!,
    CameraBufferView(
      rotation: const [0, 0, 0, 1],
      position: const [0, 0, 0],
      // Minus one game unit: the capture's screen camera has negative
      // field-of-view tangents and a positive filter size.
      fovY: -math.pi / 240,
      near: -1,
      far: -1,
      aspect: u.builder.width / u.builder.height,
      width: b.width,
      height: b.height,
      view: _identity,
      prevView: viewMatrix(const [0, 0, 0, 1], const [0, 0, 0]),
      projection: orthoProjection(w, h),
    ),
  );
  return block.bytes;
}

const _identity = <double>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

/// Text Background's box (formats/telltale/visual/text.md "Background
/// box"): the layout's chamfered rectangle as float2 positions, drawn with
/// SceneSimple (no features) in Text Background Color through the text's
/// object and camera, blended as the glyphs. [ORACLE2 ep201 recap,
/// cs_Enter_16 16.03 s: eid 3685, the subtitle's box (0, 0, 0, 0.9)]
DrawPlan? _box(
  BuildFrame u,
  SceneAgent a,
  Text2Params p,
  TextLayout layout,
  Map<String, Uint8List> blocks,
) {
  final box = textBackgroundBox(
    layout,
    minWidth: p.minWidth,
    minHeight: p.minHeight,
    extrudeX: p.extrudeX,
    extrudeY: p.extrudeY,
    hAlign: p.hAlign,
    vAlign: p.vAlign,
  );
  // The exe's SceneSimple in the box's colour, drawn by our text program:
  // each corner white with a white texel, so the colour comes through
  // exactly.
  final n = box.vertices.length ~/ 2;
  // alloc: a box's vertices while it is new (kept draws after).
  final v = ByteData(n * 24);
  for (var k = 0; k < n; k++) {
    v
      ..setFloat32(k * 24, box.vertices[k * 2], Endian.little)
      ..setFloat32(k * 24 + 4, box.vertices[k * 2 + 1], Endian.little)
      ..setUint32(k * 24 + 20, 0xffffffff, Endian.little);
  }
  // alloc: a box's indices while it is new.
  final idx = ByteData(box.indices.length * 2);
  for (final (i, x) in box.indices.indexed) {
    idx.setUint16(i * 2, x, Endian.little);
  }
  final c = p.backgroundColor;
  return textDraw(
    label: '${a.name} background',
    geometry: InlineGeometry(
      v.buffer.asUint8List(),
      24,
      _textRegisters,
      box.indices.length,
      indices: idx.buffer.asUint8List(),
    ),
    camera: blocks['BufferCamera']!,
    object: blocks['BufferObject']!,
    text: frameTextBlock([c.x, c.y, c.z, c.w]),
    texture: _white,
    sampler: const SamplerState(),
    state: _textState,
    viewport: [0, 0, u.view.width.toDouble(), u.view.height.toDouble(), 0, 1],
  );
}

final _white = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList([255, 255, 255, 255]),
);

int _byte(double c) => (c.clamp(0.0, 1.0) * 255 + 0.5).floor();

/// [quads]' vertices (corners TL, BL, BR, TR: position, UV, RGBA8 colour)
/// and how many lead as shadows. The colours go in linear, `powf(c, 2.2)`
/// as the exe takes every colour on PC (formats/s2/frame.md "Colours"),
/// alpha as it is: written through the targets' sRGB views they land as
/// the text's own bytes, the credits' #ffff99 as (254, 254, 153) in the
/// exe's frame. [ORACLE2 ep201 BeaconTown opening credits, cs_radarTalk_1
/// 4.533 s] [ORACLE2 ep201 new game, BeaconTown's subtitles]
(Uint8List, int) _vertices(List<TextQuad> quads) {
  final b = ByteData(quads.length * 4 * 24);
  var at = 0, shadows = 0;
  for (final q in quads) {
    if (q.shadow) shadows++;
    // The colour once a quad, and the corners' UVs without a list of
    // records: per glyph they were a frame's garbage (perf).
    final r = _byte(gammaToLinearChannel(q.color.x));
    final g = _byte(gammaToLinearChannel(q.color.y));
    final bl = _byte(gammaToLinearChannel(q.color.z));
    final a = _byte(q.color.w);
    for (var k = 0; k < 4; k++) {
      // Corners TL, BL, BR, TR: (u0, v0), (u0, v1), (u1, v1), (u1, v0).
      final u = k >= 2 ? q.u1 : q.u0, v = k == 1 || k == 2 ? q.v1 : q.v0;
      b
        ..setFloat32(at, q.corners[k * 2], Endian.little)
        ..setFloat32(at + 4, q.corners[k * 2 + 1], Endian.little)
        ..setFloat32(at + 8, 0, Endian.little)
        ..setFloat32(at + 12, u, Endian.little)
        ..setFloat32(at + 16, v, Endian.little)
        ..setUint8(at + 20, r)
        ..setUint8(at + 21, g)
        ..setUint8(at + 22, bl)
        ..setUint8(at + 23, a);
      at += 24;
    }
  }
  return (b.buffer.asUint8List(), shadows);
}

/// The text's quads [first]…[first] + [count] as draws of U16 indices: one
/// draw while its vertices fit them, else draws of at most 16,384 quads,
/// each over its own part of [vertices], so a long text (the closing
/// credits' 937 lines) draws to its end; the exe's credits show their legal
/// lines at the scroll's end [ORACLE2 ep202 Next Time On].
void _draws(
  List<DrawPlan> into,
  BuildFrame u,
  String label,
  String effect,
  Uint8List vertices,
  int first,
  int count,
  Map<String, Uint8List> blocks,
  TextureRef texture,
  SamplerState sampler,
  DrawState state,
) {
  if ((first + count) * 4 <= 0x10000) {
    final d = _drawRange(
      u,
      label,
      effect,
      vertices,
      first,
      count,
      blocks,
      texture,
      sampler,
      state,
    );
    if (d != null) into.add(d);
    return;
  }
  for (var q = first; q < first + count; q += _maxQuads) {
    final n = math.min(_maxQuads, first + count - q);
    // alloc: a view per part, only for a text past 16,384 quads.
    final part = Uint8List.sublistView(vertices, q * 96, (q + n) * 96);
    final d = _drawRange(
      u,
      label,
      effect,
      part,
      0,
      n,
      blocks,
      texture,
      sampler,
      state,
    );
    if (d != null) into.add(d);
  }
}

/// Quads a draw of U16 indices reaches (four vertices each).
const _maxQuads = 0x4000;

DrawPlan? _drawRange(
  BuildFrame u,
  String label,
  String effect,
  Uint8List vertices,
  int first,
  int count,
  Map<String, Uint8List> blocks,
  TextureRef texture,
  SamplerState sampler,
  DrawState state,
) {
  // The exe's SceneSimple_Texture and its _AlphaOnly (the shadows), drawn
  // by our text program with the same arithmetic.
  final shadow = effect.endsWith('AlphaOnly');
  // alloc: a text's indices while its quads are new (kept draws after).
  final idx = ByteData(count * 12);
  for (var q = 0; q < count; q++) {
    final v = (first + q) * 4;
    for (final (k, i) in const [0, 1, 2, 2, 3, 0].indexed) {
      idx.setUint16((q * 6 + k) * 2, v + i, Endian.little);
    }
  }
  return textDraw(
    label: label,
    geometry: InlineGeometry(
      vertices,
      24,
      _textRegisters,
      count * 6,
      indices: idx.buffer.asUint8List(),
    ),
    camera: blocks['BufferCamera']!,
    object: blocks['BufferObject']!,
    text: blocks[shadow ? 'FrameText shadow' : 'FrameText']!,
    texture: texture,
    sampler: sampler,
    state: state,
    viewport: [0, 0, u.view.width.toDouble(), u.view.height.toDouble(), 0, 1],
  );
}

/// The text vertices' registers: position, texture coordinate, RGBA8 colour.
const _textRegisters = {
  0: ('R32G32B32_FLOAT', 0),
  1: ('R32G32_FLOAT', 12),
  2: ('R8G8B8A8_UNORM', 20),
};

/// Our text program's block for a text of [alpha] (Text Alpha Multiply),
/// its glyphs' or with [shadow] its shadows', the last made kept (perf: a
/// block a text a frame).
Uint8List _frameText(double alpha, {required bool shadow}) {
  final i = shadow ? 1 : 0;
  final had = _lastFrameText[i];
  if (had != null && had.$1 == alpha) return had.$2;
  final bytes = frameTextBlock([1, 1, 1, alpha], shadow: shadow);
  _lastFrameText[i] = (alpha, bytes);
  return bytes;
}

final _lastFrameText = List<(double, Uint8List)?>.filled(2, null);

/// BufferObject of a screen draw (a text, the cursor): its world rows, an
/// identity last world and the members' defaults, which is all the exe's
/// screen draws write. [ORACLE2 first choice, eids 3327, 3422]
Uint8List simpleObject(Map<String, BufferMember> members, Float32List w) {
  final b = ConstantBlock(members);
  for (var r = 0; r < 3; r++) {
    b.set('sWorldMatrix', [w[r], w[4 + r], w[8 + r], w[12 + r]], element: r);
    b.set('sPrevWorldMatrix', [
      for (var c = 0; c < 4; c++) c == r ? 1.0 : 0.0,
    ], element: r);
  }
  b
    ..put('sObjectBrushScaleByVertex', 1)
    ..put('sObjectReflectionMipCount', 1)
    ..set('sEnlightenUVTransform', const [1, 1, 0, 0])
    ..set('sReflectionMatrix0', const [1, 0, 0])
    ..set('sReflectionMatrix1', const [0, 1, 0, 0])
    ..set('sReflectionMatrix2', const [0, 0, 1, 0]);
  return b.bytes;
}

/// [p]'s layout of [decoded] at [page] (the miss path apart: its closures
/// were made on every call; perf).
TextLayout _layout(
  BuildFrame u,
  Text2Params p,
  String decoded,
  TextFont font,
  int page,
) {
  // Inline images (`<texture:dy>`, the tutorials' key glyphs) take their
  // texture's size (formats/telltale/visual/text.md "Inline images").
  (double, double)? imageSize(String name) {
    final i = u.builder.assets.texture(_stem(name));
    return i == null || i.width == 0
        ? null
        : (i.width.toDouble(), i.height.toDouble());
  }

  // `^font:<name>^` markup's fonts (the credits' titles and headings).
  TextFont? fontOf(String file) => _font(u.builder.assets.dir, file);
  return p.layout(
    decoded,
    font,
    page: page,
    imageSize: imageSize,
    fontOf: fontOf,
    minecraft2: true,
  );
}

/// A Text2 parameter object's text as last laid out: the raw and decoded
/// text, the font, the layouts made so far by page, and the vertices last
/// drawn ([drawnLayout] up to [drawnLimit]).
final class _TextMemo {
  _TextMemo(this.raw, this.text, this.font);
  final String raw, text;
  final TextFont font;
  final pages = <int, TextLayout>{};
  TextLayout? drawnLayout;
  int drawnLimit = -1;
  List<_PageVertices> drawn = const [], drawnImages = const [];

  /// [drawn]'s page stems and shadow and glyph labels, three per page, and
  /// what they were made for.
  List<String> labels = const [];
  Object? labelsOf;
  String? labelsFont, labelsAgent;
}

/// A font page's texture, one object per stem and view.
FileTexture _fileTexture(String stem, bool srgb) =>
    (srgb ? _pageTexturesSrgb : _pageTextures)[stem] ??= FileTexture(
      stem,
      srgb: srgb,
    );

final _pageTextures = <String, FileTexture>{};
final _pageTexturesSrgb = <String, FileTexture>{};

/// BufferSimple in white with [alpha]: the last one made while the alpha
/// holds (perf: a block and its list per text a frame).
Uint8List _simpleBlock(Map<String, BufferMember> members, double alpha) {
  final had = _lastSimple;
  if (had != null &&
      identical(had.$1, members) &&
      had.$2 == alpha &&
      had.$2.isNegative == alpha.isNegative) {
    return had.$3;
  }
  final bytes = buildBufferSimple(
    SimpleParams(color: [1, 1, 1, alpha]),
    members,
  ).bytes;
  _lastSimple = (members, alpha, bytes);
  return bytes;
}

(Map<String, BufferMember>, double, Uint8List)? _lastSimple;

/// A font page's (its markup font, page) or an inline image's (its name)
/// quads' vertices: bytes, shadow count, quad count.
typedef _PageVertices = (String?, int, Uint8List, int, int);

/// [layout]'s font pages up to [limit]: the text's own font's pages first,
/// then each markup font's in the order the text names them. [INF the
/// order]
List<_PageVertices> _pageVertices(TextLayout layout, int limit) {
  final pages = <(String?, int)>{
    for (final q in layout.quads)
      if (q.page != -1 && q.font == null) (null, q.page),
  }.toList()..sort((a, b) => a.$2.compareTo(b.$2));
  for (final q in layout.quads) {
    if (q.page != -1 && q.font != null && !pages.contains((q.font, q.page))) {
      pages.add((q.font, q.page));
    }
  }
  return [
    for (final (pf, pg) in pages)
      if (_pageQuads(layout, limit, pf, pg) case final quads
          when quads.isNotEmpty)
        if (_vertices(quads) case (final bytes, final shadowCount))
          (pf, pg, bytes, shadowCount, quads.length),
  ];
}

List<TextQuad> _pageQuads(TextLayout l, int limit, String? pf, int pg) => [
  for (final q in l.quads)
    if (q.page == pg && q.font == pf && q.index < limit) q,
];

/// [layout]'s inline images up to [limit], each its own page.
List<_PageVertices> _imageVertices(TextLayout layout, int limit) {
  final images = {
    for (final q in layout.quads)
      if (q.page == -1 && q.image != null && q.index < limit) q.image!,
  };
  return [
    for (final name in images)
      if ([
            for (final q in layout.quads)
              if (q.image == name && q.index < limit) q,
          ]
          case final quads)
        if (_vertices(quads) case (final bytes, final shadowCount))
          (name, -1, bytes, shadowCount, quads.length),
  ];
}

/// Each text agent's params as [uiTextDraws] keeps them.
final _params = <String, Text2Params>{};

/// [_TextMemo]s by parameter object (agentMemo's, kept while the agent's
/// keys hold); emptied when it grows.
final _layouts = HashMap<Text2Params, _TextMemo>.identity();

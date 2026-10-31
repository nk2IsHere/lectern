import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

/// World-space Text2 agents (module_text2.prop in the game's non-UI scenes;
/// research/2026-10-13/REPORT-text2-render.md): each frame the agent's keys,
/// its resolved dialog text and world transform; a changed layout or
/// placement rebuilds its glyph meshes. The UI scenes' texts stay with the
/// overlay.
class WorldTextBinding {
  WorldTextBinding(
    this._game,
    this._scene,
    this._slice, {
    this.look,
    this.log,
    Iterable<SliceAgent>? agents,
    this.ui = false,
  }) : _agents = agents;

  /// A UI scene's texts (REPORT-ui-from-assets P2), else a 3D scene's.
  /// Screen orientation (0) is drawn through the scene's camera in both.
  final bool ui;

  /// This frame's camera (screen texts need it).
  PerspectiveCamera? _camera;

  /// One scene's entries (a scene host); null: every agent.
  final Iterable<SliceAgent>? _agents;

  final GameView _game;
  final Scene _scene;
  final String _slice;
  final LookBinding? look;
  final void Function(String message)? log;

  final _texts = <String, _WorldText>{};
  // Fonts and texture sizes read once per process (they're immutable; every
  // host's texts share them), by slice and name: a host shown for the first
  // time parsed its fonts in its first frame (perf).
  static final _fonts = <String, TextFont?>{};
  final _reported = <String>{};

  /// A Text2 agent the game created at run time (a cloned menu label, a
  /// menu header): laid out like the scene's own from now on.
  void addAgent(SliceAgent entry) {
    if (!_candidates.contains(entry)) _candidates.add(entry);
  }

  late final _candidates = [
    for (final a in _agents ?? _game.runtime.slice.agents)
      if ((a.json['props'] as List? ?? const []).any(
        (p) => '$p'.toLowerCase() == 'module_text2.prop',
      ))
        a,
  ];

  /// Logs [m] once per [key] (default: the message itself). Messages that
  /// carry per-frame values (alpha, depth, anchor) pass a key without them,
  /// so a moving reticle reports once, not every frame.
  void _report(String m, {String? key}) {
    if (_reported.add(key ?? m)) log?.call('world text: $m');
  }

  bool _busy = false;

  /// Lays out and places every world text for this frame. Page materials
  /// load asynchronously; a frame arriving meanwhile is skipped.
  Future<void> apply({PerspectiveCamera? camera}) {
    _camera = camera;
    if (_busy) return _inflight ?? Future.value();
    _busy = true;
    return _inflight = () async {
      try {
        await _apply();
      } catch (e, st) {
        // A failed frame is reported once and retried on the next.
        _report('failed: $e ${st.toString().split('\n').take(4).join(' | ')}');
      } finally {
        _busy = false;
      }
    }();
  }

  Future<void>? _inflight;

  /// Diagnostics: each text's last built string.
  Map<String, String?> get debugTexts => {
    for (final MapEntry(:key, :value) in _texts.entries)
      key: value.text,
  };

  /// Finishes any pass in flight, then runs a complete one (capture frames:
  /// the page loads finish before the frame renders).
  Future<void> settle({PerspectiveCamera? camera}) async {
    await _inflight;
    await apply(camera: camera ?? _camera);
  }

  Future<void> _apply() async {
    // A copy: agents created at run time join while a pass is in flight.
    for (final entry in [..._candidates]) {
      final name = entry.name;
      // A tagged entry (an episode scene's) shows only as itself.
      final a = entry.scene == null
          ? _game.findAgent(name)
          : _game.agentOf(entry);
      final t = _texts[name];
      if (a == null || a.sceneName.toLowerCase().startsWith('ui_') != ui) {
        t?.draw.node.visible = false;
        continue;
      }
      final values = _AgentValues(_game.runtime, name, entry);
      final w = _texts[name] ??= _WorldText(
        values,
        WorldTextDraw(
          'text:$name',
          pagePath: (_) => '',
          onMaterial: (m) => look?.glow?.blended.add(m),
          screen:
              values.enumOf('Text Orientation', 0) == 0 &&
              Platform.environment['MCSM_TEXT_ZTEST'] == null,
        ),
      );
      if (w.draw.node.parent == null) _scene.add(w.draw.node);
      await _update(a, w);
    }
  }

  /// A slice texture's size in texels (its sidecar), for Text2's inline
  /// images; null when the slice lacks it.
  (double, double)? _textureSize(String t) =>
      _textureSizes.putIfAbsent('$_slice|${t.toLowerCase()}', () {
        final f = File('$_slice/textures/${_stem(t)}.json');
        if (!f.existsSync()) return null;
        final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
        return (
          (j['width'] as num? ?? 0).toDouble(),
          (j['height'] as num? ?? 0).toDouble(),
        );
      });
  static final _textureSizes = <String, (double, double)?>{};

  /// The numbers a text's meshes are built from, this pass ([_update]),
  /// and their bits.
  static final _key = Float64List(45);
  static final _keyBits = _key.buffer.asUint64List();

  Future<void> _update(ViewAgent a, _WorldText w) async {
    final v = w.values;
    final orientation = v.enumOf('Text Orientation', 0);
    final fontFile = v.handle('Text Font');
    // The dialog text, resolved now (one isolate) or by the sim.
    final raw = _game.resolveText(a);
    final sceneHidden = _game.activeScene(a.sceneName)?.hidden ?? false;
    // Lua strings are bytes: the dialog text is UTF-8.
    if (raw != w.raw) {
      w
        ..raw = raw
        ..decoded = utf8.decode(latin1.encode(raw), allowMalformed: true);
    }
    final text = w.decoded;
    final color = v.vec4('Text Color', Vector4(1, 1, 1, 1));
    final alphaMul = v.number('Text Alpha Multiply', 1);
    // The background box draws on empty text when it has a minimum size, and
    // whatever the text alpha (0x6d444a–0x6d44ef).
    final background = v('Text Background') == true;
    final minW = v.number('Text Min Width', 0) * 100;
    final minH = v.number('Text Min Height', 0) * 100;
    final boxOnly =
        background && text.isEmpty && (minW >= 1e-6 || minH >= 1e-6);
    final visible =
        !sceneHidden &&
        v('Runtime: Visible') != false &&
        fontFile != null &&
        (boxOnly ||
            (text.isNotEmpty && (background || color.w * alphaMul >= 1e-6)));
    if (!visible) {
      if (ui && text.isNotEmpty) {
        _report(
          '${a.name}: hidden (scene hidden $sceneHidden, visible '
          '${v('Runtime: Visible')}, font $fontFile, alpha ${color.w * alphaMul})',
          key: '${a.name}: hidden',
        );
      }
      w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
      return;
    }
    // Screen (0) is drawn in any scene, as the exe's layout does (0x6d3f1d:
    // the anchor through the scene's camera): Ep104's item-placement
    // tooltips (`ui_crafting_promptLookAt`, "Look At <item>") are Screen
    // texts on agents of a 3D scene. Until 2026-10-24 only UI scenes drew
    // them, so the cottage basement's hopper showed four empty grey boxes
    // (run 20261024-201458 dump 10).
    final screen = orientation == 0;
    if (orientation != 2 && !screen) {
      _report(
        '${a.name}: orientation $orientation is not drawn (WorldXYZ and '
        'Screen only)',
      );
      w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
      return;
    }
    if (!screen && v('Text Depth Test') == false) {
      _report('${a.name}: Depth Test false is drawn depth-tested');
    }
    final font = _fonts.putIfAbsent('$_slice|$fontFile', () {
      final f = File('$_slice/fonts/${_stem(fontFile)}.json');
      if (!f.existsSync()) {
        _report('no font $fontFile in the slice');
        return null;
      }
      return TextFont.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
      );
    });
    if (font == null) return;
    // The key setters (REPORT-text2-render §1).
    var shadowHeight = v.number('Text Shadow Height', 0);
    if (shadowHeight < 0.1) shadowHeight = 0;
    final hAlign = v.enumOf('Text Alignment Horizontal', 1);
    final vAlign = v.enumOf('Text Alignment Vertical', 2);
    final width = v.number('Text Width', 0) * 100;
    final style = TextLayoutStyle(
      color: color,
      shadowColor: v.vec4('Text Shadow Color', Vector4(0, 0, 0, 1)),
      kerning: v.number('Text Kerning', 1),
      leading: v.number('Text Leading', 1),
      skew: v.number('Text Skew', 0),
      shadowHeight: shadowHeight,
      glyphScale: v.number('Text Glyph Scale', 1),
      imageColor: v.vec4('Text Image Color', Vector4(1, 1, 1, 1)),
      imageScale: v.number('Text Image Scale', 1),
    );
    // The WorldXYZ transform (0x6d3c80): Text Offset (+ the Selectable
    // extents snap for any vertical alignment), rotated, unscaled; the mesh
    // scaled by Non-Proportional · Text Scale / Pixels Per World Unit.
    final off = v.vec3('Text Offset', Vector3.zero());
    if (vAlign >= 1 && vAlign <= 3) {
      final lo = v.vec3('Extents Min', Vector3.zero());
      final hi = v.vec3('Extents Max', Vector3.zero());
      off.y += (lo.y + hi.y) / 2;
      if (vAlign == 1) off.y += (hi.y - lo.y) / 2;
      if (vAlign == 3) off.y -= (hi.y - lo.y) / 2;
    }
    final ppwu = v.number('Text Pixels Per World Unit', 100);
    final np = v.vec3('Text Scale Non-Proportional', Vector3(1, 1, 1));
    final Matrix4 model;
    if (screen) {
      // Screen (0x6d3f1d–0x6d4416): the anchor projected through the scene
      // camera, the text drawn by an ortho camera over the reference screen
      // (scaled by Text Scale · Non-Proportional, no z-test). A plane parallel
      // to the image plane at the anchor's view depth d, at 2·d·tan(fov/2) /
      // refH world units per reference pixel, projects the same.
      final cam = _camera;
      final anchor = _game.runtime.world.worldOf(a.name).transformed3(off);
      if (cam == null) {
        _report('${a.name}: no camera');
        w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
        return;
      }
      Vector3 mirror(Vector3 x) => Vector3(x.x, x.y, -x.z);
      final fwd = (cam.target - cam.position)..normalize();
      // flutter_scene's screen right for a camera looking along fwd.
      final right = cam.up.cross(fwd)..normalize();
      final up = fwd.cross(right)..normalize();
      final d = (mirror(anchor) - cam.position).dot(fwd);
      if (d <= 1e-6) {
        _report(
          '${a.name}: behind the camera (d $d)',
          key: '${a.name}: behind the camera',
        );
        w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
        return;
      }
      _report(
        '${a.name}: screen text at depth ${d.toStringAsFixed(2)}, anchor '
        '${mirror(anchor).storage.map((x) => x.toStringAsFixed(2)).toList()}, '
        'eye ${cam.position.storage.map((x) => x.toStringAsFixed(2)).toList()}, '
        'fwd ${fwd.storage.map((x) => x.toStringAsFixed(2)).toList()}, '
        'up ${up.storage.map((x) => x.toStringAsFixed(2)).toList()}, '
        'fov ${(cam.fovRadiansY * 57.2958).toStringAsFixed(1)}',
        key: '${a.name}: screen text',
      );
      final refH = v.vec2('Text Reference Screen Size', (800, 600)).$2;
      final k =
          2 *
          d *
          libm.tan(cam.fovRadiansY / 2) /
          (refH == 0 ? 600 : refH) *
          v.number('Text Scale', 1);
      final r = mirror(right)..scale(k * np.x);
      final u = mirror(up)..scale(k * np.y);
      final f = mirror(fwd)..scale(k * np.z);
      model = Matrix4.columns(
        Vector4(r.x, r.y, r.z, 0),
        Vector4(u.x, u.y, u.z, 0),
        Vector4(f.x, f.y, f.z, 0),
        Vector4(anchor.x, anchor.y, anchor.z, 1),
      );
    } else {
      final s = v.number('Text Scale', 1) / (ppwu == 0 ? 100 : ppwu);
      model = _game.runtime.world.worldOf(a.name)
        ..translateByVector3(off)
        ..scaleByVector3(Vector3(np.x * s, np.y * s, np.z * s));
    }
    final maxLines = v.number('Text Max Lines To Display', 0).toInt();
    // The playback (REPORT-text2-render §6.4): a subtitle's text shows as
    // much of its page as its line has played (0x6d1e20, 0x6d45ef).
    final line = _game.textLineOf(a);
    final playback = textPlayback(v.number('Text Percent To Display', 1), line);
    final speed = v.number('Text Playback Speed', 5);
    var page = w.page;
    var limit = w.limit;
    final extrude = (
      math.max(v.number('Text Extrude X', 2), 0.0),
      math.max(v.number('Text Extrude Y', 2), 0.0),
    );
    // What the meshes are built from (compared as bits: the string key it
    // replaces told values apart by their decimal forms, i.e. the same).
    final k = _key;
    var n = 0;
    k[n++] = hAlign.toDouble();
    k[n++] = vAlign.toDouble();
    k[n++] = width;
    k[n++] = style.kerning;
    k[n++] = style.leading;
    k[n++] = style.skew;
    k[n++] = style.shadowHeight;
    k[n++] = style.glyphScale;
    k[n++] = style.imageScale;
    for (final v in [style.imageColor, color, style.shadowColor]) {
      for (var j = 0; j < 4; j++) {
        k[n++] = v.storage[j];
      }
    }
    for (var j = 0; j < 16; j++) {
      k[n++] = model.storage[j];
    }
    k[n++] = maxLines.toDouble();
    k[n++] = background ? 1 : 0;
    k[n++] = minW;
    k[n++] = minH;
    k[n++] = extrude.$1;
    k[n++] = extrude.$2;
    final pageAt = n++, limitAt = n++;
    k[pageAt] = page.toDouble();
    k[limitAt] = limit.toDouble();
    assert(n == k.length);
    final prev = w.keyBits;
    bool sameKey() {
      var same = text == w.text && fontFile == w.font && prev != null;
      for (var j = 0; same && j < _keyBits.length; j++) {
        same = _keyBits[j] == prev![j];
      }
      return same;
    }

    // The page and the quads shown follow the layout's page table: when
    // only they may have moved, the last layout tells (re-laid out when the
    // page changes, as 0x6d2760 does).
    TextLayout layoutPage(int p) => layoutText(
      text,
      font,
      style,
      width: width,
      hAlign: hAlign,
      vAlign: vAlign,
      maxLines: maxLines,
      page: p,
      imageSize: _textureSize,
    );
    var layout = w.layout;
    k[pageAt] = w.page.toDouble();
    k[limitAt] = w.limit.toDouble();
    if (layout == null || !sameKey()) layout = layoutPage(w.page);
    page = textPage(layout.pageQuads, playback, linked: line != null);
    if (page != layout.page) layout = layoutPage(page);
    limit = textQuadLimit(layout, playback, speed);
    k[pageAt] = page.toDouble();
    k[limitAt] = limit.toDouble();
    if (!sameKey()) {
      w
        ..text = text
        ..font = fontFile
        ..keyBits = Uint64List.fromList(_keyBits)
        ..layout = layout
        ..page = page
        ..limit = limit;
      final all = layout.pageQuads[layout.page + 1];
      final shown = limit >= all
          ? layout
          : TextLayout(
              layout.lines,
              [
                for (final q in layout.quads)
                  if (q.index < limit) q,
              ],
              boxMinX: layout.boxMinX,
              boxMinY: layout.boxMinY,
              boxMaxX: layout.boxMaxX,
              boxMaxY: layout.boxMaxY,
              pageQuads: layout.pageQuads,
              page: layout.page,
            );
      w.draw.pagePath = (i) => '$_slice/fonts/${_stem(fontFile)}/$i.png';
      w.draw.imagePath = (t) {
        final f = File('$_slice/textures/${_stem(t)}.png');
        return f.existsSync() ? f.path : null;
      };
      await w.draw.set(shown, model);
      await w.draw.setBox(
        background
            ? textBackgroundBox(
                layout,
                minWidth: minW,
                minHeight: minH,
                extrudeX: extrude.$1,
                extrudeY: extrude.$2,
                hAlign: hAlign,
                vAlign: vAlign,
              )
            : null,
        model,
      );
    }
    if (background) {
      // Background Color with alpha × Background Alpha Multiply (0x9bee79).
      final bg = v.vec4('Text Background Color', Vector4(0, 0, 0, 1));
      w.draw.setBoxColor(
        Vector4(
          bg.x,
          bg.y,
          bg.z,
          bg.w * v.number('Text Background Alpha Multiply', 1),
        ),
        look?.exposure ?? 1,
      );
    }
    // Text2's layer is its own "Text Render Layer" (RenderObject_Text2's key
    // callback 0x6d3a28 → 0x6bc170 sets the render object's layer, +0x20);
    // it doesn't read "Render Layer". The closing credits' text (10) drew
    // under the mine layers (7) at 0.
    w.draw
      ..layer = v.number('Text Render Layer', 0).toInt()
      ..update(
        visible: true,
        exposure: look?.exposure ?? 1,
        alphaMultiply: alphaMul,
        // Back faces culled unless Double Sided (module_text2 default true;
        // every episode's ui_openingCredits.prop sets it false).
        doubleSided: v('Text Double Sided') != false,
      );
  }

  static String _stem(String file) {
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }
}

class _WorldText {
  _WorldText(this.values, this.draw);
  final _AgentValues values;
  final WorldTextDraw draw;

  /// What the meshes were last built from: the text, its font and the
  /// layout and placement numbers' bits ([WorldTextBinding._key]).
  String? text;
  String? font;
  Uint64List? keyBits;

  /// The last layout, its page and the quad bound drawn (the playback).
  TextLayout? layout;
  int page = 0;
  int limit = 0;

  /// The last dialog text (Lua bytes) and its UTF-8 decoding.
  String? raw;
  String decoded = '';
}

/// An agent's property: a chore or direct write, else the scene's value,
/// else its props' (by name or Symbol).
class _AgentValues {
  _AgentValues(this._rt, this._agent, this._entry);
  final Runtime _rt;
  final String _agent;
  final SliceAgent _entry;

  Object? call(String key) {
    final v = _rt.properties(_agent, entry: _entry);
    if (v.has(key)) return v[key];
    final sym = symbolOf(key);
    if (v.has(sym)) return v[sym];
    return _rt.slice.agentValueOf(_entry, key);
  }

  double number(String k, double d) => switch (this(k)) {
    final num n => n.toDouble(),
    _ => d,
  };

  int enumOf(String k, int d) => switch (this(k)) {
    {'mVal': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => d,
  };

  String? handle(String k) => switch (this(k)) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  List<double>? _floats(String k) => switch (this(k)) {
    final Vector4 x => [x.x, x.y, x.z, x.w],
    final Vector3 x => [x.x, x.y, x.z],
    final List<Object?> l when l.every((e) => e is num) => [
      for (final e in l) (e as num).toDouble(),
    ],
    _ => null,
  };

  /// A Vector2 key as (x, y).
  (double, double) vec2(String k, (double, double) d) => switch (_floats(k)) {
    final f? when f.length >= 2 => (f[0], f[1]),
    _ => d,
  };

  Vector3 vec3(String k, Vector3 d) => switch (_floats(k)) {
    final f? when f.length >= 3 => Vector3(f[0], f[1], f[2]),
    _ => d,
  };

  Vector4 vec4(String k, Vector4 d) => switch (_floats(k)) {
    final f? when f.length >= 4 => Vector4(f[0], f[1], f[2], f[3]),
    final f? when f.length == 3 => Vector4(f[0], f[1], f[2], 1),
    _ => d,
  };
}

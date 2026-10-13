import 'dart:convert';
import 'dart:io';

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
  }) : _agents = agents;

  /// One scene's entries (a scene host); null: every agent.
  final Iterable<SliceAgent>? _agents;

  final GameSession _game;
  final Scene _scene;
  final String _slice;
  final LookBinding? look;
  final void Function(String message)? log;

  final _texts = <String, _WorldText>{};
  final _fonts = <String, TextFont?>{};
  final _reported = <String>{};
  late final _candidates = [
    for (final a in _agents ?? _game.runtime.slice.agents)
      if ((a.json['props'] as List? ?? const []).any(
        (p) => '$p'.toLowerCase() == 'module_text2.prop',
      ))
        a,
  ];

  void _report(String m) {
    if (_reported.add(m)) log?.call('world text: $m');
  }

  bool _busy = false;

  /// Lays out and places every world text for this frame. Page materials
  /// load asynchronously; a frame arriving meanwhile is skipped.
  Future<void> apply() async {
    if (_busy) return;
    _busy = true;
    try {
      await _apply();
    } finally {
      _busy = false;
    }
  }

  Future<void> _apply() async {
    for (final entry in _candidates) {
      final name = entry.name;
      // A tagged entry (an episode scene's) shows only as itself.
      final a = entry.scene == null
          ? _game.scenes.findAgent(name)
          : _game.scenes.agentOf(entry);
      final t = _texts[name];
      if (a == null ||
          !a.alive ||
          a.scene.name.toLowerCase().startsWith('ui_')) {
        t?.draw.node.visible = false;
        continue;
      }
      final w = _texts[name] ??= _WorldText(
        _AgentValues(_game.runtime, name, entry),
        WorldTextDraw(
          'text:$name',
          pagePath: (_) => '',
          onMaterial: (m) => look?.glow?.blended.add(m),
        ),
      );
      if (w.draw.node.parent == null) _scene.add(w.draw.node);
      await _update(a, w);
    }
  }

  Future<void> _update(GameAgent a, _WorldText w) async {
    final v = w.values;
    final orientation = v.enumOf('Text Orientation', 0);
    final fontFile = v.handle('Text Font');
    _game.texts[a]?.resolve();
    final raw = _game.textOf(a);
    // Lua strings are bytes: the dialog text is UTF-8.
    final text = utf8.decode(latin1.encode(raw), allowMalformed: true);
    final color = v.vec4('Text Color', Vector4(1, 1, 1, 1));
    final alphaMul = v.number('Text Alpha Multiply', 1);
    final visible =
        !a.scene.hidden &&
        v('Runtime: Visible') != false &&
        text.isNotEmpty &&
        fontFile != null &&
        color.w * alphaMul >= 1e-6;
    if (!visible) {
      w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
      return;
    }
    if (orientation != 2) {
      _report(
        '${a.name}: orientation $orientation is not drawn (only WorldXYZ)',
      );
      w.draw.update(visible: false, exposure: 1, alphaMultiply: alphaMul);
      return;
    }
    if (v('Text Depth Test') == false) {
      _report('${a.name}: Depth Test false is drawn depth-tested');
    }
    final font = _fonts.putIfAbsent(fontFile, () {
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
    final s = v.number('Text Scale', 1) / (ppwu == 0 ? 100 : ppwu);
    final model = _game.runtime.world.worldOf(a.name)
      ..translateByVector3(off)
      ..scaleByVector3(Vector3(np.x * s, np.y * s, np.z * s));
    final key = [
      text,
      fontFile,
      hAlign,
      vAlign,
      width,
      style.kerning,
      style.leading,
      style.skew,
      style.shadowHeight,
      style.glyphScale,
      color.storage.join(','),
      style.shadowColor.storage.join(','),
      model.storage.join(','),
    ].join('|');
    if (key != w.key) {
      w.key = key;
      final layout = layoutText(
        text,
        font,
        style,
        width: width,
        hAlign: hAlign,
        vAlign: vAlign,
      );
      w.draw.pagePath = (i) => '$_slice/fonts/${_stem(fontFile)}/$i.png';
      await w.draw.set(layout, model);
    }
    w.draw.update(
      visible: true,
      exposure: look?.exposure ?? 1,
      alphaMultiply: alphaMul,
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
  String? key;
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

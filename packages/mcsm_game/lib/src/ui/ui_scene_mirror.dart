// The mirror binding of PrismUI: every agent of one hidden UI scene, also
// the agents that its Lua makes while it runs, as one item of a screen each
// (`PrismUI.Bind(screen, "", "", "mirror", scene)`). It only reads.
import 'dart:typed_data';

import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

import '../lua/lua_text.dart';
import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'ui_place.dart';

/// The numbers an agent of a mirror publishes, by index into its kept
/// values: [agentPlace]'s components 1 to 6, then its scene's priority and
/// the agent's Render Layer,
/// its colours as 0xAARRGGBB, the UI material's alpha and light intensity,
/// and a text agent's Text keys.
enum _Key {
  x,
  y,
  sx,
  sy,
  roll,
  alpha,
  priority,
  layer,
  tint,
  diffuse,
  matAlpha,
  light,
  textScale,
  textColor,
  align,
  valign,
  width,
  ox,
  oy,
}

final _keyNames = [for (final k in _Key.values) k.name];

final _layer = symbolOfLua('Render Layer');
final _tint = symbolOfLua('Render Diffuse Color');
final _font = symbolOfLua('Text Font');
final _scale = symbolOfLua('Text Scale');
final _color = symbolOfLua('Text Color');
final _hAlign = symbolOfLua('Text Alignment Horizontal');
final _vAlign = symbolOfLua('Text Alignment Vertical');
final _width = symbolOfLua('Text Width');
final _offset = symbolOfLua('Text Offset');
final _mesh = symbolOfLua('D3D Mesh');

/// The runtime keys of S2's UI material, `material_ui_base`, that its
/// meshes' agents inherit (formats/s2/materials.md "Runtime properties").
final _matDiffuse = symbolOfLua('material_ui_base - Diffuse Color');
final _matAlpha = symbolOfLua('material_ui_base - Alpha');
final _matLight = symbolOfLua('material_ui_base - Light Intensity');

/// One mirrored agent's last written values, NaN before the first.
final class _Mirrored {
  // alloc: an agent's kept values, made when it first shows in the mirror
  _Mirrored(this.agent) : values = Float64List(_Key.values.length) {
    // alloc: the NaN filled in once, made when the agent first shows
    values.fillRange(0, values.length, double.nan);
  }

  final GameAgent agent;
  final Float64List values;
  int shown = -1;
  String? mesh, font, rawText;

  /// The texture instances of the agent's meshes and their item keys
  /// (`tex.<stem>`), with the texture each drew with last.
  List<String>? textures, textureKeys;
  List<String?>? drawn;
}

/// Every agent of the scene [scene] as an item of its own, named as the
/// agent, with the keys that the screens of a mirrored scene draw from:
/// `shown`, `x`, `y`, `sx`, `sy`, `roll` and `alpha` ([agentPlace]),
/// `priority` (its scene's render priority), `layer`, `mesh`, `tint` (Render Diffuse Color), `diffuse`, `matAlpha`
/// and `light` (the UI material's Diffuse Color, Alpha and Light
/// Intensity), `tex.<stem>` (the texture each texture instance draws with
/// now, '' while hidden) and for a text agent `text`, `font`, `textScale`,
/// `textColor`, `align`, `valign`, `width`, `ox` and `oy`. Several scenes
/// may mirror into one screen. An agent that ends loses its item.
final class UiSceneMirror {
  // alloc: the mirror's scene name, made when a mod file loads
  UiSceneMirror(String scene) : _scene = scene.toLowerCase();

  final String _scene;
  // alloc: the mirrored agents, made when a mod file loads
  final _mirrored = <GameAgent, _Mirrored>{};
  int _liveVersion = -1;
  GameScene? _found;

  GameScene? _find(GameSession s) {
    final live = s.scenes.liveVersion;
    if (_liveVersion == live) return _found;
    _liveVersion = live;
    return _found = s.scenes.scene(_scene);
  }

  /// Writes the scene's agents as [s]'s tick left them to [screen] of [m].
  void read(GameSession s, UiModel m, String screen) {
    final scene = _find(s);
    _dropEnded(m, screen, scene);
    if (scene == null || !scene.active) return;
    final agents = scene.agents;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (!a.alive) continue;
      // alloc: an agent's kept values, made at its first read
      _read(s, m, screen, _mirrored[a] ??= _Mirrored(a));
    }
  }

  // alloc-cold: only on a tick that ends an agent of the scene.
  void _dropEnded(UiModel m, String screen, GameScene? scene) {
    if (_mirrored.isEmpty) return;
    var ended = false;
    for (final a in _mirrored.keys) {
      if (!a.alive || !identical(a.scene, scene)) {
        ended = true;
        break;
      }
    }
    if (!ended) return;
    _mirrored.removeWhere((a, _) {
      final gone = !a.alive || !identical(a.scene, scene);
      if (gone) m.removeItem(screen, a.name);
      return gone;
    });
  }

  void _read(GameSession s, UiModel m, String screen, _Mirrored r) {
    final a = r.agent;
    final props = s.propsOf(a);
    final mesh = _file(props.get(_mesh)?.value);
    final font = _file(props.get(_font)?.value);
    // Cameras, lights and groups draw nothing and get no item.
    if (mesh == null && font == null && r.shown < 0) return;
    final item = a.name;
    final drawn = agentShown(s, a);
    if ((drawn ? 1 : 0) != r.shown) {
      r.shown = drawn ? 1 : 0;
      m.set(screen, item, 'shown', drawn);
    }
    if (!drawn) return;
    for (var c = 1; c <= 6; c++) {
      _num(m, screen, r, _Key.values[c - 1], agentPlace(s, a, c));
    }
    _num(m, screen, r, _Key.priority, a.scene.renderPriority.toDouble());
    _num(m, screen, r, _Key.layer, _number(props.get(_layer)?.value));
    _num(m, screen, r, _Key.tint, _argb(props.get(_tint)?.value));
    _num(m, screen, r, _Key.diffuse, _argb(props.get(_matDiffuse)?.value));
    _num(m, screen, r, _Key.matAlpha, _number(props.get(_matAlpha)?.value));
    _num(m, screen, r, _Key.light, _number(props.get(_matLight)?.value));
    if (mesh != r.mesh) {
      r
        ..mesh = mesh
        ..textures = null
        ..textureKeys = null
        ..drawn = null;
      m.set(screen, item, 'mesh', mesh);
    }
    _textures(s, m, screen, r);
    if (font == null) return;
    if (font != r.font) {
      r.font = font;
      m.set(screen, item, 'font', font);
    }
    final raw = s.textOf(a);
    if (raw != r.rawText) {
      r.rawText = raw;
      // alloc: a changed text only
      m.set(screen, item, 'text', luaText(raw));
    }
    _num(m, screen, r, _Key.textScale, _number(props.get(_scale)?.value));
    _num(m, screen, r, _Key.textColor, _argb(props.get(_color)?.value));
    _num(m, screen, r, _Key.align, _enum(props.get(_hAlign)?.value));
    _num(m, screen, r, _Key.valign, _enum(props.get(_vAlign)?.value));
    _num(m, screen, r, _Key.width, _number(props.get(_width)?.value));
    final o = props.get(_offset)?.value;
    _num(m, screen, r, _Key.ox, _component(o, 0));
    _num(m, screen, r, _Key.oy, _component(o, 1));
  }

  /// Writes the texture each texture instance of the agent's meshes draws
  /// with now under `tex.<stem>`, '' while the game hides it.
  void _textures(GameSession s, UiModel m, String screen, _Mirrored r) {
    final names = r.textures ??= _texturesOf(r.agent, r.mesh);
    if (names.isEmpty) return;
    // alloc: an agent's texture keys, made at its first read
    final keys = r.textureKeys ??= [for (final t in names) 'tex.$t'];
    // alloc: an agent's last textures, made at its first read
    final last = r.drawn ??= List<String?>.filled(names.length, null);
    final o = s.textureOverridesOf(r.agent);
    for (var i = 0; i < names.length; i++) {
      final t = o == null
          ? names[i]
          : (o.hidden(names[i]) ? '' : o.textureFor(names[i]));
      if (t == last[i]) continue;
      last[i] = t;
      m.set(screen, r.agent.name, keys[i], t);
    }
  }

  /// The texture instances of [a]'s meshes. An agent that the game's Lua
  /// made has none in the manifest: its [mesh] draws the texture of its own
  /// name, as each S2 UI mesh does (the UI survey, "Assets for the S2
  /// look").
  // alloc-cold: once per agent.
  static List<String> _texturesOf(GameAgent a, String? mesh) {
    // alloc: an agent's texture names, made at its first read
    final listed = [
      for (final m in (a.data.json['meshes'] as List?) ?? const [])
        if (m case {'textures': final List t})
          for (final name in t)
            if (name is String) _stem(name),
    ];
    // alloc: an agent's texture names, made at its first read
    return listed.isEmpty && mesh != null ? [_stem(mesh)] : listed;
  }

  static String _stem(String t) {
    final dot = t.lastIndexOf('.');
    return dot < 0 ? t : t.substring(0, dot);
  }

  void _num(UiModel m, String screen, _Mirrored r, _Key key, double v) {
    final kept = r.values[key.index];
    if (kept == v || (kept.isNaN && v.isNaN)) return;
    r.values[key.index] = v;
    // alloc: a changed value boxed for the model
    m.set(screen, r.agent.name, _keyNames[key.index], v);
  }
}

String? _file(Object? v) => switch (v) {
  {'file': final String f} => f,
  _ => null,
};

double _number(Object? v) => v is num ? v.toDouble() : double.nan;

double _component(Object? v, int i) => switch (v) {
  final List l when l.length > i && l[i] is num => (l[i] as num).toDouble(),
  {'x': final num x, 'y': final num y} => (i == 0 ? x : y).toDouble(),
  _ => double.nan,
};

double _enum(Object? v) => switch (v) {
  {'mVal': final num n} => n.toDouble(),
  final num n => n.toDouble(),
  _ => double.nan,
};

/// A colour (r, g, b, a from 0 to 1) as 0xAARRGGBB, NaN when [v] is none.
double _argb(Object? v) {
  if (v is! List || v.length < 4) return double.nan;
  return ((_byte(v[3]) << 24) |
          (_byte(v[0]) << 16) |
          (_byte(v[1]) << 8) |
          _byte(v[2]))
      .toDouble();
}

int _byte(Object? e) => ((e as num) * 255).round().clamp(0, 255);

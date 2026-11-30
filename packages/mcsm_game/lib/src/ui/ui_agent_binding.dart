// The whole-agent and chore bindings of PrismUI. A screen drawn from a
// hidden UI scene reads an agent's place, box, look and text, or a chore's
// play, in one binding (`PrismUI.Bind(screen, item, "", "agent", name)` and
// `"chore"`). They only read, and the texts they take were resolved by the
// tick itself.
import 'dart:typed_data';

import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

import '../lua/lua_text.dart';
import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'text2.dart' show textLineProgress;

/// The z of the UI scenes' cameras, whose view is 10.795 units high at
/// z 0 (a vertical field of view of 15 degrees,
/// formats/telltale/engine-api/dialog.md).
const _uiCameraZ = 41.0;

/// The numbers an agent binding publishes, by index into its kept values.
enum _Key {
  x,
  y,
  bx,
  by,
  w,
  h,
  alpha,
  color,
  textScale,
  reveal,
  align,
  valign,
  width,
  ox,
  oy,
  refH,
  textAlpha,
  speed,
}

/// The model's key of each [_Key].
final _keyNames = [for (final k in _Key.values) k.name];

final _visible = symbolOfLua('Runtime: Visible');
final _alpha = symbolOfLua('Render Constant Alpha');
final _alphaMultiply = symbolOfLua('Render Constant Alpha Multiply');
final _color = symbolOfLua('Text Color');
final _scale = symbolOfLua('Text Scale');
final _font = symbolOfLua('Text Font');
final _extentsMin = symbolOfLua('Extents Min');
final _extentsMax = symbolOfLua('Extents Max');
final _width = symbolOfLua('Text Width');
final _hAlign = symbolOfLua('Text Alignment Horizontal');
final _vAlign = symbolOfLua('Text Alignment Vertical');
final _offset = symbolOfLua('Text Offset');
final _reference = symbolOfLua('Text Reference Screen Size');
final _textAlpha = symbolOfLua('Text Alpha Multiply');
final _speed = symbolOfLua('Text Playback Speed');

/// An agent of a hidden UI scene bound whole to an item. Its keys are
/// `visible` (the agent and its scene shown), `alpha`, `rollover` (the
/// cursor over it), `x` and `y` (its place), `bx`, `by`, `w` and `h` (its
/// selection box's centre and size), `texture` and `texture2` (the pictures
/// that its first mesh draws now with its first and second texture) and,
/// for a text agent, `text`, `color` (0xAARRGGBB), `textScale`, `reveal` (a
/// subtitle's shown part), `align`, `valign`, `width`, `ox` and `oy` (its
/// Text Alignment, Width and Offset). Places and sizes are in UI units with
/// y up and 0 at the screen's centre, the screen 10.795 units high.
final class UiAgentBinding {
  UiAgentBinding(this.agent);

  final String agent;

  GameAgent? _found;
  int _liveVersion = -1;

  /// The last values written, NaN before the first. An unchanged value is
  /// not written again, which boxes nothing on a steady frame.
  // alloc: the binding's kept values, made when a mod file loads
  final _values = Float64List(_Key.values.length)
    // alloc: the binding's kept values, made when a mod file loads
    ..fillRange(0, _Key.values.length, double.nan);
  int _shown = -1, _rollover = -1;
  String? _rawText, _texture, _texture2;

  /// Extents Min x, y and Max x, y, then the Text Offset, of the agent
  /// read.
  static final _scratch = Float64List(4);

  GameAgent? _find(GameSession s) {
    final live = s.scenes.liveVersion;
    final a = _found;
    if (a != null && a.alive && _liveVersion == live) return a;
    _liveVersion = live;
    return _found = s.scenes.findAgent(agent);
  }

  /// Writes the agent's values as [s]'s tick left them to [item] of
  /// [screen] in [m].
  void read(GameSession s, UiModel m, String screen, String item) {
    final a = _find(s);
    final props = a == null ? null : s.propsOf(a);
    final shown =
        a != null &&
        !a.hidden &&
        a.scene.active &&
        !a.scene.hidden &&
        props!.get(_visible)?.value != false;
    if ((shown ? 1 : 0) != _shown) {
      _shown = shown ? 1 : 0;
      m.set(screen, item, 'visible', shown);
    }
    if (a == null || props == null || !shown) return;
    // The UI cameras look down −z. A point at depth z scales by
    // 41 / (cz − z) about the view's centre.
    var cx = 0.0, cy = 0.0, cz = _uiCameraZ;
    if (a.scene.camera?.world.$1 case final c?) {
      cx = c.x;
      cy = c.y;
      cz = c.z;
    }
    final p = a.world.$1;
    final k = cz - p.z > 1e-6 ? _uiCameraZ / (cz - p.z) : 1.0;
    final x = (p.x - cx) * k, y = (p.y - cy) * k;
    _num(m, screen, item, _Key.x, x);
    _num(m, screen, item, _Key.y, y);
    final e = _scratch;
    if (_vec2Into(props.get(_extentsMin)?.value, e, 0) &&
        _vec2Into(props.get(_extentsMax)?.value, e, 2)) {
      _num(m, screen, item, _Key.bx, x + (e[0] + e[2]) / 2 * k);
      _num(m, screen, item, _Key.by, y + (e[1] + e[3]) / 2 * k);
      _num(m, screen, item, _Key.w, (e[2] - e[0]) * k);
      _num(m, screen, item, _Key.h, (e[3] - e[1]) * k);
    }
    final ca = props.get(_alpha)?.value;
    final alpha = ca is num && ca >= 0
        ? ca * ((props.get(_alphaMultiply)?.value as num?) ?? 1)
        : 1.0;
    _num(m, screen, item, _Key.alpha, alpha.toDouble());
    final over = identical(a, s.controls.rollover);
    if ((over ? 1 : 0) != _rollover) {
      _rollover = over ? 1 : 0;
      m.set(screen, item, 'rollover', over);
    }
    final tex = _textureOf(s, a, 0);
    if (tex != _texture) {
      _texture = tex;
      m.set(screen, item, 'texture', tex);
    }
    final tex2 = _textureOf(s, a, 1);
    if (tex2 != _texture2) {
      _texture2 = tex2;
      m.set(screen, item, 'texture2', tex2);
    }
    if (props.get(_font) == null) return;
    final raw = s.textOf(a);
    if (raw != _rawText) {
      _rawText = raw;
      // alloc: a changed text only
      m.set(screen, item, 'text', luaText(raw));
    }
    final c = _color4(props.get(_color)?.value);
    if (c >= 0) _num(m, screen, item, _Key.color, c);
    if (props.get(_scale)?.value case final num v) {
      _num(m, screen, item, _Key.textScale, v.toDouble());
    }
    if (props.get(_width)?.value case final num v) {
      _num(m, screen, item, _Key.width, v.toDouble());
    }
    _num(m, screen, item, _Key.align, _enum(props.get(_hAlign)?.value, 2));
    _num(m, screen, item, _Key.valign, _enum(props.get(_vAlign)?.value, 2));
    if (_vec2Into(props.get(_offset)?.value, e, 0)) {
      _num(m, screen, item, _Key.ox, e[0]);
      _num(m, screen, item, _Key.oy, e[1]);
    }
    if (props.get(_speed)?.value case final num v) {
      _num(m, screen, item, _Key.speed, v.toDouble());
    }
    if (props.get(_textAlpha)?.value case final num v) {
      _num(m, screen, item, _Key.textAlpha, v.toDouble());
    }
    if (_vec2Into(props.get(_reference)?.value, e, 0) && e[1] > 0) {
      _num(m, screen, item, _Key.refH, e[1]);
    }
    // alloc: the subtitle's progress, boxed by the shared helper
    if (textLineProgress(a) case final r?) {
      _num(m, screen, item, _Key.reveal, r);
    }
  }

  /// The texture that texture [n] of the agent's first mesh draws with
  /// now, a stem, or null without one.
  static String? _textureOf(GameSession s, GameAgent a, int n) {
    final base = switch (a.data.json['meshes']) {
      [{'textures': final List t}, ...] when t.length > n && t[n] is String =>
        t[n] as String,
      _ => null,
    };
    if (base == null) return null;
    final o = s.textureOverridesOf(a);
    return o == null ? _stems[base] ??= _stem(base) : o.textureFor(base);
  }

  static final _stems = <String, String>{};

  // alloc-cold: once per texture name.
  static String _stem(String t) {
    final dot = t.lastIndexOf('.');
    return dot < 0 ? t : t.substring(0, dot);
  }

  void _num(UiModel m, String screen, String item, _Key key, double v) {
    if (_values[key.index] == v) return;
    _values[key.index] = v;
    // alloc: a changed value boxed for the model
    m.set(screen, item, _keyNames[key.index], v);
  }
}

/// A chore bound to an item by its name. Its keys are `playing` and, while
/// it plays, the `time` and `length` of the last controller that plays it.
final class UiChoreBinding {
  // alloc: the chore's file name, made when a mod file loads
  UiChoreBinding(String chore) : _file = '${chore.toLowerCase()}.chore';

  final String _file;
  double _time = double.nan, _length = double.nan;
  int _playing = -1;

  /// Writes the chore's play as [s]'s tick left it to [item] of [screen]
  /// in [m].
  void read(GameSession s, UiModel m, String screen, String item) {
    var playing = false;
    var time = 0.0, length = 0.0;
    // alloc: the playing chores' iterator, while a chore binding is read
    for (final inst in s.runtime.engine.playing) {
      if (!_sameName(inst.data.name, _file)) continue;
      playing = true;
      time = inst.controller.time;
      length = inst.controller.length;
    }
    if ((playing ? 1 : 0) != _playing) {
      _playing = playing ? 1 : 0;
      m.set(screen, item, 'playing', playing);
    }
    if (!playing) return;
    if (time != _time) {
      // alloc: a changed value boxed for the model
      m.set(screen, item, 'time', _time = time);
    }
    if (length != _length) {
      // alloc: a changed value boxed for the model
      m.set(screen, item, 'length', _length = length);
    }
  }
}

/// [a] equals the lower-case [lower], ignoring case, without a new string.
bool _sameName(String a, String lower) {
  if (a.length != lower.length) return false;
  for (var i = 0; i < a.length; i++) {
    var c = a.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5a) c += 0x20;
    if (c != lower.codeUnitAt(i)) return false;
  }
  return true;
}

/// Writes the x and y of a vector value [v] to out[at] and out[at + 1].
/// Returns false when [v] is no vector.
bool _vec2Into(Object? v, Float64List out, int at) {
  switch (v) {
    case [final num x, final num y, ...]:
      out[at] = x.toDouble();
      out[at + 1] = y.toDouble();
      return true;
    case {'x': final num x, 'y': final num y}:
      out[at] = x.toDouble();
      out[at + 1] = y.toDouble();
      return true;
  }
  return false;
}

/// A colour (r, g, b, a from 0 to 1) as 0xAARRGGBB in a double, −1 when
/// [v] is no colour.
double _color4(Object? v) {
  if (v is! List || v.length < 4) return -1;
  return ((_byte(v[3]) << 24) |
          (_byte(v[0]) << 16) |
          (_byte(v[1]) << 8) |
          _byte(v[2]))
      .toDouble();
}

/// An enum value's number (its `mVal`), [fallback] without one.
double _enum(Object? v, double fallback) => switch (v) {
  {'mVal': final num n} => n.toDouble(),
  final num n => n.toDouble(),
  _ => fallback,
};

int _byte(Object? e) => ((e as num) * 255).round().clamp(0, 255);

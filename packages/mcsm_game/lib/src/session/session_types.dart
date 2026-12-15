part of 'session.dart';

/// Whether a choice is keyed "Choice - Default" (the timeout's pick).
bool _isDefault(FlowChild c) {
  final crc = symbolOfLua('Choice - Default');
  return (c.props.user?.props ?? const <FlowProp>[]).any(
    (p) => p.key.crc == crc && p.value == true,
  );
}

/// A registered choice's "Choice Display Text" language id (its
/// presentation set: its own, or a visited case's), if it has one.
int? _displayTextId(ChoiceInstance c) {
  final v = c.presentation?[kChoiceDisplayText]?.value;
  if (v is Map && v['mID'] is num) return (v['mID'] as num).toInt();
  return null;
}

/// The session's slice: a chore the converter's data can't load plays as a
/// missing one, logged once by name, instead of failing the frame.
/// The session's slice class (snapshots register its codec by it).
Type sessionSliceType() => _SessionSlice;

class _SessionSlice extends SliceIndex {
  _SessionSlice(super.root, this._log);
  final void Function(String) _log;
  final _bad = <String>{};

  @override
  ChoreData? chore(String file) {
    try {
      return super.chore(file);
    } on FormatException catch (e) {
      if (_bad.add(file.toLowerCase())) {
        _log('ScriptError: $file: unreadable chore: ${e.message}');
      }
      return null;
    }
  }
}

/// The runtime world's anchors are the session's agent nodes (the exe's one
/// node per agent): chore movers write them, Lua's setters move them.
class _SessionNodes implements AgentNodesInPlace {
  _SessionNodes(this.s);
  final GameSession s;

  GameAgent? _live(String agent) {
    final a = s.scenes.findAgent(agent);
    return a != null && a.alive ? a : null;
  }

  @override
  JointValue? anchor(String agent) {
    final a = _live(agent);
    if (a == null) return null;
    // Straight from the node's lists (the same values localPos/localQuat
    // wrap): one value per agent while they hold (GameAgent.anchorValue).
    return a.anchorValue;
  }

  @override
  bool anchorInto(String agent, Quaternion q, Vector3 t) {
    final a = _live(agent);
    if (a == null) return false;
    // The values of [GameAgent.anchorValue].
    final at = a.localTransform;
    q.setValues(at[3], at[4], at[5], at[6]);
    t.setValues(at[0], at[1], at[2]);
    return true;
  }

  @override
  void setAnchor(String agent, JointValue v) =>
      setAnchorParts(agent, v.rotation, v.translation);

  @override
  void setAnchorParts(String agent, Quaternion r, Vector3 t) {
    final a = _live(agent);
    if (a == null) return;
    final px = f32(t.x), py = f32(t.y), pz = f32(t.z);
    final qx = f32(r.x), qy = f32(r.y), qz = f32(r.z), qw = f32(r.w);
    // The same values as the agent holds: its lists kept (perf: two lists
    // and their objects per anchored agent a frame, and the anchor's memo
    // made again since it keys on the lists).
    // Read typed (the position and rotation views box each read).
    final at = a.localTransform;
    if (_same(at[0], px) &&
        _same(at[1], py) &&
        _same(at[2], pz) &&
        _same(at[3], qx) &&
        _same(at[4], qy) &&
        _same(at[5], qz) &&
        _same(at[6], qw)) {
      return;
    }
    a.setLocal(px, py, pz, qx, qy, qz, qw);
  }

  /// The same double, signs of zero included.
  static bool _same(double a, double b) =>
      a == b && a.isNegative == b.isNegative;
}

/// How the PC cursor draws (see formats/telltale/engine-api/input.md,
/// "Cursor"): a [size]² window-pixel
/// quad whose top-left is (mouse x + [offsetX], mouse y − [offsetY]),
/// tinted by [color] (RGBA), no depth, after every scene.
class CursorLook {
  const CursorLook({
    required this.texture,
    required this.size,
    required this.offsetX,
    required this.offsetY,
    required this.color,
  });

  /// The texture's stem (`ui_cursor_default`; the slice's
  /// `textures/<stem>.ktx2`).
  final String texture;
  final double size, offsetX, offsetY;
  final List<double> color;
}

/// One agent's slot-0 texture instances as the Shader* calls left them (see
/// formats/telltale/visual/materials.md, "Shader texture overrides"): an
/// instance is known by its own (original) texture stem.
class TextureOverrides implements TextureSwaps {
  final _by = <String, String>{};
  String? _all;
  final _hidden = <String>{};

  @override
  int get version => _version;
  int _version = 0;

  void snapWrite(SnapWriter w) {
    w
      ..map(_by, w.str, w.str)
      ..strOrNull(_all)
      ..strs(_hidden);
  }

  void snapRead(SnapReader r) {
    r.mapInto(_by, r.str, r.str);
    _all = r.strOrNull();
    r.setInto(_hidden, r.str);
    _version++;
  }

  static String stemOf(String texture) {
    final dot = texture.lastIndexOf('.');
    return dot < 0 ? texture : texture.substring(0, dot);
  }

  /// The texture the instance of [stem] draws with (a stem).
  @override
  String textureFor(String stem) =>
      _by[stemOf(stem).toLowerCase()] ?? _all ?? stem;

  /// Whether the sets drawn with [stem]'s instance are hidden.
  @override
  bool hidden(String stem) => _hidden.contains(stemOf(stem).toLowerCase());

  /// `ShaderOverrideTexture(a, old, new)`.
  void overrideTexture(String old, String texture) {
    _by[stemOf(old).toLowerCase()] = stemOf(texture);
    _version++;
  }

  /// `ShaderOverrideAllTextures(a, new)`: every instance.
  void overrideAll(String texture) {
    _by.clear();
    _all = stemOf(texture);
    _version++;
  }

  /// `ShaderRestoreAllTextures(a)`: every instance back to its own.
  void restoreAll() {
    _by.clear();
    _all = null;
    _version++;
  }

  /// `ShaderHideTexture(a, tex, hide)`.
  void hide(String texture, bool hide) {
    final k = stemOf(texture).toLowerCase();
    hide ? _hidden.add(k) : _hidden.remove(k);
    _version++;
  }
}

/// A shipped debug menu button (DebugMenu_AddButton): its grid place, label,
/// the scene script it loads (null for a heading) and the Lua it runs first.
class DebugMenuEntry {
  const DebugMenuEntry(
    this.column,
    this.row,
    this.text,
    this.script,
    this.command,
  );
  final int column, row;
  final String text;
  final String? script, command;
}

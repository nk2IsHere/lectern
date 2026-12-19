// The agent and chore bindings of PrismUI. A screen drawn from a hidden UI
// scene reads one agent whole (`PrismUI.Bind(screen, item, "", "agent",
// name)`), every agent of a scene (`"mirror"`, ui_scene_mirror.dart) or a
// chore's play (`"chore"`). They only read, and the texts they take were
// resolved by the tick itself.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

import 'ui_legacy_material.dart';
import 'ui_place.dart';

/// The numbers an agent publishes, by index into its kept values:
/// [agentPlace]'s components in their order, its scene's priority, then its
/// own.
enum _Key {
  x,
  y,
  sx,
  sy,
  roll,
  alpha,
  xx,
  xy,
  yx,
  yy,
  zx,
  zy,
  cx,
  cy,
  cz,
  cxx,
  cxy,
  cxz,
  cyx,
  cyy,
  cyz,
  czx,
  czy,
  czz,
  cf,
  priority,
  layer,
  tint,
  diffuse,
  matAlpha,
  light,
  bx0,
  by0,
  bx1,
  by1,
  textScale,
  textColor,
  textShadow,
  textAlpha,
  align,
  valign,
  width,
  ox,
  oy,
  speed,
  refH,
  reveal,
  list,
  textList,
  uvV,
  uvU,
  bg,
  bgMinW,
  bgMinH,
  bgExX,
  bgExY,
}

final _keyNames = [for (final k in _Key.values) k.name];

final _layer = symbolOfLua('Render Layer');
final _tint = symbolOfLua('Render Diffuse Color');
final _mesh = symbolOfLua('D3D Mesh');
final _extentsMin = symbolOfLua('Extents Min');
final _extentsMax = symbolOfLua('Extents Max');
final _font = symbolOfLua('Text Font');
final _scale = symbolOfLua('Text Scale');
final _color = symbolOfLua('Text Color');
final _shadowColor = symbolOfLua('Text Shadow Color');
final _textAlpha = symbolOfLua('Text Alpha Multiply');
final _hAlign = symbolOfLua('Text Alignment Horizontal');
final _vAlign = symbolOfLua('Text Alignment Vertical');
final _width = symbolOfLua('Text Width');
final _offset = symbolOfLua('Text Offset');
final _speed = symbolOfLua('Text Playback Speed');
final _reference = symbolOfLua('Text Reference Screen Size');
final _background = symbolOfLua('Text Background');
final _backgroundColor = symbolOfLua('Text Background Color');
final _backgroundAlpha = symbolOfLua('Text Background Alpha Multiply');
final _minWidth = symbolOfLua('Text Min Width');
final _minHeight = symbolOfLua('Text Min Height');
final _extrudeX = symbolOfLua('Text Extrude X');
final _extrudeY = symbolOfLua('Text Extrude Y');

/// The keys of the UI view's draw lists that the items' `list` (a mesh's)
/// and `textList` (a text's) give: 0 the blended list, 1 After
/// Post-Effects', 2 After Anti-Aliasing's (formats/s2/frame.md "UI scene
/// views").
final _afterPost = symbolOfLua('Render After Post-Effects');
final _afterAa = symbolOfLua('Render After Anti-Aliasing');
final _textAfterPost = symbolOfLua('Text Render After Post-Effects');

/// The runtime key of `material_ui_base`'s texture offset along v (the
/// items' `uvV`), which
/// the list buttons' select chores key to 0.25, the atlas's selected row
/// [LOCAL S2 material_ui_base.prop, ui_listButton_select.chore]. S1's list
/// buttons and toggles key their own material's key to 0.25 for the same
/// row [LOCAL S1 ui_listButton_select.chore, ui_listToggle_select.chore].
const _uvV = 0xfc0d83d00b18325a, _uvVLegacy = 0x84e643798f5fcdda;

/// The texture offset along u of S1's materials (the items' `uvU`), which
/// S1's slider select chore keys to 0.5, the selected handle's half of its
/// texture [LOCAL S1 ui_listSlider_select.chore].
const _uvULegacy = 0x402ef46e98bfe6bd;

/// The runtime keys of S2's UI material, `material_ui_base`, that its
/// meshes' agents inherit (formats/s2/materials.md "Runtime properties").
final _matDiffuse = symbolOfLua('material_ui_base - Diffuse Color');
final _matAlpha = symbolOfLua('material_ui_base - Alpha');
final _matLight = symbolOfLua('material_ui_base - Light Intensity');

/// One agent's values as an item of a screen, each written when it
/// changed: `shown`, [agentPlace]'s components `x` to `cf`, `priority`,
/// `layer`, `mesh`, the colours `tint`, `diffuse`, `matAlpha` and `light`,
/// the selection box `bx0` to `by1`, `rollover`, the textures `texture`,
/// `texture2` and `tex.<stem>` ('' while hidden), the runtime Diffuse Color
/// of each texture's material `col.<stem>`, `list`, `textList`, `uvV` and
/// `uvU` (the keys above). A text agent adds `font`, `text`, `textScale`,
/// `textColor`, `textShadow`, `textAlpha`, `align`, `valign`, `width`,
/// `ox`, `oy`, `speed`, `refH`, `reveal` and, with a Text Background, `bg`
/// (its colour times its alpha multiply), `bgMinW`, `bgMinH`, `bgExX` and
/// `bgExY`. Colours are 0xAARRGGBB.
final class UiAgentReader {
  UiAgentReader(this.agent, {this.joint = ''})
    // alloc: an agent's kept values, made when it is first read
    : _values = Float64List(_Key.values.length) {
    // alloc: the NaN filled in once, made when the agent is first read
    _values.fillRange(0, _values.length, double.nan);
  }

  final GameAgent agent;

  /// The agent's "Runtime: Visible", read again only when it may have moved.
  // alloc: once per agent reader
  final _shownWatch = ShownWatch();

  /// The one joint of the agent's skeleton that its mesh is skinned to, or
  /// '' ([agentPlace]).
  final String joint;
  final Float64List _values;
  int _shown = -1, _rollover = -1;
  String? _lastMesh, _lastFont, _rawText, _texture, _texture2;

  /// The texture instances of the agent's meshes, their item keys, the
  /// item keys of their materials' colours and the texture each drew with
  /// last.
  List<String>? _textures, _textureKeys, _colorKeys;
  List<String?>? _drawn;

  /// Each texture's material key as last read, whether a shader override
  /// came after it, and the overrides' version then.
  List<Object?>? _legacySeen;
  List<bool>? _overrideWins;
  int _overridesSeen = -1;

  /// The colour each texture's material drew with last.
  Float64List? _colors;

  static final _scratch = Float64List(4);

  /// With `MCSM_UI_PARTS=1`, the reads of agents that are hidden, that are
  /// unchanged and that are read, their count and their ticks.
  static final readStats = Platform.environment['MCSM_UI_PARTS'] == '1'
      ? Int64List(10)
      : null;

  /// Adds the ticks since [t] to [stats] at [k] and returns the time now.
  static int _lap(Int64List stats, int k, int t) {
    final now = _clock.elapsedTicks;
    stats[k] += now - t;
    return now;
  }

  static final _clock = Stopwatch()..start();

  /// Whether [agent] draws a mesh or a text: cameras, lights and groups do
  /// not.
  static bool draws(GameSession s, GameAgent agent) {
    final props = s.propsOf(agent);
    return props.get(_mesh) != null || props.get(_font) != null;
  }

  /// Writes the agent's values as [s]'s tick left them to [item] of
  /// [screen] in [m].
  void read(GameSession s, UiModel m, String screen, String item) {
    final stats = readStats;
    if (stats == null) return _read(s, m, screen, item);
    final t0 = _clock.elapsedTicks;
    _read(s, m, screen, item);
    stats[_kind]++;
    stats[3 + _kind] += _clock.elapsedTicks - t0;
  }

  /// The kind of the last read for [readStats]: hidden, unchanged or read.
  int _kind = 0;

  void _read(GameSession s, UiModel m, String screen, String item) {
    final a = agent;
    final drawn = _shownWatch.shown(s, a);
    if ((drawn ? 1 : 0) != _shown) {
      _shown = drawn ? 1 : 0;
      m.set(screen, item, 'shown', drawn);
    }
    if (!drawn) {
      _held = false;
      _kind = 0;
      return;
    }
    final moved = _unchanged(s, a);
    if (moved == 0) {
      _kind = 1;
      return;
    }
    _kind = 2;
    final st = readStats;
    var t = st == null ? 0 : _clock.elapsedTicks;
    if (moved & _placeMoved != 0) {
      final place = agentPlaces(s, a, joint);
      for (var c = 0; c < placeComponents; c++) {
        _num(m, screen, item, _Key.values[c], place?[c] ?? double.nan);
      }
    }
    if (st != null) t = _lap(st, 6, t);
    if (moved & _keysMoved == 0) return;
    if (st != null) st[9]++;
    final props = s.propsOf(a);
    _num(m, screen, item, _Key.priority, a.scene.renderPriority.toDouble());
    _num(m, screen, item, _Key.layer, _number(props.get(_layer)?.value));
    _num(m, screen, item, _Key.tint, _argb(props.get(_tint)?.value));
    _num(m, screen, item, _Key.diffuse, _argb(props.get(_matDiffuse)?.value));
    _num(m, screen, item, _Key.matAlpha, _number(props.get(_matAlpha)?.value));
    _num(m, screen, item, _Key.light, _number(props.get(_matLight)?.value));
    _num(
      m,
      screen,
      item,
      _Key.list,
      props.get(_afterAa)?.value == true
          ? 2
          : props.get(_afterPost)?.value == true
          ? 1
          : 0,
    );
    _num(
      m,
      screen,
      item,
      _Key.uvV,
      _number((props.get(_uvV) ?? props.get(_uvVLegacy))?.value),
    );
    _num(m, screen, item, _Key.uvU, _number(props.get(_uvULegacy)?.value));
    final e = _scratch;
    if (_vec2Into(props.get(_extentsMin)?.value, e, 0) &&
        _vec2Into(props.get(_extentsMax)?.value, e, 2)) {
      _num(m, screen, item, _Key.bx0, e[0]);
      _num(m, screen, item, _Key.by0, e[1]);
      _num(m, screen, item, _Key.bx1, e[2]);
      _num(m, screen, item, _Key.by1, e[3]);
    }
    final over = identical(a, s.controls.rollover);
    if ((over ? 1 : 0) != _rollover) {
      _rollover = over ? 1 : 0;
      m.set(screen, item, 'rollover', over);
    }
    final mesh = _file(props.get(_mesh)?.value);
    if (mesh != _lastMesh) {
      _lastMesh = mesh;
      _textures = _textureKeys = _colorKeys = _drawn = null;
      _runtimeKeys = _ownLegacy = null;
      _legacySeen = _overrideWins = null;
      _overridesSeen = -1;
      _legacy = null;
      _legacyRead = false;
      _colors = null;
      m.set(screen, item, 'mesh', mesh);
    }
    if (st != null) t = _lap(st, 7, t);
    _readTextures(s, m, screen, item);
    if (st != null) t = _lap(st, 8, t);
    final font = _file(props.get(_font)?.value);
    if (font == null) return;
    _num(
      m,
      screen,
      item,
      _Key.textList,
      props.get(_textAfterPost)?.value == true ? 2 : 0,
    );
    if (font != _lastFont) {
      _lastFont = font;
      m.set(screen, item, 'font', font);
    }
    final raw = s.textOf(a);
    if (raw != _rawText) {
      _rawText = raw;
      // alloc: a changed text only
      m.set(screen, item, 'text', luaText(raw));
    }
    _num(m, screen, item, _Key.textScale, _number(props.get(_scale)?.value));
    _num(m, screen, item, _Key.textColor, _argb(props.get(_color)?.value));
    _num(
      m,
      screen,
      item,
      _Key.textShadow,
      _argb(props.get(_shadowColor)?.value),
    );
    _num(
      m,
      screen,
      item,
      _Key.textAlpha,
      _number(props.get(_textAlpha)?.value),
    );
    _num(m, screen, item, _Key.align, _enum(props.get(_hAlign)?.value));
    _num(m, screen, item, _Key.valign, _enum(props.get(_vAlign)?.value));
    _num(m, screen, item, _Key.width, _number(props.get(_width)?.value));
    if (_vec2Into(props.get(_offset)?.value, e, 0)) {
      _num(m, screen, item, _Key.ox, e[0]);
      _num(m, screen, item, _Key.oy, e[1]);
    }
    _num(m, screen, item, _Key.speed, _number(props.get(_speed)?.value));
    if (_vec2Into(props.get(_reference)?.value, e, 0) && e[1] > 0) {
      _num(m, screen, item, _Key.refH, e[1]);
    }
    // alloc: the subtitle's progress, boxed by the shared helper
    if (textLineProgress(a) case final r?) {
      _num(m, screen, item, _Key.reveal, r);
    }
    final bg = props.get(_background)?.value == true;
    var colour = double.nan;
    if (bg) {
      colour = _argb(props.get(_backgroundColor)?.value);
      final k = _number(props.get(_backgroundAlpha)?.value);
      if (!colour.isNaN && !k.isNaN) {
        final c = colour.toInt();
        final a = ((c >>> 24) * k).round().clamp(0, 255);
        colour = ((a << 24) | (c & 0xFFFFFF)).toDouble();
      }
      _num(m, screen, item, _Key.bgMinW, _number(props.get(_minWidth)?.value));
      _num(m, screen, item, _Key.bgMinH, _number(props.get(_minHeight)?.value));
      _num(m, screen, item, _Key.bgExX, _number(props.get(_extrudeX)?.value));
      _num(m, screen, item, _Key.bgExY, _number(props.get(_extrudeY)?.value));
    }
    _num(m, screen, item, _Key.bg, colour);
  }

  /// The inputs of the last full read that [_unchanged] compares. They
  /// are, in order, the versions of the agent's and its camera's
  /// properties, the agent's and the camera's places in the world of 7
  /// numbers each, the render width and height, the scene's priority, the
  /// rollover, the texture overrides' version and 1 for a camera.
  // alloc: an agent's kept inputs, made when it is first read
  final _inputs = Float64List(_inputCount);
  GameAgent? _inputCamera;
  TextureOverrides? _inputOverrides;

  /// True while [_inputs] hold the inputs of the last read, which drew.
  bool _held = false;

  static const _inputCount = 22;
  static final _now = Float64List(_inputCount);

  /// Returns which parts of the read changed since the last one, as
  /// [_placeMoved] and [_keysMoved], 0 when neither: every value that
  /// [read] writes comes from the inputs in [_inputs] and the text. The
  /// place reads the agent's keys and its camera's, both their places and
  /// the render size. The keys, the textures and the text read the agent's
  /// keys, its scene's priority, the rollover, its texture overrides and
  /// its text. Keeps the inputs of a read that goes on. A skinned joint's
  /// pose and a subtitle's progress change without a version, and their
  /// agents read in full each frame.
  int _unchanged(GameSession s, GameAgent a) {
    if (joint.isNotEmpty || a.textLine != null) return _placeMoved | _keysMoved;
    final cam = peekCamera(a.scene);
    final o = s.textureOverridesOf(a);
    final now = _now;
    now
      ..[0] = s.propsOf(a).deepVersion.toDouble()
      ..[1] = cam == null ? -1 : s.propsOf(cam).deepVersion.toDouble()
      ..[16] = s.display.renderWidth.toDouble()
      ..[17] = s.display.renderHeight.toDouble()
      ..[18] = a.scene.renderPriority.toDouble()
      ..[19] = identical(a, s.controls.rollover) ? 1 : 0
      ..[20] = o == null ? -1 : o.version.toDouble()
      ..[21] = cam != null && cam.isCamera ? 1 : 0;
    a.worldInto(now, 2);
    if (cam != null) {
      cam.worldInto(now, 9);
    } else {
      for (var i = 9; i < 16; i++) {
        now[i] = 0;
      }
    }
    final kept = _inputs;
    if (!_held) {
      kept.setAll(0, now);
      _inputCamera = cam;
      _inputOverrides = o;
      _held = true;
      return _placeMoved | _keysMoved;
    }
    var moved = now[0] == kept[0] ? 0 : _placeMoved | _keysMoved;
    if (!identical(cam, _inputCamera) ||
        now[1] != kept[1] ||
        now[21] != kept[21]) {
      moved |= _placeMoved;
    }
    for (var i = 2; moved & _placeMoved == 0 && i < 18; i++) {
      if (now[i] != kept[i]) moved |= _placeMoved;
    }
    if (!identical(o, _inputOverrides) ||
        now[18] != kept[18] ||
        now[19] != kept[19] ||
        now[20] != kept[20] ||
        (_lastFont != null && s.textOf(a) != _rawText)) {
      moved |= _keysMoved;
    }
    if (moved == 0) return 0;
    kept.setAll(0, now);
    _inputCamera = cam;
    _inputOverrides = o;
    return moved;
  }

  /// The parts of a read that [_unchanged] finds moved.
  static const _placeMoved = 1, _keysMoved = 2;

  /// Writes the texture each texture instance of the agent's meshes draws
  /// with now, under `tex.<stem>` and for the first two under `texture`
  /// and `texture2`.
  void _readTextures(GameSession s, UiModel m, String screen, String item) {
    final names = _textures ??= _texturesOf(s, agent, _lastMesh);
    if (names.isEmpty) return;
    // alloc: an agent's texture keys, made at its first read
    final keys = _textureKeys ??= _keysOf('tex.', names);
    // alloc: an agent's last textures, made at its first read
    final last = _drawn ??= List<String?>.filled(names.length, null);
    final o = s.textureOverridesOf(agent);
    final runtime = _runtimeKeys;
    // alloc: an agent's material keys, made at its first read
    final legacy = _ownLegacy ??= _legacyKeysOf(s, names);
    for (var i = 0; i < names.length; i++) {
      var t = o == null
          ? names[i]
          : (o.hidden(names[i]) ? '' : o.textureFor(names[i]));
      // S1's material keys of the texture and a shader override: the one
      // set last draws. "ui_crafting_cursor - Texture" is the held item's
      // picture that Crafting.lua puts on the crafting cursor [LOCAL S1
      // Crafting.lua SetCursorFromItem], where S1's weapon HUD keeps its
      // scene's "ui_combat_weaponIcon2 - Texture" (the bow) and
      // CombatPlayer.lua shows each weapon by ShaderOverrideAllTextures
      // [LOCAL S1 ui_combat.scene, CombatPlayer.lua setUIIcons].
      if (legacy.isNotEmpty && t.isNotEmpty) {
        final props = s.propsOf(agent);
        final f = _swapOf(props.get(legacy[2 * i])?.value);
        if (props.get(legacy[2 * i + 1])?.value == false) {
          t = '';
        } else if (f != null && !_overriddenLast(o, i, names, f)) {
          t = _stemCached(f, names[i]);
        }
      }
      // A chore that keys the material's runtime diffuse texture (S2's
      // slider handle, selected) draws that texture. One that keys its
      // visibility off hides it (S2's reticle cursor shows one of its three
      // pictures).
      if (runtime != null) {
        final props = s.propsOf(agent);
        if (identical(t, names[i]) && runtime[3 * i] != 0) {
          if (_file(props.get(runtime[3 * i])?.value) case final f?) {
            t = _stemCached(f, names[i]);
          }
        }
        if (runtime[3 * i + 1] != 0 &&
            props.get(runtime[3 * i + 1])?.value == false) {
          t = '';
        }
        // The material's runtime Diffuse Color, which S2's verb select and
        // deselect chores key white and black on the verb's pill.
        if (runtime[3 * i + 2] != 0) {
          final c = _argb(props.get(runtime[3 * i + 2])?.value);
          var colors = _colors;
          if (colors == null) {
            // alloc: an agent's colours, made at its first read
            colors = _colors = Float64List(names.length);
            for (var j = 0; j < names.length; j++) {
              colors[j] = double.nan;
            }
          }
          if (!c.isNaN && c != colors[i]) {
            colors[i] = c;
            // alloc: an agent's colour keys, made at its first read
            final ck = _colorKeys ??= _keysOf('col.', names);
            // alloc: a model value, once per change of the colour
            m.set(screen, item, ck[i], c);
          }
        }
      }
      if (t == last[i]) continue;
      last[i] = t;
      m.set(screen, item, keys[i], t);
    }
    // The moves and swaps that a mesh's chores key on its materials.
    if (!_legacyRead) {
      _legacyRead = true;
      if (_lastMesh case final mesh?) {
        _legacy = s.materialRuntime == null
            ? UiLegacyMaterials.of(s, mesh, names)
            : UiLegacyMaterials.ofRuntime(s, _stem(mesh));
      }
    }
    _legacy?.read(s, agent, m, screen, item);
    final t1 = last[0], t2 = names.length > 1 ? last[1] : null;
    if (t1 != _texture) m.set(screen, item, 'texture', _texture = t1);
    if (t2 != _texture2) m.set(screen, item, 'texture2', _texture2 = t2);
  }

  /// The item keys of [names] after [prefix]: a texture's own name, and
  /// for the n-th later material that draws the same texture its name and
  /// `#n`, as [UiMeshPart] keys its parts: S2's recipe page draws its nine
  /// holders with one texture, and Crafting.lua puts each recipe item on
  /// its holder's own material [LOCAL S2 Crafting.lua
  /// Crafting_SetRecipeIndex, ui_crafting_recipe.d3dmesh].
  // alloc-cold: once per agent and mesh.
  static List<String> _keysOf(String prefix, List<String> names) {
    // alloc: the occurrences by name, once per agent and mesh
    final seen = <String, int>{};
    // alloc: the keys, once per agent and mesh
    return [
      for (final n in names)
        switch (seen[n] = (seen[n] ?? -1) + 1) {
          // alloc: an item key, once per agent and mesh
          0 => '$prefix$n',
          // alloc: an item key, once per agent and mesh
          final k => '$prefix$n#$k',
        },
    ];
  }

  /// The keys of S1's material properties `<texture> - Texture` and
  /// `<texture> - Visible` of each texture instance, two a texture; empty
  /// for S2, whose materials have runtime properties instead
  /// ([UiLegacyMaterials] reads those of the mesh's other textures).
  List<int>? _ownLegacy;

  // alloc-cold: once per agent and mesh.
  static List<int> _legacyKeysOf(GameSession s, List<String> names) =>
      s.materialRuntime != null
      ? const []
      : [
          for (final n in names) ...[
            // alloc: a key's name, made at an agent's first read
            symbolOfLua('$n - Texture'),
            // alloc: a key's name, made at an agent's first read
            symbolOfLua('$n - Visible'),
          ],
        ];

  static const _unseen = Object();

  /// Whether the shader override of texture [i] came after its material
  /// key, which names the file [key]: an override made since the last read wins, a key that
  /// changed since then wins, and at the first read an override of the
  /// texture wins over the key its scene gave.
  bool _overriddenLast(
    TextureOverrides? o,
    int i,
    List<String> names,
    String key,
  ) {
    if (o == null) return false;
    // alloc: an agent's keys as read, made at its first read
    final seen = _legacySeen ??= List<Object?>.filled(names.length, _unseen);
    // alloc: an agent's flags, made at its first read
    final wins = _overrideWins ??= List<bool>.filled(names.length, false);
    if (o.version != _overridesSeen) {
      for (var j = 0; j < names.length; j++) {
        wins[j] = o.hidden(names[j]) || o.textureFor(names[j]) != names[j];
      }
      _overridesSeen = o.version;
    }
    if (!identical(seen[i], _unseen) && key != seen[i]) wins[i] = false;
    seen[i] = key;
    return wins[i];
  }

  /// The texture file that a `<texture> - Texture` value names, null for
  /// none.
  static String? _swapOf(Object? v) => switch (v) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  /// The keys of the runtime properties that set each texture instance's
  /// material texture, that show its material and that set its colour,
  /// three a texture, 0 for none. Null when the agent has none.
  List<int>? _runtimeKeys;
  String? _runtimeFile, _runtimeStem;

  /// The runtime properties that move and swap the textures of the
  /// agent's mesh, null for a mesh without them.
  UiLegacyMaterials? _legacy;
  bool _legacyRead = false;

  /// The stem of [file], or [same] when it names that texture.
  // alloc-cold: a texture that a chore sets, once per change.
  String _stemCached(String file, String same) {
    if (file == _runtimeFile) return _runtimeStem!;
    final stem = _stem(file);
    _runtimeFile = file;
    // alloc: the two names in lower case, once per change
    final sameName = stem.toLowerCase() == same.toLowerCase();
    return _runtimeStem = sameName ? same : stem;
  }

  /// The texture instances of [a]'s meshes. An agent whose meshes the
  /// manifest lists without textures draws its mesh's materials' diffuse
  /// textures (S2's reticle verb icon, its backing and its icon). One that
  /// the game's Lua made draws the texture of its own [mesh]'s name, as
  /// each S2 UI mesh does (the UI survey, "Assets for the S2 look").
  // alloc-cold: once per agent.
  List<String> _texturesOf(GameSession s, GameAgent a, String? mesh) {
    // alloc: an agent's texture names, made at its first read
    final listed = [
      for (final m in (a.data.json['meshes'] as List?) ?? const [])
        if (m case {'textures': final List t})
          for (final name in t)
            if (name is String) _stem(name),
    ];
    final own = mesh == null
        ? null
        : s.materialRuntime?.diffuseTextures(_stem(mesh));
    var names = listed;
    if (listed.isEmpty && mesh != null) {
      names = own != null && own.isNotEmpty
          // alloc: an agent's texture names, made at its first read
          ? [for (final (t, _, _, _) in own) t]
          // alloc: an agent's texture name, made at its first read
          : [_stem(mesh)];
    }
    if (own != null &&
        // alloc: a closure, at an agent's first read
        own.any((d) => d.$2 != null || d.$3 != null || d.$4 != null)) {
      // alloc: an agent's runtime keys, made at its first read
      final keys = List<int>.filled(names.length * 3, 0);
      // The n-th name of a texture takes the n-th material that draws it
      // (S2's recipe holders, nine materials of one texture).
      // alloc: the materials taken, at an agent's first read
      final taken = List<bool>.filled(own.length, false);
      for (var i = 0; i < names.length; i++) {
        // alloc: a name in lower case, at an agent's first read
        final lower = names[i].toLowerCase();
        for (var j = 0; j < own.length; j++) {
          final (t, texture, visible, color) = own[j];
          // alloc: a name in lower case, at an agent's first read
          if (taken[j] || t.toLowerCase() != lower) continue;
          taken[j] = true;
          keys[3 * i] = texture ?? 0;
          keys[3 * i + 1] = visible ?? 0;
          keys[3 * i + 2] = color ?? 0;
          break;
        }
      }
      // alloc: a closure, at an agent's first read
      if (keys.any((k) => k != 0)) _runtimeKeys = keys;
    }
    return names;
  }

  // alloc-cold: once per texture name.
  static String _stem(String t) {
    final dot = t.lastIndexOf('.');
    return dot < 0 ? t : t.substring(0, dot);
  }

  void _num(UiModel m, String screen, String item, _Key key, double v) {
    final kept = _values[key.index];
    if (kept == v || (kept.isNaN && v.isNaN)) return;
    _values[key.index] = v;
    // alloc: a changed value boxed for the model
    m.set(screen, item, _keyNames[key.index], v);
  }
}

/// One agent bound by its name to an item, read by a [UiAgentReader] while
/// the name finds it.
final class UiAgentBinding {
  UiAgentBinding(this.name, {this.joint = ''});

  final String name;

  /// [UiAgentReader.joint].
  final String joint;
  UiAgentReader? _reader;
  int _liveVersion = -1;

  /// Writes the agent's values to [item] of [screen] in [m]; `shown` is
  /// false while no live agent has the name.
  void read(GameSession s, UiModel m, String screen, String item) {
    final live = s.scenes.liveVersion;
    if (_liveVersion != live) {
      _liveVersion = live;
      final a = s.scenes.findAgent(name);
      if (!identical(a, _reader?.agent)) {
        // alloc: a reader for an agent found anew, at a scene's open or close
        _reader = a == null ? null : UiAgentReader(a, joint: joint);
        if (a == null) m.set(screen, item, 'shown', false);
      }
    }
    final r = _reader;
    if (r == null) return;
    if (!r.agent.alive) {
      _reader = null;
      m.set(screen, item, 'shown', false);
      return;
    }
    r.read(s, m, screen, item);
  }
}

/// A chore bound to an item by its name. Without a key its keys are
/// `playing` and, while it plays, the `time` and `length` of the newest
/// controller that plays it; with one, that key holds the share of its
/// length that the chore has played, NaN while none plays.
final class UiChoreBinding {
  UiChoreBinding(String chore, this.key) : _file = _fileOf(chore);

  // alloc-cold: once per binding, when a mod file loads.
  static String _fileOf(String chore) {
    final lower = chore.toLowerCase();
    return lower.endsWith('.chore') ? lower : '$lower.chore';
  }

  final String _file;
  final String key;
  double _time = double.nan, _length = double.nan, _share = double.nan;
  int _playing = -1;

  /// Writes the chore's play as [s]'s tick left it to [item] of [screen]
  /// in [m].
  void read(GameSession s, UiModel m, String screen, String item) {
    if (key.isNotEmpty) {
      final v = choreProgress(s, _file);
      if (v == _share || (v.isNaN && _share.isNaN)) return;
      // alloc: a changed value boxed for the model
      m.set(screen, item, key, _share = v);
      return;
    }
    var playing = false;
    var time = 0.0, length = 0.0;
    // The engine keeps its playing chores in a list.
    final list = s.runtime.engine.playing as List<ChoreInst>;
    for (var i = 0; i < list.length; i++) {
      final inst = list[i];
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

/// The file of a handle property, also when Lua set it as a string (S1's
/// Subtitle.lua sets the subtitle's Text Font by name).
String? _file(Object? v) => switch (v) {
  {'file': final String f} => f,
  final String f when f.isNotEmpty => f,
  _ => null,
};

double _number(Object? v) => v is num ? v.toDouble() : double.nan;

double _enum(Object? v) => switch (v) {
  {'mVal': final num n} => n.toDouble(),
  final num n => n.toDouble(),
  _ => double.nan,
};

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

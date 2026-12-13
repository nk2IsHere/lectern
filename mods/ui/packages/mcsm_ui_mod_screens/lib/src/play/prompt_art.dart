// The prompts in play in the look of the input that the player bound to the
// game's input, in the pad style in use (UiActiveInput). They are the QTE
// prompt meshes (prompt_mesh.dart) and the flat pictures of a button or a
// key, such as the reticle's verb buttons, the death screen's retry, the
// press-and-hold prompt, the aiming trigger and the notifications' pictures
// in their texts. The pictures are made from the game's own textures when
// first drawn.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'play_assets.dart';
import 'prompt_inputs.dart';
import 'prompt_mesh.dart';
import 'prompt_pixels.dart';
import 'ui_mesh.dart';

/// The kind of a flat picture of a button or a key.
enum _Flat { disc, ring, aim, key }

UiInput _k(LogicalKeyboardKey k) => UiInput.key(k.keyId);

/// The game's input that each flat picture shows and its kind, by the
/// picture's stem in lower case [LOCAL S1 and S2 textures of the reticle,
/// the death screen, the press-and-hold prompt, the notifications and S1's
/// weapon HUD].
final _flats = <String, (UiInput, _Flat)>{
  for (final (i, d) in const ['down', 'right', 'left', 'up'].indexed) ...{
    'ui_reticle_expanddefaultfacebutton$d': (UiInput.pad(i), _Flat.disc),
    'ui_notification_controllerfacebutton$d': (UiInput.pad(i), _Flat.disc),
    'ui_notification_facebutton$d': (UiInput.pad(i), _Flat.disc),
  },
  'ui_death_facebuttondown': (const UiInput.pad(0), _Flat.disc),
  // S1's weapon HUD on a pad: A uses the weapon in hand, shown with one
  // weapon too, and Y swaps to the second [LOCAL S1 CombatPlayer.lua
  // updateWeaponUI, ui_combat_weaponSwapController and
  // ui_combat_weaponSwapController2 textures].
  'ui_combat_weaponswapcontroller': (const UiInput.pad(0), _Flat.disc),
  'ui_combat_weaponswapcontroller2': (const UiInput.pad(3), _Flat.disc),
  'ui_pressandhold_actionprompt': (const UiInput.pad(0), _Flat.ring),
  'ui_notification_controllershoulderbuttonleft': (
    const UiInput.pad(4),
    _Flat.disc,
  ),
  'ui_notification_controllershoulderbuttonright': (
    const UiInput.pad(5),
    _Flat.disc,
  ),
  'ui_notification_shoulderbuttonleft': (const UiInput.pad(4), _Flat.disc),
  'ui_notification_shoulderbuttonright': (const UiInput.pad(5), _Flat.disc),
  'ui_notification_controllertriggerleft': (
    const UiInput.pad(UiInput.padLeftTrigger),
    _Flat.disc,
  ),
  'ui_notification_controllertriggerright': (
    const UiInput.pad(UiInput.padRightTrigger),
    _Flat.disc,
  ),
  'ui_reticle_actiontriggerright': (
    const UiInput.pad(UiInput.padRightTrigger),
    _Flat.aim,
  ),
  'ui_notification_keyboardandmouseq': (_k(LogicalKeyboardKey.keyQ), _Flat.key),
  'ui_notification_keyboardandmousee': (_k(LogicalKeyboardKey.keyE), _Flat.key),
  'ui_notification_keyboardandmousew': (_k(LogicalKeyboardKey.keyW), _Flat.key),
  'ui_notification_keyboardandmousea': (_k(LogicalKeyboardKey.keyA), _Flat.key),
  'ui_notification_keyboardandmouses': (_k(LogicalKeyboardKey.keyS), _Flat.key),
  'ui_notification_keyboardandmoused': (_k(LogicalKeyboardKey.keyD), _Flat.key),
  'ui_notification_keyboardandmouseshift': (
    _k(LogicalKeyboardKey.shiftLeft),
    _Flat.key,
  ),
};

/// The colours of the buttons' symbols on the press-and-hold ring. Xbox's
/// A, B, X and Y take S2's colours of its letters and the PlayStation
/// symbols the menus' glyphs' colours. Nintendo's and the other buttons
/// are light grey.
const _xboxColours = [0xFF73B242, 0xFFE04A36, 0xFF3C9CF0, 0xFFF0C030];
const _playStationColours = [0xFF5C9DFF, 0xFFFF454D, 0xFFEE6ACC, 0xFF2ED09A];
const _grey = 0xFFD8D8D8;

/// The green of S2's press-and-hold ring and the red of its aiming
/// trigger's outline [LOCAL S2 ui_pressAndHold_actionPrompt,
/// ui_reticle_actionTriggerRight].
const _ringGreen = 0xFF73B242;
const _aimRed = 0xFFCE0000;

/// The cast shadow of a prompt's letter on its top face, as a move in the
/// mesh's units and the share of the colour it leaves, of a face button or
/// a trigger and of a key [LOCAL S2 PromptFacebuttonDownFill and
/// PromptKeyboardQFill, the letter's shape swept 12 by 20 and 10 by 19
/// texels to 0.5 to 0.68 and 0.82 of the face's colour].
const _shadow = (0.0079, -0.0132, 0.62);
const _keyShadow = (0.0061, -0.0115, 0.82);

/// The frames of the timed prompt's flipbook, in rows of 4 of a texture of
/// 4 by 4 cells [LOCAL S2 PromptFacebuttonDownProgress,
/// PromptKeyboardQProgress].
const _frames = 8;

/// The prompts' looks and pictures for one set of S2's meshes and textures.
final class PromptArt {
  PromptArt._(this.look, this.mod) {
    // A change of the style or the bindings changes the texts' pictures.
    UiActiveInput.glyphs.addListener(_swapped);
    UiActiveInput.bound.addListener(_swapped);
  }

  static void _swapped() => UiAssets.swapped.value++;

  /// The one [PromptArt] of [look], whose first root is S2's overlay.
  static PromptArt of(PlayAssets look) => _sets[look] ??= current = PromptArt._(
    look,
    PlayAssets.of(
      look.roots.isEmpty ? const [] : SliceOverlays.of(look.roots.first).mods,
    ),
  ); // alloc: a set's first use

  static final _sets = <PlayAssets, PromptArt>{};

  /// The last [PromptArt] made, which the texts' pictures take.
  static PromptArt? current;

  /// Makes the [PromptArt] of the screen [c]'s S2 overlay [current].
  static void use(UiScreenContext c) {
    if (c.season case final s?) of(PlayAssets.of([s]));
  }

  /// The picture of [UiAssets.swap], a flat picture of [current].
  static ui.Image? swap(String stem, ui.Image image) =>
      current?.flat(stem, image);

  final PlayAssets look;

  /// The UI mod's textures for S2, the pads' glyphs and the stones.
  final PlayAssets mod;

  final _meshes = <String, UiMesh?>{};
  final _pictures = <String, ui.Image?>{};
  final _jobs = <String, PromptPicture>{};

  /// The mesh that the game's prompt mesh [game] of stem [lower] (in lower
  /// case) draws as for the inputs and style in use, or null for [game].
  UiMesh? mesh(String lower, UiMesh game) {
    final style = UiActiveInput.style;
    final bound = UiActiveInput.bound.value;
    final pick = _meshPicks[lower] ??= _Pick(); // alloc: a mesh's first draw
    if (!pick.stale(style, bound, game)) return pick.mesh;
    pick.mesh = _meshOf(lower, game, style, bound);
    return pick.mesh;
  }

  // alloc-cold: a change of the style or the bindings
  UiMesh? _meshOf(
    String lower,
    UiMesh game,
    UiPadStyle style,
    UiBoundInputs bound,
  ) {
    final l = promptLookOf(lower, style, bound);
    if (l == null) return null;
    final key = '$lower|${l.id}';
    if (_meshes.containsKey(key)) return _meshes[key];
    final base = look.mesh(l.base);
    if (base == null) return null;
    return _meshes[key] = promptMesh(game, base, l, (p) => _jobs[p.key] = p);
  }

  final _meshPicks = <String, _Pick>{};
  final _flatPicks = <String, _Pick>{};

  /// The picture [name] of a part of a [mesh], a picture made for a look,
  /// a stone of the UI mod or a texture of S2. Null while it loads.
  ui.Image? image(String name) {
    if (_jobs[name] case final job?) {
      if (!_pictures.containsKey(name)) {
        _pictures[name] = null;
        unawaited(_make(name, () => _body(job)));
      }
      // The game's own picture stands in while the new one is made.
      return _pictures[name] ?? look.image(job.texture);
    }
    return look.image(name) ??
        (look.missingImage(name) ? mod.image(name) : null);
  }

  /// The flat picture of a button or a key [name] for the inputs and style
  /// in use, made from the game's [original]. Null where [original] is
  /// right or while the picture is made.
  ui.Image? flat(String name, ui.Image original) {
    final style = UiActiveInput.style;
    final bound = UiActiveInput.bound.value;
    final pick = _flatPicks[name] ??= _Pick(); // alloc: a picture's first draw
    if (pick.stale(style, bound, original)) {
      pick.key = _flatKey(name, original, style, bound);
    }
    final key = pick.key;
    return key == null ? null : _pictures[key];
  }

  /// The key of the flat picture of [name] for [style] and [bound], its
  /// making started, or null where the game's [original] is right.
  // alloc-cold: a change of the style or the bindings
  String? _flatKey(
    String name,
    ui.Image original,
    UiPadStyle style,
    UiBoundInputs bound,
  ) {
    final entry = _flats[PlayAssets.lowerOf(PlayAssets.stemOf(name))];
    if (entry == null) return null;
    final (game, kind) = entry;
    final shown = bound.shown(game);
    if (shown == null) return null;
    if (game.kind == UiInputKind.pad) {
      if (shown == game && style == UiPadStyle.xbox) return null;
    } else if (shown == game || shown.kind != UiInputKind.key) {
      return null;
    }
    final key = 'flat:$name:$shown:${style.name}';
    if (!_pictures.containsKey(key)) {
      _pictures[key] = null;
      unawaited(_make(key, () => _flat(original, kind, shown, style)));
    }
    return key;
  }

  Future<void> _make(String key, Future<PromptPixels?> Function() make) async {
    // A capture waits for the pictures as it waits for the textures.
    PlayAssets.reads.start();
    try {
      await _made(key, make);
    } finally {
      PlayAssets.reads.end();
    }
  }

  Future<void> _made(String key, Future<PromptPixels?> Function() make) async {
    final p = await make();
    if (p == null) return;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      p.px,
      p.w,
      p.h,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    _pictures[key] = await c.future;
    look.changed.value++;
    _swapped();
  }

  static Future<PromptPixels?> _pixels(ui.Image? i) async {
    if (i == null) return null;
    final b = await i.toByteData();
    if (b == null) return null;
    return PromptPixels(b.buffer.asUint8List(), i.width, i.height);
  }

  Future<ui.Image?> _loaded(PlayAssets a, String name) async {
    await a.preload(textures: [name]);
    return a.image(name);
  }

  /// A body's picture for [job] with the letter's cast shadow redrawn, or
  /// the flipbook with the letter formed as the new shape.
  Future<PromptPixels?> _body(PromptPicture job) async {
    final p = await _pixels(await _loaded(look, job.texture));
    if (p == null) return null;
    if (job.role == PromptRole.progress) {
      // The colours of the game's letter in its last frame.
      final last = _mask(p, job, job.old, 3 * p.w ~/ 4, p.h ~/ 4, 0.25);
      final colours = promptLetterColours(p, last);
      for (var f = 0; f < _frames; f++) {
        _frame(p, job, f, colours);
      }
      return p;
    }
    final (dx, dy, ratio) = job.keyCap ? _keyShadow : _shadow;
    final old = _mask(p, job, job.old, 0, 0, 1);
    final fresh = _mask(p, job, _cellFaces(job.cells), 0, 0, 1);
    final (tx, ty) = _texels(p, job, dx, dy);
    promptFillRows(p, old.swept(tx, ty).grown(3));
    promptDarken(p, fresh.swept(tx, ty), ratio);
    return p;
  }

  /// Takes the game's letter out of the frame [f] of the timed prompt's
  /// flipbook and forms the new shape in blocks, more of them each frame.
  void _frame(PromptPixels p, PromptPicture job, int f, (int, int) colours) {
    final cw = p.w ~/ 4, ch = p.h ~/ 4;
    final ox = (f % 4) * cw, oy = (f ~/ 4) * ch;
    final old = _mask(p, job, job.old, ox, oy, 0.25);
    final (light, dark) = colours;
    promptFillRows(p, old.grown(3));
    final fresh = _mask(p, job, _cellFaces(job.cells), ox, oy, 0.25);
    // The game's letter forms in blocks of about 6 texels of a 1024 texture.
    final q = (cw / 42).round().clamp(1, 64);
    final share = f / (_frames - 1);
    for (var i = 0; i < fresh.on.length; i++) {
      if (fresh.on[i] == 0) continue;
      final x = i % p.w, y = i ~/ p.w;
      final h = promptHash(x ~/ q, y ~/ q);
      if (h >= share) continue;
      promptPut(p, x, y, h < share / 2 ? light : dark);
    }
  }

  /// The texels of [faces] (x and y three a face) on the body's top face in
  /// [p], in the cell at [ox], [oy] that is [scale] of the texture.
  PromptMask _mask(
    PromptPixels p,
    PromptPicture job,
    List<double> faces,
    int ox,
    int oy,
    double scale,
  ) {
    final m = PromptMask(p.w, p.h);
    double tx(double x, double y) =>
        ox + (job.u[0] * x + job.u[1] * y + job.u[2]) * p.w * scale;
    double ty(double x, double y) =>
        oy + (job.v[0] * x + job.v[1] * y + job.v[2]) * p.h * scale;
    for (var i = 0; i + 5 < faces.length; i += 6) {
      m.triangle(
        tx(faces[i], faces[i + 1]),
        ty(faces[i], faces[i + 1]),
        tx(faces[i + 2], faces[i + 3]),
        ty(faces[i + 2], faces[i + 3]),
        tx(faces[i + 4], faces[i + 5]),
        ty(faces[i + 4], faces[i + 5]),
      );
    }
    return m;
  }

  /// The move [dx], [dy] of the mesh's units in texels of [p].
  (double, double) _texels(
    PromptPixels p,
    PromptPicture job,
    double dx,
    double dy,
  ) => (
    (job.u[0] * dx + job.u[1] * dy) * p.w,
    (job.v[0] * dx + job.v[1] * dy) * p.h,
  );

  static List<double> _cellFaces(List<double> cells) => [
    for (var c = 0; c + 3 < cells.length; c += 4) ...[
      cells[c],
      cells[c + 1],
      cells[c + 2],
      cells[c + 1],
      cells[c + 2],
      cells[c + 3],
      cells[c],
      cells[c + 1],
      cells[c + 2],
      cells[c + 3],
      cells[c],
      cells[c + 3],
    ],
  ];

  /// A flat picture of [kind] for the input [shown] in [style], the size of
  /// the game's [original].
  Future<PromptPixels?> _flat(
    ui.Image original,
    _Flat kind,
    UiInput shown,
    UiPadStyle style,
  ) async {
    final src = await _pixels(original);
    if (src == null) return null;
    final box = promptOpaqueBox(src);
    if (box == null) return null;
    if (kind == _Flat.key) {
      final rows = promptKeyRows(shown);
      return rows == null ? null : _keyCap(src, box, rows);
    }
    final code = shown.code;
    if (kind == _Flat.ring) return _ring(src, box, code, style);
    final glyphName = uiPadGlyph(style, code);
    if (glyphName == null) return null;
    final glyph = await _pixels(
      await _loaded(glyphName.startsWith('pad_') ? mod : look, glyphName),
    );
    if (glyph == null) return null;
    final out = PromptPixels.blank(src.w, src.h);
    // The aiming trigger's outline takes the outer texels of its box.
    final r = kind == _Flat.aim ? (src.w * 3 / 128).round() : 0;
    final (x0, y0, x1, y1) = box;
    _fit(out, glyph, (x0 + r, y0 + r, x1 - r, y1 - r));
    if (kind == _Flat.aim) promptOutline(out, r, _aimRed);
    return out;
  }

  /// Draws [glyph]'s opaque texels into [box] of [out], as large as fits
  /// with its shape kept, centred, the nearest texel each.
  static void _fit(
    PromptPixels out,
    PromptPixels glyph,
    (int, int, int, int) box,
  ) {
    final g = promptOpaqueBox(glyph);
    if (g == null) return;
    final (gx0, gy0, gx1, gy1) = g;
    final gw = gx1 - gx0 + 1, gh = gy1 - gy0 + 1;
    final (x0, y0, x1, y1) = box;
    final bw = x1 - x0 + 1, bh = y1 - y0 + 1;
    final s = bw / gw < bh / gh ? bw / gw : bh / gh;
    final w = (gw * s).round(), h = (gh * s).round();
    final ox = x0 + (bw - w) ~/ 2, oy = y0 + (bh - h) ~/ 2;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final sx = gx0 + (x * gw ~/ w), sy = gy0 + (y * gh ~/ h);
        final i = glyph.at(sx, sy), o = out.at(ox + x, oy + y);
        for (var c = 0; c < 4; c++) {
          out.px[o + c] = glyph.px[i + c];
        }
      }
    }
  }

  /// S2's press-and-hold ring in the colour of the button [code] in
  /// [style], its letter taken out and the button's shape drawn as large.
  static PromptPixels _ring(
    PromptPixels p,
    (int, int, int, int) box,
    int code,
    UiPadStyle style,
  ) {
    final colour = code < 4
        ? switch (style) {
            UiPadStyle.xbox => _xboxColours[code],
            UiPadStyle.playStation => _playStationColours[code],
            UiPadStyle.nintendo => _grey,
          }
        : _grey;
    final (x0, y0, x1, y1) = box;
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    final r = (x1 - x0) / 2;
    // The letter is inside the ring's inner edge, 0.8 of its radius, where
    // the disc is flat [LOCAL S2 ui_pressAndHold_actionPrompt].
    final inner = PromptMask(p.w, p.h);
    var disc = -1;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final d =
            (x + 0.5 - cx) * (x + 0.5 - cx) + (y + 0.5 - cy) * (y + 0.5 - cy);
        if (d < 0.8 * r * 0.8 * r) inner.set(x, y);
        if (disc < 0 && d < 0.75 * r * 0.75 * r && d > 0.6 * r * 0.6 * r) {
          final o = p.at(x, y);
          if (p.px[o + 1] < 0x60) disc = o;
        }
      }
    }
    if (disc >= 0) {
      for (var i = 0; i < inner.on.length; i++) {
        if (inner.on[i] == 0) continue;
        for (var c = 0; c < 4; c++) {
          p.px[i * 4 + c] = p.px[disc + c];
        }
      }
    }
    promptRecolour(p, colour, _ringGreen);
    // The game's A is 28 texels high in a ring of 51 [LOCAL S2
    // ui_pressAndHold_actionPrompt].
    final half = (r * 0.55).round();
    promptStamp(p, promptPadRows(code, style), (
      cx.round() - half,
      cy.round() - half,
      cx.round() + half - 1,
      cy.round() + half - 1,
    ), colour);
    return p;
  }

  /// The game's key picture [p] with its label taken out and [rows] drawn
  /// in its place, as wide as the key's face allows.
  static PromptPixels? _keyCap(
    PromptPixels p,
    (int, int, int, int) box,
    List<String> rows,
  ) {
    final (x0, y0, x1, y1) = box;
    // The label is the dark texels inside the key's face.
    var lx0 = p.w, ly0 = p.h, lx1 = -1, ly1 = -1;
    final fx0 = x0 + (x1 - x0) ~/ 6, fx1 = x1 - (x1 - x0) ~/ 6;
    for (var y = y0; y <= y1; y++) {
      for (var x = fx0; x <= fx1; x++) {
        final o = p.at(x, y);
        if (p.px[o + 3] < 200 || p.px[o] > 0x70) continue;
        if (x < lx0) lx0 = x;
        if (x > lx1) lx1 = x;
        if (y < ly0) ly0 = y;
        if (y > ly1) ly1 = y;
      }
    }
    if (lx1 < 0) return null;
    final face = p.at(fx0, (ly0 + ly1) ~/ 2);
    for (var y = ly0 - 1; y <= ly1 + 1; y++) {
      for (var x = lx0 - 1; x <= lx1 + 1; x++) {
        if (!p.inside(x, y)) continue;
        final o = p.at(x, y);
        for (var c = 0; c < 4; c++) {
          p.px[o + c] = p.px[face + c];
        }
      }
    }
    promptKeyLabel(p, rows, (fx0 + 1, ly0, fx1 - 1, ly1));
    return p;
  }
}

/// The look last picked for one mesh or picture, made again when the pad
/// style, the bindings or the game's own mesh or picture change.
final class _Pick {
  UiPadStyle? style;
  int revision = -1;
  Object? game;
  UiMesh? mesh;
  String? key;

  /// Whether the pick is for another style, bindings or game's [g]. Marks
  /// it current.
  bool stale(UiPadStyle s, UiBoundInputs b, Object g) {
    if (s == style && b.revision == revision && identical(g, game)) {
      return false;
    }
    style = s;
    revision = b.revision;
    game = g;
    return true;
  }
}

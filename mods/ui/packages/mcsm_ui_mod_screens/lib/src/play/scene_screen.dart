// A play screen that draws the agents of one hidden UI scene from the UI
// model: each agent that the scene shows, at its place, size, roll and
// alpha, as its mesh in S2's look. The mod's Lua binds the values per
// agent (mods/ui, `PrismUI.Bind` of kind `shown`, `place` and `prop`).
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiAssets;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'bound_parts.dart' show blendAlpha;
import 'play_assets.dart';
import 'prompt_art.dart';
import 'ui_mesh.dart';

/// One screen of the UI model that mirrors a hidden UI scene.
///
/// An agent draws as the S2 mesh of its mesh's name, or the one that
/// [meshes] gives for it (stems, the keys in lower case). For a scene of S1
/// that mesh is drawn at the height of the S1 mesh it stands for, and an S1
/// mesh without one draws as itself. A mesh of [own] (stems in lower case)
/// draws as the session's season has it, such as a season's title logo.
/// Only agents whose Render Layer is at least [minLayer] and below
/// [maxLayer] draw, which lets a screen put texts between two layers.
@immutable
class SceneScreen {
  const SceneScreen(
    this.name, {
    this.meshes = const {},
    this.own = const {},
    this.minLayer = double.negativeInfinity,
    this.maxLayer = double.infinity,
    this.rows = const {},
    this.textures = const {},
    this.ownParts = const {},
  });

  /// The screen's name in the UI model, such as `qte`.
  final String name;
  final Map<String, String> meshes;
  final Set<String> own;
  final double minLayer, maxLayer;

  /// The shift along v, by mesh stem in lower case, of the atlas row that
  /// an S1 mesh's own texture coordinates take in a texture that S2's mesh
  /// of the same atlas starts at its first row (S1's slider bar, the dark
  /// row of the list button's atlas).
  final Map<String, double> rows;

  /// The texture of the season's own mesh, by the texture in lower case of
  /// the S2 mesh part that stands for it ([UiMeshPart.lowerName]). Its chores hide, move and scale
  /// that texture, and the part follows them (S1's QTE prompt's progress
  /// flipbook on S2's prompt).
  final Map<String, String> textures;

  /// The textures of the season's own mesh whose parts draw over the S2
  /// mesh that stands for it, as the game shows them.
  final Set<String> ownParts;
}

/// One drawn agent: its item's values and its draw order.
final class _Drawn {
  String name = '';
  Map<String, Object?> values = const {};
  double layer = 0;
  int order = 0;
}

/// Draws [screen], the UI model's screen that [spec] describes, over the 3D
/// view's area.
class SceneScreenPainter extends CustomPainter {
  SceneScreenPainter({
    required this.screen,
    required this.spec,
    required this.look,
    required this.own,
    this.linearBlend = false,
    super.repaint,
  }) : version = screen.version;

  final UiScreen screen;

  /// The [UiScreen.version] of [screen] when the painter was made.
  final int version;
  final SceneScreen spec;

  /// Whether the game's renderer blends the screen's scene in linear light
  /// ([blendAlpha]).
  final bool linearBlend;

  /// S2's meshes and textures, and those of the session's own season.
  final PlayAssets look, own;

  /// The prompts in the look of the inputs that the player bound.
  late final _art = PromptArt.of(look);

  final _drawn = <_Drawn>[];
  final _pool = <_Drawn>[];
  // The UI textures are point-sampled as the exe samples them.
  final _paint = Paint()..filterQuality = FilterQuality.none;
  final _plain = Paint();
  final _ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.butt;
  static final _vertices = Expando<ui.Vertices>();

  /// A part's vertices with each vertex in a tint, and that tint.
  static final _tinted = Expando<(int, ui.Vertices)>();

  @override
  void paint(Canvas canvas, Size size) {
    final s = screen;
    if (!s.open) return;
    _drawn.clear();
    var order = 0;
    for (final MapEntry(:key, :value) in s.items.entries) {
      if (key == 'scene' || value.values['shown'] != true) continue;
      final layer = value.values['layer'];
      final l = layer is double ? layer : 0.0;
      if (l < spec.minLayer || l >= spec.maxLayer) continue;
      if (_pool.length <= order) _pool.add(_Drawn()); // alloc: a new most
      _drawn.add(
        _pool[order]
          ..name = key
          ..values = value.values
          ..layer = l
          ..order = order++,
      );
    }
    // The renderer draws a UI scene's blended meshes by Render Layer, the
    // scene's order within one layer.
    _drawn.sort(
      (a, b) => a.layer != b.layer
          ? a.layer.compareTo(b.layer)
          : a.order.compareTo(b.order),
    );
    _world.clear();
    for (final d in _drawn) {
      if (drawAgent(canvas, size, d.values) && d.values['world'] == true) {
        _world.add(d.name);
      }
    }
    _publishWorld();
    // Texts draw over the scene's meshes, as the renderer's text pass does.
    for (final d in _drawn) {
      final v = d.values;
      final text = v['text'], x = v['x'], y = v['y'], alpha = v['alpha'];
      if (text is! String || text.isEmpty || x is! double || y is! double) {
        continue;
      }
      final a = alpha is double ? alpha.clamp(0.0, 1.0) : 1.0;
      if (a > 0) _drawText(canvas, size, v, text, x, y, a);
    }
  }

  /// The items of agents of 3D scenes (`world`) drawn this frame.
  final _world = <String>{};

  /// Gives [UiAssets.worldDrawn] this frame's [_world] when it changed.
  void _publishWorld() {
    final had = UiAssets.worldDrawn.value;
    if (had.length == _world.length && had.containsAll(_world)) return;
    UiAssets.worldDrawn.value = {..._world}; // alloc: a change of the agents
  }

  /// Draws one agent's item [v] of the screen over [size]. Returns whether
  /// it drew. An item of an agent of a 3D scene (`world`) draws only in a
  /// look other than the game's, which the renderer draws otherwise.
  bool drawAgent(Canvas canvas, Size size, Map<String, Object?> v) {
    final x = v['x'], y = v['y'], sx = v['sx'], sy = v['sy'];
    final meshName = v['mesh'];
    if (x is! double || y is! double || sx is! double || sy is! double) {
      return false;
    }
    final alpha = v['alpha'], matAlpha = v['matAlpha'];
    final a =
        ((alpha is double ? alpha : 1.0) *
                (matAlpha is double ? matAlpha : 1.0))
            .clamp(0.0, 1.0);
    if (a <= 0) return false;
    if (meshName is! String) return false;
    final stem = PlayAssets.stemOf(meshName);
    final lower = PlayAssets.lowerOf(stem);
    final ownMesh = spec.own.contains(lower);
    // A mesh that draws as its own season has it keeps its own name.
    final lookStem = ownMesh ? stem : spec.meshes[lower] ?? stem;
    final look = ownMesh ? own : this.look;
    final shared = ownMesh || identical(look, own);
    var mesh = look.mesh(lookStem);
    var assets = look;
    var fit = 1.0;
    if (mesh == null) {
      if (shared || !look.missing(lookStem)) return false;
      mesh = own.mesh(stem);
      assets = own;
      if (mesh == null) return false;
    } else if (!shared) {
      // A mesh of S2 that stands for one of the session's season takes
      // that mesh's height.
      final src = own.mesh(stem);
      if (src == null) return false;
      fit = mesh.width > 0 ? src.width / mesh.width : 1;
    }
    final art = identical(assets, look)
        ? _art.mesh(PlayAssets.lowerOf(lookStem), mesh)
        : null;
    if (art == null && v['world'] == true) return false;
    mesh = art ?? mesh;
    final h = size.height;
    canvas
      ..save()
      ..translate(x * size.width, y * h);
    var turned = false, mirrored = false;
    final fill = _fillOf(v);
    final meter =
        fill != null && PlayAssets.lowerOf(lookStem).contains('progressfill');
    if (v case {
      'xx': final double xx,
      'xy': final double xy,
      'yx': final double yx,
      'yy': final double yy,
    }) {
      // The mesh's axes through the camera, also when the agent turns out
      // of the view plane. A mesh with a body along z draws its vertices
      // projected with the z axis too, its faces that turn to the camera.
      final k = h * fit, zx = v['zx'], zy = v['zy'];
      // The view's y grows downwards. An unmirrored agent's axes have a
      // negative determinant there.
      mirrored = xx * yy - xy * yx > 0;
      // A struggle meter turned out of the view plane goes through the
      // camera as its button does, both in one tilted plane.
      final out =
          zx is double &&
          zy is double &&
          zx.abs() + zy.abs() > 0.02 * (xx.abs() + yy.abs());
      if ((mesh.solid || meter && out) && zx is double && zy is double) {
        turned = true;
        _perspective = _perspectiveOf(v, h, fit);
        _proj
          ..[0] = xx * k
          ..[1] = xy * k
          ..[2] = yx * k
          ..[3] = yy * k
          ..[4] = zx * k
          ..[5] = zy * k;
      } else {
        final m = _axes;
        m[0] = xx * k;
        m[1] = xy * k;
        m[4] = yx * k;
        m[5] = yy * k;
        canvas.transform(m);
      }
    } else {
      final roll = v['roll'];
      if (roll is double && roll != 0) canvas.rotate(-roll * math.pi / 180);
      canvas.scale(sx * h * fit, -sy * h * fit);
    }
    // "Render Diffuse Color" tints the agent's materials (the black fill
    // behind the frying pan's text), as do the UI material's own Diffuse
    // Color and Light Intensity (the cards' black fills, the next time on
    // logo that brightens from black). A lit S1 material that its scene
    // leaves unlit has the colour that the mod sets as its shade.
    final t = _tintOf(v);
    final alpha8 = ((t >>> 24) * a).round();
    _paint.color = Color.fromARGB(alpha8, 255, 255, 255);
    // The vertices' colours multiply the texture by the tint and its alpha.
    // Impeller left a layer's colour filter out from the second tinted
    // agent of a picture on, and the paint's alpha did not fade a textured
    // mesh (Ep202's death screen drew its red opaque).
    final coloured = (t & 0xFFFFFF) != 0xFFFFFF || alpha8 < 255;
    if (meter) {
      _meter(canvas, mesh, assets, v, fill, alpha8, turned, own: ownMesh);
      canvas.restore();
      return true;
    }
    if (mesh.parts.isEmpty) {
      // S2's QTE arrows are skinned 3D arrows; a flat block arrow along the
      // mesh's +y stands for them.
      if (PlayAssets.lowerOf(lookStem).contains('arrow')) {
        _blockArrow(canvas, mesh, assets.image('ui_quicktimeEvent_arrow'));
      }
      canvas.restore();
      return true;
    }
    final row = spec.rows[lower] ?? 0.0;
    // A mesh of several textures whose agent draws only one of them (S2's
    // reticle cursor, its mouse and pad pictures in one, or the S1 cursor it
    // stands for) draws only that part: the agent's texture instances have
    // no other.
    final ownTexture = v['texture'];
    var onlyOwn = false;
    if (mesh.parts.length > 1) {
      for (final p in mesh.parts) {
        // A texture the season does not have draws nothing in its place
        // (Ep202's crafted hoe names its second material, and its stone
        // part drew nothing).
        if (p.texture case final t? when t == ownTexture) {
          onlyOwn = !assets.missingImage(t);
        }
      }
    }
    for (final part in mesh.parts) {
      final texture = part.texture;
      if (onlyOwn && texture != ownTexture && part.textureIn(v) == null) {
        continue;
      }
      if (texture == null) {
        // An untextured UI material is lit white; the unlit stand-in is a
        // light grey.
        _plain.color = Color.fromARGB(
          _blended(alpha8, t),
          (0xE6 * ((t >> 16) & 0xff)) ~/ 255,
          (0xE6 * ((t >> 8) & 0xff)) ~/ 255,
          (0xE6 * (t & 0xff)) ~/ 255,
        );
        canvas.drawVertices(
          turned
              ? _turnedVertices(part, null)
              : _vertices[part] ??= _verticesOf(part),
          BlendMode.srcOver,
          _plain,
        );
        continue;
      }
      final alias = shared ? null : spec.textures[part.lowerName];
      final keys = alias == null ? null : _aliasKeys(alias);
      final now = keys == null ? part.textureIn(v) : v[keys[0]];
      // An empty texture or a texture's visibility key that is off hides
      // the part (S1's inventory cell, "ui_inventory_cellSelected - Visible").
      if (now == '' || now == false) continue;
      final name = now is String && now != alias ? now : texture;
      // A swapped-in texture of S1 (an inventory item's icon) that S2
      // lacks is S1's own. A prompt in the look of another input draws its
      // part's own picture while the game shows the part's texture.
      final drawn = part.image;
      var image = drawn != null && name == texture
          ? _art.image(drawn)
          : assets.image(name) ??
                (assets.missingImage(name) ? own.image(name) : null);
      if (image == null) continue;
      image = _art.flat(name, image) ?? image;
      // The material's runtime Diffuse Color multiplies the agent's tint
      // (S2's verb pill, white while selected and black after a deselect).
      var pt = t, pa = alpha8;
      if (part.colorIn(v) case final double c when c != 0xFFFFFFFF) {
        pt = _times(t, c.toInt());
        pa = (alpha8 * ((c.toInt() >>> 24) / 255)).round();
      }
      pa = _blended(pa, pt);
      final pc = coloured || pt != t;
      final pargb = pa << 24 | (pt & 0xFFFFFF);
      final mk = keys ?? part.moveKeys!;
      final m0 = keys == null ? 0 : 1;
      _paint
        ..shader = _shaderOf(
          image,
          v[mk[m0]] ?? v['uvU'],
          v[mk[m0 + 1]] ?? v['uvV'],
          row,
          scaleU: v[mk[m0 + 2]],
          scaleV: v[mk[m0 + 3]],
        )
        ..color = pc ? const Color(0xFFFFFFFF) : _paint.color;
      final vertices = turned
          ? _turnedVertices(part, pc ? pargb : null)
          : pc
          ? _tintedOf(part, pargb)
          : _vertices[part] ??= _verticesOf(part);
      // A part that keeps its picture's side shows it unmirrored on a
      // mirrored agent, about its own middle.
      final flip = mirrored && !turned && part.keepsSide;
      if (flip) {
        canvas
          ..save()
          ..translate(2 * part.middleX, 0)
          ..scale(-1, 1);
      }
      canvas.drawVertices(vertices, BlendMode.modulate, _paint);
      if (flip) canvas.restore();
    }
    _paint.color = Color.fromARGB(alpha8, 255, 255, 255);
    if (!shared && spec.ownParts.isNotEmpty) {
      if (own.mesh(stem) case final src?) {
        _drawOwnParts(canvas, src, v, fit, turned);
      }
    }
    canvas.restore();
    return true;
  }

  /// Draws the parts of the season's own mesh [src] that [spec] keeps
  /// (S1's pointer above a timed key, which S2's prompt lacks) while the
  /// game shows them, in [src]'s units on a canvas set for its S2 mesh at
  /// [fit] times its size.
  void _drawOwnParts(
    Canvas canvas,
    UiMesh src,
    Map<String, Object?> v,
    double fit,
    bool turned,
  ) {
    var scaled = false;
    for (final part in src.parts) {
      final texture = part.texture;
      if (texture == null || !spec.ownParts.contains(texture)) continue;
      final now = part.textureIn(v);
      if (now is! String || now.isEmpty) continue;
      final image = own.image(now);
      if (image == null) continue;
      if (!scaled) {
        scaled = true;
        if (turned) {
          for (var i = 0; i < _proj.length; i++) {
            _proj[i] /= fit;
          }
          _persp[13] /= fit;
        } else {
          canvas.scale(1 / fit);
        }
      }
      final mk = part.moveKeys!;
      _paint.shader = _shaderOf(
        image,
        v[mk[0]],
        v[mk[1]],
        0,
        scaleU: v[mk[2]],
        scaleV: v[mk[3]],
      );
      canvas.drawVertices(
        turned
            ? _turnedVertices(part, null)
            : _vertices[part] ??= _verticesOf(part),
        BlendMode.modulate,
        _paint,
      );
    }
  }

  /// The item keys of the texture [own] of the season's own mesh: its
  /// texture, its moves along u and v and its scales along u and v.
  static List<String> _aliasKeys(String own) => _aliased[own] ??= [
    // alloc: a texture's keys, once per texture
    for (final p in const ['tex.', 'mu.', 'mv.', 'su.', 'sv.']) '$p$own',
  ];

  static final _aliased = <String, List<String>>{};

  /// Draws a struggle meter [mesh] filled to [share]. Its first part is the
  /// ring round a pad button, its second the band round a key, which the
  /// keyboard's fill chore shows. The fill chore moves the texture along u
  /// from 0 to 0.5 over its length and the texture is opaque over its first
  /// half [LOCAL S1 ui_struggle_mashProgressFillKeyboard.chore, S2
  /// ui_quicktimeEvent_struggleMashProgressFillKeyboard.chore,
  /// ui_quicktimeEvent_struggleMashProgressMeter.d3dtx]. S2's meter takes
  /// the green that its fill chores key on the material, which the ring and
  /// the band share with one texture name. The season's [own] meter (S1's)
  /// takes the agent's colour, which its fill chores key [LOCAL S1
  /// ui_struggle_mashProgressFillKeyboard.chore, Render Diffuse Color].
  void _meter(
    Canvas canvas,
    UiMesh mesh,
    PlayAssets assets,
    Map<String, Object?> v,
    double share,
    int alpha8,
    bool turned, {
    required bool own,
  }) {
    final parts = mesh.parts;
    if (parts.isEmpty) return;
    final part = parts.length > 1 && v['fill2'] is double ? parts[1] : parts[0];
    final texture = part.texture;
    final image = texture == null ? null : assets.image(texture);
    if (image == null) return;
    final tint = own ? _tintOf(v) : _times(meterGreen, _tintOf(v));
    final argb = _blended(alpha8, tint) << 24 | (tint & 0xFFFFFF);
    _paint
      ..shader = _meterShader(image, share.clamp(0.0, 1.0) * 0.5)
      ..color = const Color(0xFFFFFFFF);
    canvas.drawVertices(
      turned ? _turnedVertices(part, argb) : _tintedOf(part, argb),
      BlendMode.modulate,
      _paint,
    );
  }

  /// S2's struggle meter green [LOCAL S2
  /// ui_quicktimeEvent_struggleMashProgressFill.chore].
  static const meterGreen = 0xFF24C108;

  /// The shader of a meter's texture moved [offset] along u, repeated.
  static ui.ImageShader _meterShader(ui.Image image, double offset) {
    final key = (image, (offset * 512).round());
    if (_meterShaders.length > 64) _meterShaders.clear();
    // alloc: a meter's shader at a new share, a 512th of the fill apart
    return _meterShaders[key] ??= ui.ImageShader(
      image,
      TileMode.repeated,
      TileMode.clamp,
      (Matrix4.diagonal3Values(
        1 / image.width,
        1 / image.height,
        1,
      )..setTranslationRaw(-key.$2 / 512, 0, 0)).storage,
    );
  }

  static final _meterShaders = <(ui.Image, int), ui.ImageShader>{};

  /// The alpha [alpha8] of a part in the tint [argb] as it draws over the
  /// scene ([blendAlpha]). A light pill of 0.6 shows as 0.79, as the
  /// shipped frame shows it [LOCAL Ep202 shipped frame at 157.97 s].
  int _blended(int alpha8, int argb) => alpha8 >= 255 || !linearBlend
      ? alpha8
      : (255 * blendAlpha(true, alpha8 / 255, argb)).round();

  void _blockArrow(Canvas canvas, UiMesh mesh, ui.Image? stone) {
    final w = mesh.width, h = mesh.height;
    final x0 = mesh.minX, y0 = mesh.minY;
    final shaft = w * 0.3, neck = y0 + h * 0.55;
    final path = _arrowPath
      ..reset()
      ..moveTo(x0 + (w - shaft) / 2, y0)
      ..lineTo(x0 + (w + shaft) / 2, y0)
      ..lineTo(x0 + (w + shaft) / 2, neck)
      ..lineTo(x0 + w, neck)
      ..lineTo(x0 + w / 2, y0 + h)
      ..lineTo(x0, neck)
      ..lineTo(x0 + (w - shaft) / 2, neck)
      ..close();
    final a = _paint.color.a;
    if (stone != null) {
      _stone.color = Color.fromRGBO(255, 255, 255, a);
      canvas
        ..save()
        ..clipPath(path)
        ..drawRect(
          Rect.fromLTWH(x0, y0, w, h),
          _stone..shader = _arrowShader(stone, mesh),
        )
        ..restore();
    } else {
      canvas.drawPath(path, _plain..color = Color.fromRGBO(170, 170, 170, a));
    }
    canvas.drawPath(
      path,
      _ring
        ..strokeWidth = w * 0.08
        ..color = Color.fromRGBO(0, 0, 0, a),
    );
  }

  /// The stone texture across the arrow's box.
  ui.ImageShader _arrowShader(ui.Image stone, UiMesh mesh) =>
      _arrowShaders[mesh] ??= ui.ImageShader(
        stone,
        TileMode.clamp,
        TileMode.clamp,
        (Matrix4.translationValues(mesh.minX, mesh.minY, 0)..scaleByDouble(
              mesh.width / stone.width,
              mesh.height / stone.height,
              1,
              1,
            ))
            .storage,
      );

  final _arrowPath = Path();

  /// The projection of a turned mesh's x, y and z ([drawAgent]): the
  /// screen's x and y of one unit along each.
  static final _proj = Float64List(6);

  /// The camera's view of a turned mesh ([drawAgent]): its origin and its
  /// x, y and z axes in the camera's space, the focal length in pixels and
  /// the mesh's scale. A turned mesh with it draws each vertex through the
  /// camera, as the renderer does.
  static final _persp = Float64List(14);
  static var _perspective = false;

  /// Sets [_persp] from the item [v] for a view [h] pixels high and a mesh
  /// at [fit] times its size. Returns whether [v] holds the camera's view.
  static bool _perspectiveOf(Map<String, Object?> v, double h, double fit) {
    const keys = [
      'cx',
      'cy',
      'cz',
      'cxx',
      'cxy',
      'cxz',
      'cyx',
      'cyy',
      'cyz',
      'czx',
      'czy',
      'czz',
    ];
    for (var i = 0; i < keys.length; i++) {
      final e = v[keys[i]];
      if (e is! double || !e.isFinite) return false;
      _persp[i] = e;
    }
    final f = v['cf'];
    if (f is! double || _persp[2] == 0) return false;
    _persp
      ..[12] = f * h
      ..[13] = fit;
    return true;
  }

  /// [part]'s faces that turn to the camera through [_proj], their vertices
  /// projected into kept storage.
  ui.Vertices _turnedVertices(UiMeshPart part, int? argb) {
    final src = part.solid, n = src.length ~/ 3, p = _proj;
    final xy = _turnedXy[part] ??= Float32List(n * 2); // alloc: a part's first
    final c = _persp;
    // The point that the camera puts at the mesh's origin, which the canvas
    // is moved to.
    final ox = c[0] / c[2], oy = c[1] / c[2], fh = c[12], k = c[13];
    var flat = true;
    for (var i = 0; i < n; i++) {
      final x = src[i * 3], y = src[i * 3 + 1], z = src[i * 3 + 2];
      if (z != src[2]) flat = false;
      if (_perspective) {
        // worldToScreenInto puts a point at (w/2 - x f/z, h/2 - y f/z).
        final px = c[0] + k * (x * c[3] + y * c[6] + z * c[9]);
        final py = c[1] + k * (x * c[4] + y * c[7] + z * c[10]);
        final pz = c[2] + k * (x * c[5] + y * c[8] + z * c[11]);
        xy[i * 2] = -fh * (px / pz - ox);
        xy[i * 2 + 1] = -fh * (py / pz - oy);
      } else {
        xy[i * 2] = x * p[0] + y * p[2] + z * p[4];
        xy[i * 2 + 1] = x * p[1] + y * p[3] + z * p[5];
      }
    }
    final faces = part.faces;
    final kept = _turnedFaces[part] ??= Uint16List(
      faces.length,
    ); // alloc: a part's first
    var count = 0;
    for (var f = 0; f + 2 < faces.length; f += 3) {
      final a = faces[f] * 2, b = faces[f + 1] * 2, c = faces[f + 2] * 2;
      // A face toward the camera winds clockwise on the screen, y down.
      final area =
          (xy[b] - xy[a]) * (xy[c + 1] - xy[a + 1]) -
          (xy[b + 1] - xy[a + 1]) * (xy[c] - xy[a]);
      // A flat part draws its faces of either winding.
      if (area >= 0 && !flat) continue;
      kept
        ..[count++] = faces[f]
        ..[count++] = faces[f + 1]
        ..[count++] = faces[f + 2];
    }
    // alloc: a turned mesh's vertices, each paint that moves it
    return ui.Vertices.raw(
      VertexMode.triangles,
      xy,
      textureCoordinates: part.texture == null ? null : part.uvs,
      colors: argb == null
          ? null
          : (Int32List(n)..fillRange(0, n, argb.toSigned(32))),
      indices: Uint16List.sublistView(kept, 0, count),
    );
  }

  static final _turnedXy = Expando<Float32List>();
  static final _turnedFaces = Expando<Uint16List>();

  /// The mesh-to-screen matrix of [drawAgent], column-major.
  static final _axes = Float64List(16)
    ..[10] = 1
    ..[15] = 1;
  final _stone = Paint()..filterQuality = FilterQuality.none;
  static final _arrowShaders = Expando<ui.ImageShader>();

  /// The agent's colour as 0xAARRGGBB: its shade or "Render Diffuse
  /// Color" times the UI material's Diffuse Color (`diffuse`), its rgb
  /// times the material's Light Intensity (`light`).
  static int _tintOf(Map<String, Object?> v) {
    final tint = v['shade'] ?? v['tint'],
        diffuse = v['diffuse'],
        light = v['light'];
    final t = tint is double ? tint.toInt() : 0xFFFFFFFF;
    if (diffuse is! double && light is! double) return t;
    final d = diffuse is double ? diffuse.toInt() : 0xFFFFFFFF;
    final k = light is double ? light.clamp(0.0, 1.0) : 1.0;
    int ch(int shift) =>
        (((t >> shift) & 0xff) * ((d >> shift) & 0xff) / 255 * k).round();
    return (t & 0xff000000) | (ch(16) << 16) | (ch(8) << 8) | ch(0);
  }

  /// The colours [a] and [b], 0xAARRGGBB, multiplied channel by channel
  /// but for alpha, which stays [a]'s.
  static int _times(int a, int b) {
    int ch(int shift) =>
        (((a >> shift) & 0xff) * ((b >> shift) & 0xff) / 255).round();
    return (a & 0xff000000) | (ch(16) << 16) | (ch(8) << 8) | ch(0);
  }

  static double? _fillOf(Map<String, Object?> v) =>
      switch ((v['fill1'], v['fill2'], v['fill3'])) {
        (final double f, _, _) ||
        (_, final double f, _) ||
        (_, _, final double f) => f,
        _ => null,
      };

  void _drawText(
    Canvas canvas,
    Size size,
    Map<String, Object?> v,
    String text,
    double x,
    double y,
    double a,
  ) {
    final font = v['font'];
    final scale = v['textScale'];
    final colour = v['textColor'];
    final c = colour is double ? colour.toInt() : 0xFFFFFFFF;
    final px =
        fontPixels(font is String ? font : '') *
        (scale is double ? scale : 1) *
        size.height /
        1080;
    final cache = _texts[v] ??= _TextCache(); // alloc: a text's first use
    final tp = cache.painter;
    final pxRound = px.round(), alpha = (a * 255).round();
    if (!identical(cache.text, text) ||
        cache.px != pxRound ||
        cache.color != c ||
        cache.alpha != alpha) {
      cache
        ..text = text
        ..px = pxRound
        ..color = c
        ..alpha = alpha;
      // alloc: a changed text only
      tp
        ..text = TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: textFamily,
            fontSize: px,
            color: Color(c).withValues(alpha: ((c >>> 24) / 255) * a),
            shadows: const [Shadow(offset: Offset(2, 2))],
          ),
        )
        ..textAlign = TextAlign.center
        ..layout(maxWidth: size.width);
    }
    tp.paint(
      canvas,
      Offset(x * size.width - tp.width / 2, y * size.height - tp.height / 2),
    );
  }

  /// The font family of the screens' texts; null takes the platform's.
  static String? textFamily;

  static final _texts = Expando<_TextCache>();

  /// A game font's line height at 1080 lines, from its file name: S2's
  /// Gameplay, Menu and S1's fonts in their small, medium and large sizes
  /// [LOCAL the S2 season's fonts, fonts/<name>.json].
  static double fontPixels(String font) {
    final f = PlayAssets.lowerOf(font);
    // S1's largest Mojang font is `mojangBitmap_big`.
    final size = f.contains('large') || f.contains('big')
        ? 2
        : f.contains('medium')
        ? 1
        : 0;
    if (f.contains('gameplaydisplay')) return const [31.0, 48.0, 72.0][size];
    if (f.contains('gameplaybody')) return const [30.0, 40.0, 60.0][size];
    if (f.contains('menubody')) return const [28.0, 40.0, 60.0][size];
    if (f.contains('menudisplay')) return const [26.0, 40.0, 60.0][size];
    return const [30.0, 45.0, 64.0][size];
  }

  static ui.Vertices _verticesOf(UiMeshPart part) => ui.Vertices.raw(
    VertexMode.triangles,
    part.positions,
    textureCoordinates: part.texture == null ? null : part.uvs,
    indices: part.indices,
  );

  /// [part]'s vertices in the colour [argb], made again when the tint of
  /// the part changes.
  static ui.Vertices _tintedOf(UiMeshPart part, int argb) {
    final kept = _tinted[part];
    if (kept != null && kept.$1 == argb) return kept.$2;
    // alloc: a part's vertices in a new tint
    final colors = Int32List(part.positions.length ~/ 2)
      ..fillRange(0, part.positions.length ~/ 2, argb.toSigned(32));
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      part.positions,
      textureCoordinates: part.uvs,
      colors: colors,
      indices: part.indices,
    );
    _tinted[part] = (argb, vertices);
    return vertices;
  }

  /// A replica's screen changes in place and raises its version.
  @override
  bool shouldRepaint(SceneScreenPainter old) =>
      !identical(old.screen, screen) || old.version != version;
}

/// A text agent's laid-out text and what it was laid out for.
final class _TextCache {
  final painter = TextPainter(textDirection: TextDirection.ltr);
  String? text;
  int px = -1, color = 0, alpha = -1;
}

/// The shaders of the images by their texture offsets and scales along u
/// and v.
final _offsetShaders =
    <(ui.Image, double, double, double, double), ui.ImageShader>{};

/// The shader of [image] for the parts' texture coordinates, 0 to 1 across
/// any texture, moved along u by [offsetU] (S1's slider handle, selected)
/// and along v by [offsetV] (the UI material's texture offset, which the
/// list buttons' select chores key to the atlas's selected row) and [row],
/// and scaled by [scaleU] and [scaleV] (a frame of S1's heart flipbook is a
/// quarter of its texture).
ui.ImageShader _shaderOf(
  ui.Image image,
  Object? offsetU,
  Object? offsetV,
  double row, {
  Object? scaleU,
  Object? scaleV,
}) {
  // A move by a whole texture draws the texture in place, as a repeating
  // sampler draws it (S2's recipe button keys Diffuse Move V 1) [INF].
  final u = offsetU is double && offsetU.isFinite ? _fraction(offsetU) : 0.0;
  final v =
      (offsetV is double && offsetV.isFinite ? _fraction(offsetV) : 0.0) + row;
  final su = scaleU is double && scaleU > 0 ? scaleU : 1.0;
  final sv = scaleV is double && scaleV > 0 ? scaleV : 1.0;
  // A chore that moves the offset makes a shader a frame while it plays.
  if (_offsetShaders.length > 256) _offsetShaders.clear();
  // alloc: an image's first shader at an offset
  return _offsetShaders[(image, u, v, su, sv)] ??= ui.ImageShader(
    image,
    TileMode.clamp,
    TileMode.clamp,
    (Matrix4.diagonal3Values(
      1 / (image.width * su),
      1 / (image.height * sv),
      1,
    )..setTranslationRaw(-u / su, -v / sv, 0)).storage,
  );
}

/// [x] less its whole part, of the sign of [x].
double _fraction(double x) => x - x.truncateToDouble();

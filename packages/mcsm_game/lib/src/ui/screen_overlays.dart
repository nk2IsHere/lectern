import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart' show ScreenQuad;
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

double _f(double x) => ucrt.r32(x);

/// 1e-6 as a float, the exe's floor for a fade time and its alpha cut.
final double _tiny = ucrt.f32FromBits(0x358637bd);

/// A T3Overlay as the slice's typed JSON holds it (json/overlay/): its
/// background texture, its sprites, its minimum display and fade times.
class OverlayData {
  OverlayData({
    required this.minDisplay,
    required this.fade,
    this.background,
    this.sprites = const [],
  });
  final double minDisplay, fade;
  final String? background;
  final List<OverlaySprite> sprites;

  /// The overlay [file] from the slice at [root] (its sprites from
  /// json/sprite/), null when the slice lacks it.
  static OverlayData? load(String root, String file) {
    final m = _record(root, 'overlay', file);
    if (m == null) return null;
    final params = m['mParams'] as Map;
    return OverlayData(
      minDisplay: (params['mMinDisplayTime'] as num).toDouble(),
      fade: (params['mFadeTime'] as num).toDouble(),
      background: _stem((params['mhBackgroundTexture'] as Map)['file']),
      sprites: [
        for (final o in m['mSpriteObjects'] as List)
          ?OverlaySprite.load(root, (o as Map)['mParams'] as Map),
      ],
    );
  }
}

/// One T3OverlaySpriteParams with its ParticleSprite: the texture and its
/// grid, the sprite's size, the overlay's place and size for it, its first
/// animation's cells and speed, and whether it loops (mFlags bit 0).
class OverlaySprite {
  OverlaySprite({
    required this.texture,
    required this.columns,
    required this.rows,
    required this.spriteSize,
    required this.position,
    required this.size,
    required this.start,
    required this.count,
    required this.speed,
    required this.loop,
    required this.blend,
  });
  final String texture;
  final int columns, rows, start, count, blend;
  final List<double> spriteSize, position, size;
  final double speed;
  final bool loop;

  static OverlaySprite? load(String root, Map p) {
    final file = (p['mhSprite'] as Map)['file'];
    if (file is! String) return null;
    final s = _record(root, 'sprite', file);
    if (s == null) return null;
    final textures = s['mhTexture'] as List;
    final texture = textures.isEmpty
        ? null
        : _stem((textures.first as Map)['file']);
    final anims = s['mAnimations'] as List;
    if (texture == null || anims.isEmpty) return null;
    // The animation the overlay names, else the first: T3OverlaySprite
    // takes index 0 when the name finds none (every shipped one names
    // none) (formats/s2/overlays.md "Drawing").
    final a = anims.first as Map;
    List<double> v2(Object? v) => [
      for (final x in v as List) (x as num).toDouble(),
    ];
    return OverlaySprite(
      texture: texture,
      columns: s['mTextureX'] as int,
      rows: s['mTextureY'] as int,
      spriteSize: v2(s['mSpriteSize']),
      position: v2(p['mInitialPosition']),
      size: v2(p['mSize']),
      start: a['mStartFrame'] as int,
      count: a['mFrameCount'] as int,
      speed: (p['mAnimationSpeed'] as num).toDouble(),
      loop: (p['mFlags'] as int) & 1 != 0,
      blend: (s['mBlendMode'] as Map)['mVal'] as int,
    );
  }
}

Map? _record(String root, String ext, String file) {
  final f = File(sliceFile(root, 'json/$ext/$file.json'));
  if (!f.existsSync()) return null;
  return (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
}

String? _stem(Object? file) => file is String
    ? (file.contains('.') ? file.substring(0, file.lastIndexOf('.')) : file)
    : null;

/// One shown or idle overlay: its main-thread flags and the render
/// thread's object (formats/s2/overlays.md "The manager").
class _Instance {
  _Instance(this.file, this.data);
  final String file;
  final OverlayData data;

  /// Commands for the render update: (0 bump, value), (1 hitch bump,
  /// value), (2 show, mode).
  final commands = <(int, double)>[];

  /// The main thread's "showing" flag (OverlayIsShowing), the hide
  /// countdown in rendered frames, the hitch bump.
  bool showing = false, dropped = false;
  int countdown = 0;
  double hitch = 0;

  /// The render object: its time left, visibility and running time.
  double remaining = 0, time = 0;
  bool visible = false;

  /// T3Overlay's show: the minimum display time starts when it was idle.
  void setVisible(bool on) {
    if (on) _minimum();
    visible = on;
  }

  void bump(double t) {
    _minimum();
    if (_f(remaining - t) < 0) remaining = t;
  }

  void _minimum() {
    final m = data.minDisplay;
    if (m > 0 && !(remaining > 0) && !visible) {
      if (_f(remaining - m) < 0) remaining = m;
    }
  }

  bool get active => remaining > 0 || visible;
}

/// Minecraft2.exe's overlay manager: Lua's and the engine's show and hide
/// requests (OverlayShow, the loading screen, the save indicator around
/// each save), the render side's update of each shown overlay with the
/// frame's time step, and the quads they draw (formats/s2/overlays.md).
/// The exe runs the render side on its render thread with the wall clock;
/// the session runs it at its render step with the frame's dt.
class ScreenOverlays {
  ScreenOverlays(this._load);
  final OverlayData? Function(String file) _load;

  final _byFile = <String, _Instance>{};

  /// The render list, in the order instances were shown.
  final _list = <_Instance>[];

  /// The loading screen's fade: its state (0 none, 1 to black, 2 the
  /// overlay in, 3 the overlay out, 4 from black), value and rate.
  int _state = 0;
  double _value = 0, _rate = 0;
  _Instance? _progress;

  /// The quads the last render update drew.
  List<ScreenQuad> quads = const [];

  _Instance? _find(String file, {bool create = false}) {
    final key = file.toLowerCase();
    if (_byFile[key] case final i?) return i;
    if (!create) return null;
    final data = _load(file);
    if (data == null) return null;
    return _byFile[key] = _Instance(file, data);
  }

  void _activate(_Instance i) {
    i.showing = true;
    i.dropped = false;
    if (!_list.contains(i)) _list.add(i);
  }

  /// `OverlayShow` and the engine's own shows: [mode] 0 shows (the loading
  /// screen's fade when it has a background), 1 shows (the save
  /// indicator), 2 hides; a hide of an overlay never shown does nothing.
  void show(String file, int mode) {
    final i = _find(file, create: mode != 2);
    if (i == null) return;
    _activate(i);
    i.countdown = 0;
    i.commands.add((2, mode.toDouble()));
  }

  /// `OverlayBump`: keep it [t] seconds more; `OverlayBumpOnHitch`.
  void bump(String file, double t, {bool onHitch = false}) {
    final i = _find(file, create: true);
    if (i == null) return;
    _activate(i);
    i.countdown = 0;
    i.commands.add((onHitch ? 1 : 0, t));
  }

  /// `OverlayShowLoadingScreen(false)`: hides it four rendered frames
  /// later.
  void hideLater(String file) {
    final i = _find(file);
    if (i == null) return;
    if (i.countdown < 4) i.countdown = 4;
  }

  /// `OverlayIsShowing`.
  bool isShowing(String file) => _find(file)?.showing ?? false;

  /// The render side's update for one frame of [dt] seconds.
  void render(double dt) {
    final x = _f(dt * _rate);
    var fromBlack = false, done = false, fading = false, black = false;
    switch (_state) {
      case 1:
        fromBlack = true;
        _value = _f(_value - x);
        if (!(_value > 0)) {
          _state = 2;
          _value = 0;
        }
      case 2:
        fading = true;
        _value = _f(_value + x);
        if (_value >= 1) {
          _state = 0;
          _value = 1;
        }
      case 3:
        black = _progress != null;
        fading = true;
        _value = _f(_value - x);
        if (!(_value > 0)) {
          _state = 4;
          _value = 0;
        }
      case 4:
        fromBlack = true;
        _value = _f(_value + x);
        if (_value >= 1) {
          _state = 0;
          _value = 1;
          done = true;
        }
    }
    final out = <ScreenQuad>[];
    // The fade's black, under the overlays.
    if ((fromBlack && _value < 1) || black) {
      out.add(
        ScreenQuad(
          rect: const [0, 0, 1, 1],
          color: [0, 0, 0, fromBlack ? _f(1 - _value) : 1],
        ),
      );
    }
    for (final i in [..._list]) {
      var isProgress = identical(i, _progress);
      for (final (kind, v) in i.commands) {
        switch (kind) {
          case 0:
            i.bump(v);
          case 1:
            i.hitch = v;
          default:
            if (v != 2) {
              i.setVisible(true);
              if (v == 0 && i.data.background != null && !isProgress) {
                _value = switch (_state) {
                  0 => 1,
                  2 || 3 => 0,
                  _ => _value,
                };
                _state = switch (_state) {
                  0 || 1 || 4 => 1,
                  2 || 3 => 2,
                  _ => _state,
                };
                final f = i.data.fade;
                _rate = _f(1 / (_f(f - _tiny) >= 0 ? f : _tiny));
                _progress = i;
                isProgress = fromBlack = true;
              }
            } else if (i.visible) {
              if (isProgress) {
                if (_state == 0) _value = 1;
                _state = switch (_state) {
                  0 || 2 || 3 => 3,
                  1 || 4 => 4,
                  _ => _state,
                };
                i.bump(i.data.fade);
              }
              i.setVisible(false);
            }
        }
      }
      i.commands.clear();
      final double a1, a2;
      if (isProgress) {
        if (fromBlack) {
          (a1, a2) = (0, 0);
          if (done) {
            i
              ..visible = false
              ..remaining = 0;
            _progress = null;
            done = false;
          }
        } else if (fading) {
          (a1, a2) = (_value, _value);
        } else {
          (a1, a2) = (1, 1);
        }
      } else {
        (a1, a2) = (1, 0);
      }
      _draw(i, dt, a1, a2, out);
      if (!(i.hitch > 0) && !i.active) {
        _list.remove(i);
        i.dropped = true;
      }
    }
    quads = out;
  }

  /// T3Overlay's update and draw: its time left runs down, and while it is
  /// shown or has time left its clock runs and its objects draw, the
  /// background with [a2], the sprites with [a1].
  void _draw(
    _Instance i,
    double dt,
    double a1,
    double a2,
    List<ScreenQuad> out,
  ) {
    final r = _f(i.remaining - dt);
    i.remaining = r >= 0 ? r : 0;
    if (!(i.remaining > 0) && !i.visible) return;
    i.time = _f(i.time + dt);
    if (i.data.background case final bg? when a2 > _tiny) {
      // Opaque, its colour scaled by the alpha (formats/s2/overlays.md
      // "Drawing").
      out.add(
        ScreenQuad(
          rect: const [0, 0, 1, 1],
          texture: bg,
          color: [a2, a2, a2, 1],
          blend: 0,
        ),
      );
    }
    if (!(a1 > _tiny)) return;
    for (final s in i.data.sprites) {
      var n = _f(s.speed * i.time).truncate();
      n = s.loop ? n.remainder(s.count) : (n < s.count - 1 ? n : s.count - 1);
      final cell = s.start + n;
      final du = _f(1 / s.columns), dv = _f(1 / s.rows);
      // The row divides by the grid's rows, as the exe does (every shipped
      // grid is square; formats/s2/overlays.md "Drawing").
      final u0 = _f((cell % s.columns) * du), v0 = _f((cell ~/ s.rows) * dv);
      out.add(
        ScreenQuad(
          rect: [
            s.position[0],
            s.position[1],
            _f(s.size[0] * s.spriteSize[0]),
            _f(s.size[1] * s.spriteSize[1]),
          ],
          texture: s.texture,
          uv: [u0, v0, _f(u0 + du), _f(v0 + dv)],
          color: [1, 1, 1, a1],
          blend: s.blend,
        ),
      );
    }
  }

  /// The main thread's update after a frame's render: dropped overlays
  /// stop showing; with [rendered], each hide countdown runs and queues
  /// its hide at zero.
  void afterRender({bool rendered = true}) {
    for (final i in _byFile.values) {
      if (i.dropped) {
        i
          ..dropped = false
          ..showing = false;
      }
      if (rendered && i.countdown > 0 && --i.countdown == 0) {
        i.commands.add((2, 2));
        if (!_list.contains(i)) _list.add(i);
      }
    }
  }

  void snapWrite(SnapWriter w) {
    w
      ..int_(_state)
      ..f64(_value)
      ..f64(_rate)
      ..strOrNull(_progress?.file)
      ..int_(_byFile.length);
    for (final i in _byFile.values) {
      w
        ..str(i.file)
        ..boolean(i.showing)
        ..boolean(i.dropped)
        ..int_(i.countdown)
        ..f64(i.hitch)
        ..f64(i.remaining)
        ..f64(i.time)
        ..boolean(i.visible)
        ..int_(i.commands.length);
      for (final (k, v) in i.commands) {
        w
          ..int_(k)
          ..f64(v);
      }
    }
    w.int_(_list.length);
    for (final i in _list) {
      w.str(i.file);
    }
  }

  void snapRead(SnapReader r) {
    _byFile.clear();
    _list.clear();
    _state = r.int_();
    _value = r.f64();
    _rate = r.f64();
    final progress = r.strOrNull();
    final n = r.int_();
    for (var k = 0; k < n; k++) {
      final file = r.str();
      final showing = r.boolean(), dropped = r.boolean();
      final countdown = r.int_();
      final hitch = r.f64(), remaining = r.f64(), time = r.f64();
      final visible = r.boolean();
      final commands = [for (var c = r.int_(); c > 0; c--) (r.int_(), r.f64())];
      final i = _find(file, create: true);
      if (i == null) continue;
      i
        ..showing = showing
        ..dropped = dropped
        ..countdown = countdown
        ..hitch = hitch
        ..remaining = remaining
        ..time = time
        ..visible = visible
        ..commands.addAll(commands);
    }
    for (var c = r.int_(); c > 0; c--) {
      if (_find(r.str()) case final i?) _list.add(i);
    }
    _progress = progress == null ? null : _find(progress);
    quads = const [];
  }
}

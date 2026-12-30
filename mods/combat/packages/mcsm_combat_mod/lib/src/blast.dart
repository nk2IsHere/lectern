// What one sees of a blast: a flash and a glow that light the place, the fire in
// its smoke and pieces of the ground that fly out.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'armour.dart' show ArmourValues;
import 'dice.dart';
import 'fight.dart';
import 'float_key.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'shown.dart';
import 'values.dart';

/// The values of the sight of a blast.
final class BlastValues {
  BlastValues(ValueMap v)
    : flash = v.number('flash', 0.08),
      glow = v.number('glow', 0.4),
      bright = v.number('bright', 5),
      warm = v.number('warm', 2.4),
      reach = v.number('reach', 9),
      whole = v.number('whole', 3),
      white = v.numbers('white', const [1, 0.93, 0.78]),
      fire = v.numbers('fire', const [1, 0.5, 0.16]),
      burns = v.number('burns', 3),
      soot = v.numbers('soot', const [0.5, 0.45, 0.4]),
      dense = v.number('dense', 0.55),
      clears = v.number('clears', 0.7),
      poofs = v.text('poofs').toLowerCase(),
      camera = v.number('camera', 0.5),
      far = v.number('far', 14),
      earth = v.text('earth'),
      count = v.number('count', 14).round(),
      size = v.numbers('size', const [0.17, 0.32]),
      up = v.numbers('up', const [4.5, 8]),
      out = v.numbers('out', const [1.4, 4.4]),
      stay = v.number('stay', 3),
      past = v.number('past', 8).round(),
      breaks = v.number('breaks', 2.5) {
    v.check();
  }

  /// The seconds of the white flash and those in which the glow after it fades.
  final double flash, glow;

  /// The strength of the light in the flash and at the beginning of the glow, the
  /// distance at which it ends and the one up to which it is whole.
  final double bright, warm, reach, whole;

  /// The colours of the two, red, green and blue.
  final List<double> white, fire;

  /// The factor of the number of puffs that burn in the game's effect.
  final double burns;

  /// The colour of the smoke after the fire, how dense it is then and the seconds
  /// from the blast until it is gone. The smoke has no light of the scene, thus
  /// a place at night has a darker one.
  final List<double> soot;
  final double dense, clears;

  /// The beginning of the names of the emitters from which the bodies go up in
  /// smoke. Many at once are a white wall, and they have the colour of the soot
  /// after a blast.
  final String poofs;

  /// The way of the camera from a blast right beside the player, and the distance
  /// at which the camera does not move any more.
  final double camera, far;

  /// The mesh of the pieces of the ground, a cube of a metre around its middle,
  /// or empty for none, and their number in a blast.
  final String earth;
  final int count;

  /// The least and the most of their size, of their speed up, of their way over
  /// the ground, and the seconds for which they stay.
  final List<double> size, up, out;
  final double stay;

  /// The number of small pieces that fly past the camera from a blast near the
  /// player.
  final int past;

  /// The metres within which it breaks the blocks of the player.
  final double breaks;
}

/// The keys of a light in each season.
final _lights = [
  for (final p in const ['Light', 'EnvLight -'])
    (
      on: symbolOfLua(p == 'Light' ? 'Light Turned On' : 'EnvLight - Enabled'),
      colour: symbolOfLua('$p Color'),
      strength: symbolOfLua('$p Intensity'),
      reach: symbolOfLua(
        p == 'Light' ? 'Light Max Distance' : 'EnvLight - Radius',
      ),
    ),
];
final _whole = symbolOfLua('Light Min Distance');
final _baked = symbolOfLua('Dynamic on LightMap');
final _lamp = symbolOfLua('Light Look Lamp');
final _groups = symbolOfLua('Light Groups');
final _size = symbolOfLua('Render Global Scale');
final _colourOf = symbolOfLua('Render Diffuse Color');
final _tint = symbolOfLua('Emitter - Global Tint');
final _rate = symbolOfLua('Emitter - Spawn Rate');
final _alpha = symbolOfLua('Emitter - Global Alpha');
final _lives = symbolOfLua('Emitter - PP Lifespan Max');
final _livesLeast = symbolOfLua('Emitter - PP Lifespan Min');

/// The light of one blast.
final class _Light {
  _Light(this.agent);
  final GameAgent agent;

  /// The seconds since its blast, or -1.
  double since = -1;
}

/// A piece of the ground. Its whole way is known as it starts: a flight and two
/// bounces to its place, where it lies on a face.
final class _Piece {
  _Piece(this.agent, {this.isShard = false});
  final GameAgent agent;

  /// Whether it is a piece of an armour.
  final bool isShard;
  double since = -1;

  /// Its size, the place of its start, the way over the ground, the way of its
  /// look and the seconds until it is gone.
  double size = 0, x = 0, z = 0, dx = 0, dz = 0, heading = 0, stay = 0;

  /// The time, the height, the turn and the speed up at the start, at each touch
  /// of the ground and at the end.
  final way = Float64List(16);
}

/// The sight of the blasts of a fight with the values [k].
final class Blasts {
  Blasts(this.fight, int seed) : _dice = Dice(seed ^ 0x3c6ef372);
  final Fight fight;
  final Dice _dice;
  final _shines = <_Light>[], _pieces = <_Piece>[];

  /// The emitters of the smoke, those of the bodies, and the seconds since they
  /// burn, or -1.
  final _smoke = <GameAgent>[], _poofs = <GameAgent>[];
  double _burns = -1;

  /// The values of the last blast.
  BlastValues? _now;

  /// The blasts that can shine at the same time.
  static const _most = 2;

  /// The fall in metres per second in a second.
  static const _gravity = 18.0;

  // alloc-cold: once per fight
  /// The names and the meshes of what the scripts have to make for blasts with
  /// the values [k].
  static List<(String, String)> things(BlastValues k) => [
    for (var i = 0; i < _most; i++) ('light', ''),
    if (k.earth.isNotEmpty)
      for (var i = 0; i < _most * k.count + k.past; i++) ('earth', k.earth),
  ];

  // alloc-cold: once per fight
  /// The same for the pieces of the armour [k].
  static List<(String, String)> shards(ArmourValues k) => [
    for (var i = 0; i < k.pieces.count; i++) ('shard', k.pieces.earth),
  ];

  // alloc-cold: once per thing and fight
  /// Takes the thing [a] that a script made. False for one of another kind.
  bool take(GameSession s, String name, GameAgent a) {
    switch (name) {
      case 'light':
        _shines.add(_Light(a));
        _joinGroups(s, a);
      case 'earth' || 'shard':
        _pieces.add(_Piece(a, isShard: name == 'shard'));
        lightAs(s, fight.attack.swordOf(s) ?? fight.player, a);
        show(s, a, false);
      default:
        return false;
    }
    return true;
  }

  // alloc-cold: once per light and fight
  /// Lets the light [a] reach all that the lights of the scene reach. A group of
  /// the first season has its own lights.
  void _joinGroups(GameSession s, GameAgent a) {
    final all = <String, Object?>{};
    var type = '';
    for (final o in fight.player.scene.agents) {
      final name = o.nameLower;
      if (!name.contains('light_') || _above.any(name.contains)) continue;
      final v = s.propsOf(o).get(_groups);
      if (v?.value case final List groups) {
        type = v!.type;
        for (final g in groups) {
          all['$g'] = g;
        }
      }
    }
    if (type.isEmpty) return;
    s.runtime.agentTransientSet(a.name, entry: a.data)
      ..setLocal(_groups, type, [...all.values])
      ..setLocal(_baked, 'bool', true)
      ..setLocal(_lamp, 'bool', true)
      ..setLocal(_lights.first.on, 'bool', false);
  }

  /// The parts of the names of lights that light the sky or a page.
  static const _above = ['sky', 'moon', 'star', 'cloud', 'logo', 'ui_', 'lens'];

  // alloc-cold: once per blast
  /// Shows a blast with the values [k] at [x], [y], [z], whose smoke comes from
  /// the agent [at]. Of a [close] one some earth flies past the camera. It breaks
  /// the blocks around it.
  void start(
    GameSession s,
    BlastValues k,
    double x,
    double y,
    double z,
    GameAgent? at, {
    required bool close,
  }) {
    _now = k;
    fight.blocks.blast(s, x, y, z, k.breaks);
    _Light? light;
    for (final l in _shines) {
      if (light == null || l.since < 0 || l.since > light.since) light = l;
      if (l.since < 0) break;
    }
    if (light != null && light.agent.alive) {
      light
        ..since = 0
        ..agent.placeWorld(x, y + 1.1, z, 0, 0, 0, 1);
    }
    _burns = 0;
    _clear(s);
    if (at != null) _emittersOf(s, at);
    for (final a in _smoke) {
      final had = s.propsOf(a);
      final p = s.runtime.agentTransientSet(a.name, entry: a.data);
      final rate = had.get(_rate)?.value, lives = had.get(_lives)?.value;
      if (rate is! num || lives is! num) continue;
      // The puffs of the fire are gone soon. The others would stand there for
      // seconds.
      if (lives < 0.6) {
        p.setLocal(_rate, 'float', rate * k.burns);
        continue;
      }
      p
        ..setLocal(_livesLeast, 'float', k.clears * 0.7)
        ..setLocal(_lives, 'float', k.clears);
    }
    if (k.poofs.isNotEmpty) {
      for (final a in fight.player.scene.agents) {
        if (a.nameLower.startsWith(k.poofs)) _poofs.add(a);
      }
    }
    final past = close ? k.past : 0;
    var left = k.count + past;
    for (final p in _pieces) {
      if (left == 0) break;
      if (p.since >= 0 && p.since < p.stay * 0.6 || !p.agent.alive) continue;
      if (p.isShard) continue;
      left--;
      left < k.count ? _fly(s, p, k, x, y, z, left) : _pass(s, p, x, y, z);
    }
  }

  // alloc-cold: once per armour
  /// Lets the armour [k] break into pieces at [x], [y], [z].
  void shatter(GameSession s, ArmourValues k, double x, double y, double z) {
    _now ??= k.pieces;
    var i = 0;
    for (final p in _pieces) {
      if (!p.isShard || !p.agent.alive) continue;
      s.runtime.agentTransientSet(p.agent.name, entry: p.agent.data).setLocal(
        _colourOf,
        'Color',
        [...k.tint, 1.0],
      );
      _fly(s, p, k.pieces, x, y, z, i++, from: 1.1);
    }
  }

  // alloc-cold: some times per blast
  /// Lets the small piece [p] fly from the blast past the camera and to the
  /// ground behind it.
  void _pass(GameSession s, _Piece p, double x, double y, double z) {
    final d = _dice, w = p.way, c = fight.follow;
    final cx = c.x - x, cz = c.z - z;
    final way = math.max(0.5, rootOf(cx * cx + cz * cz));
    final side = d.between(0.25, 0.9) * (d.roll() < 0.5 ? -1 : 1);
    final gx = cx + cz / way * side, gz = cz - cx / way * side;
    // It is at the lens after this time, and lands somewhat later.
    final t = way / d.between(13, 18), high = c.y + d.between(-0.6, 0.35);
    final up = (high - y - 0.4) / t + _gravity * t / 2;
    final ends =
        (up + rootOf(math.max(0.0, up * up + 2 * _gravity * 0.4))) / _gravity;
    p
      ..since = 0
      ..stay = ends + 0.3
      ..size = d.between(0.05, 0.11)
      ..x = x
      ..z = z
      ..dx = gx * ends / t / _along[1]
      ..dz = gz * ends / t / _along[1]
      ..heading = libm.atan2(gx, gz);
    w
      ..[0] = 0
      ..[1] = y + 0.4
      ..[2] = 0
      ..[3] = up;
    for (var n = 1; n < 4; n++) {
      w
        ..[4 * n] = ends + 0.1 * (n - 1)
        ..[4 * n + 1] = y + p.size / 2
        ..[4 * n + 2] = 12
        ..[4 * n + 3] = 0;
    }
    show(s, p.agent, true);
    _scale(s, p.agent, p.size);
  }

  // alloc-cold: once per blast
  void _emittersOf(GameSession s, GameAgent a) {
    if (s.propsOf(a).get(_tint) != null) _smoke.add(a);
    for (final c in a.children) {
      _emittersOf(s, c);
    }
  }

  // alloc-cold: once per piece and blast
  /// Plans the way of [p], the piece [i] of a blast.
  void _fly(
    GameSession s,
    _Piece p,
    BlastValues k,
    double x,
    double y,
    double z,
    int i, {
    double from = 0.3,
  }) {
    final d = _dice, w = p.way, a = p.agent;
    final to = 2 * math.pi * (i + d.between(-0.4, 0.4)) / k.count;
    final far = d.between(k.out[0], k.out[1]);
    p
      ..since = 0
      ..stay = k.stay + d.between(0, 1)
      ..size = d.between(k.size[0], k.size[1])
      ..x = x + 0.3 * libm.sin(to)
      ..z = z + 0.3 * libm.cos(to)
      ..dx = far * libm.sin(to)
      ..dz = far * libm.cos(to)
      ..heading = to;
    final off = fight.ground.nearest(p.x + p.dx, y, p.z + p.dz, _at);
    final under = off.isFinite && (_at[1] - y).abs() < 1.5 ? _at[1] : y;
    final quarters = 3 + (d.roll() * 4).floor();
    w
      ..[0] = 0
      ..[1] = y + from
      ..[2] = 0
      ..[3] = d.between(k.up[0], k.up[1]);
    for (var n = 1; n < 4; n++) {
      final o = 4 * n, turn = (quarters * 90 - _left[n]) * math.pi / 180;
      final up = w[o - 1], high = w[o - 3];
      final height =
          under + p.size / 2 * (libm.cos(turn).abs() + libm.sin(turn).abs());
      final speed = rootOf(
        math.max(0.0, up * up + 2 * _gravity * (high - height)),
      );
      w
        ..[o] = w[o - 4] + (up + speed) / _gravity
        ..[o + 1] = height
        ..[o + 2] = turn
        ..[o + 3] = speed * _back[n];
    }
    show(s, a, true);
    _scale(s, a, p.size);
  }

  final _at = Float64List(7);

  /// The parts of the way over the ground at the start, at each touch and at the
  /// end, the degrees that a piece then still has to turn, and the parts of its
  /// speed that a bounce gives back.
  static const _along = [0.0, 0.84, 0.965, 1.0];
  static const _left = [0.0, 62.0, 18.0, 0.0], _back = [0.0, 0.28, 0.26, 0.0];

  /// The seconds in which a piece gets small before it is gone.
  static const _goes = 0.35;

  static void _scale(GameSession s, GameAgent a, double size) =>
      setFloat(s, a, _size, size);

  /// Goes on by [dt] seconds.
  void update(GameSession s, double dt) {
    final k = _now;
    if (k == null) return;
    var some = false;
    for (var i = 0; i < _shines.length; i++) {
      final l = _shines[i];
      if (l.since < 0) continue;
      some = true;
      _shine(s, l, k);
      l.since = l.since > k.flash + k.glow ? -1 : l.since + dt;
    }
    if (_burns >= 0) {
      some = true;
      _colour(s, k);
      _burns = _burns > _over ? -1 : _burns + dt;
    }
    for (var i = 0; i < _pieces.length; i++) {
      final p = _pieces[i];
      if (p.since < 0) continue;
      some = true;
      _move(s, p, dt);
    }
    if (!some) _now = null;
  }

  /// Gives the light [l] its strength and its colour.
  void _shine(GameSession s, _Light l, BlastValues k) {
    final a = l.agent, t = l.since;
    if (!a.alive) return;
    // alloc: the frames in which a blast shines
    final p = s.runtime.agentTransientSet(a.name, entry: a.data);
    final own = s.propsOf(a).has(_lights.last.strength)
        ? _lights.last
        : _lights.first;
    final on = t <= k.flash + k.glow;
    p.setLocal(own.on, 'bool', on);
    if (!on) return setFloat(s, a, own.strength, 0);
    final white = t < k.flash, left = 1 - (t - k.flash) / k.glow;
    final c = white ? k.white : k.fire;
    // alloc: the frames in which a blast shines
    p.setLocal(own.colour, 'Color', [c[0], c[1], c[2], 1.0]);
    setFloat(s, a, own.strength, white ? k.bright : k.warm * left * left);
    setFloat(s, a, own.reach, k.reach);
    if (identical(own, _lights.first)) setFloat(s, a, _whole, k.whole);
  }

  /// The seconds in which the smoke has the colour of the fire, those until it
  /// is soot and those for which the bodies go up in smoke.
  static const _fire = 0.2, _sooty = 0.4, _over = 2.6;

  /// Gives the smoke the colour of the fire, then that of soot, and lets it go.
  void _colour(GameSession s, BlastValues k) {
    if (_burns > _over) return _clear(s);
    final t = clampDouble((_burns - _fire) / (_sooty - _fire), 0, 1);
    final c = k.fire, d = k.soot;
    final red = _part(c[0], d[0], t), green = _part(c[1], d[1], t);
    final blue = _part(c[2], d[2], t);
    final left = (k.clears - _burns) / math.max<double>(0.01, k.clears - _fire);
    final dense = _burns < _fire
        ? 1.0
        : k.dense * rootOf(clampDouble(left, 0, 1));
    for (var i = 0; i < _smoke.length; i++) {
      final a = _smoke[i];
      if (!a.alive) continue;
      final own = s.runtime.agentTransientSet(a.name, entry: a.data);
      // alloc: the frames in which a blast burns
      own.setLocal(_tint, 'Color', [red, green, blue, 1.0]);
      setFloat(s, a, _alpha, dense);
    }
    if (_burns > 0) return;
    for (var i = 0; i < _poofs.length; i++) {
      final a = _poofs[i];
      if (!a.alive) continue;
      final own = s.runtime.agentTransientSet(a.name, entry: a.data);
      // alloc: once per blast
      own.setLocal(_tint, 'Color', [d[0], d[1], d[2], 1.0]);
      setFloat(s, a, _alpha, k.dense);
      setFloat(s, a, _livesLeast, 0.4);
      setFloat(s, a, _lives, 0.8);
    }
  }

  /// A part of the colour on the way from the fire [c] to the soot [d].
  static double _part(double c, double d, double t) =>
      1.6 * c + (d - 1.6 * c) * t;

  // alloc-cold: once per blast
  /// Gives the emitters back what is their own.
  void _clear(GameSession s) {
    for (final a in [..._smoke, ..._poofs]) {
      if (!a.alive) continue;
      final p = s.runtime.agentTransientSet(a.name, entry: a.data);
      for (final key in [_tint, _alpha, _rate, _lives, _livesLeast]) {
        p.remove(key);
      }
    }
    _smoke.clear();
    _poofs.clear();
  }

  /// Moves the piece [p], which turns forward on its way.
  void _move(GameSession s, _Piece p, double dt) {
    final a = p.agent, w = p.way, was = p.since;
    if (!a.alive) return;
    p.since += dt;
    if (p.since > p.stay) {
      final left = 1 - (p.since - p.stay) / _goes;
      if (left <= 0) {
        p.since = -1;
        return show(s, a, false);
      }
      _scale(s, a, p.size * left);
    }
    if (was > w[12]) return;
    var n = 0;
    while (n < 3 && p.since >= w[4 * n + 4]) {
      n++;
    }
    final o = 4 * n;
    var part = 0.0, height = w[o + 1], turn = w[o + 2], along = _along[n];
    if (n < 3) {
      final t = p.since - w[o];
      part = t / (w[o + 4] - w[o]);
      height += w[o + 3] * t - _gravity * t * t / 2;
      turn += (w[o + 6] - turn) * part;
      along += (_along[n + 1] - along) * part;
    }
    // Around the height by its way and then forward over its own side.
    final h = wrapAngle(p.heading) / 2, f = turn / 2;
    final sh = libm.sin(h),
        ch = libm.cos(h),
        sf = libm.sin(f),
        cf = libm.cos(f);
    a.placeWorld(
      p.x + p.dx * along,
      height,
      p.z + p.dz * along,
      ch * sf,
      sh * cf,
      -sh * sf,
      ch * cf,
    );
  }

  // alloc-cold: once per fight
  /// Takes the colours back. The scripts take their things away.
  void end(GameSession s) {
    _clear(s);
    _shines.clear();
    _pieces.clear();
    _burns = -1;
    _now = null;
  }

  void snapWrite(SnapWriter w) {
    _dice.snapWrite(w);
    w
      ..list(_shines, (l) {
        w
          ..ref(l.agent)
          ..f64(l.since);
      })
      ..list(_pieces, (p) {
        w
          ..ref(p.agent)
          ..boolean(p.isShard)
          ..doubles([p.since, p.size, p.x, p.z, p.dx, p.dz, p.heading, p.stay])
          ..doubles(p.way);
      })
      ..list(_smoke, w.ref)
      ..list(_poofs, w.ref)
      ..f64(_burns)
      ..str(_kindOf(_now));
  }

  /// The kind of enemies with the values [k], or an empty text.
  String _kindOf(BlastValues? k) {
    if (k == null) return '';
    final kinds = fight.values.foes;
    return kinds.keys.firstWhere(
      (n) => identical(kinds[n]!.bomb.blast, k),
      orElse: () => '',
    );
  }

  void snapRead(SnapReader r) {
    _dice.snapRead(r);
    r
      ..listInto(_shines, () => _Light(r.ref<GameAgent>())..since = r.f64())
      ..listInto(_pieces, () {
        final p = _Piece(r.ref<GameAgent>(), isShard: r.boolean());
        final d = r.doubles();
        p
          ..since = d[0]
          ..size = d[1]
          ..x = d[2]
          ..z = d[3]
          ..dx = d[4]
          ..dz = d[5]
          ..heading = d[6]
          ..stay = d[7]
          ..way.setAll(0, r.doubles());
        return p;
      })
      ..listInto(_smoke, r.ref<GameAgent>)
      ..listInto(_poofs, r.ref<GameAgent>);
    _burns = r.f64();
    _now = fight.values.foes[r.str()]?.bomb.blast;
  }
}

// A small machine that a friend builds in the fight: two dispensers on a wall with
// a lever. It shoots volleys of arrows over the heads into the crowd and falls
// apart.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show BodyCover;
import 'bridge.dart';
import 'friend.dart';
import 'friend_values.dart' show FriendAct;
import 'gait.dart' show rootOf, wrapAngle;
import 'lamp.dart';
import 'puff.dart';
import 'show.dart';
import 'show_values.dart';
import 'shown.dart' show lightAs;

/// How far the machine is.
enum MachinePhase { off, runs, builds, pulls, fires, stays, falls }

/// The kinds of the parts, in the order of their meshes in the values.
enum _Kind { base, wood, block, face, lever }

/// A part of the machine: its middle from the middle of the machine on the ground,
/// its turn forward and the step in which it comes.
typedef _Spot = ({_Kind kind, double x, double y, double over, int step});

const _quarter = math.pi / 2;

/// First the block on which the friend stands, then a wall of two times two
/// blocks, the two dispensers on top of it, over the heads of the crowd, and the
/// lever at the side of the nearer one.
const _spots = <_Spot>[
  (kind: _Kind.base, x: -1.5, y: 0.5, over: 0, step: 0),
  (kind: _Kind.base, x: -0.5, y: 0.5, over: 0, step: 1),
  (kind: _Kind.base, x: 0.5, y: 0.5, over: 0, step: 1),
  (kind: _Kind.wood, x: -0.5, y: 1.5, over: 0, step: 2),
  (kind: _Kind.wood, x: 0.5, y: 1.5, over: 0, step: 2),
  (kind: _Kind.block, x: -0.5, y: 2.5, over: 0, step: 3),
  (kind: _Kind.block, x: 0.5, y: 2.5, over: 0, step: 4),
  (kind: _Kind.face, x: -0.5, y: 2.5, over: 0, step: 3),
  (kind: _Kind.face, x: 0.5, y: 2.5, over: 0, step: 4),
  (kind: _Kind.lever, x: -1, y: 2.5, over: -_quarter, step: 5),
];

/// The machine of [friend].
final class Machine extends Show {
  Machine(Friend friend, this.values) : super(friend, values.times) {
    wait = values.times.from;
  }
  final MachineValues values;

  MachinePhase phase = MachinePhase.off;

  /// The seconds of the phase.
  double time = 0;

  /// The middle of the machine on the ground and the way of the arrows.
  double x = 0, y = 0, z = 0, yaw = 0;

  /// The side on which the friend stands, 1 or -1. It is the one nearer to the
  /// middle of the frame.
  double _side = 1;

  /// The steps of the building and the volleys so far.
  int _step = 0, _volley = 0;
  final _parts = <ShowPart>[];
  final _puffs = <Puff>[];
  Lamp? _lamp;

  static const _steps = 6, _lever = 9;

  /// The place of the friend beside it, from which the right hand gets to the
  /// lever, and the height of the holes of the dispensers.
  static const _standX = -1.55, _standZ = -0.39, _high = 2.5;

  @override
  bool get isOn => phase != MachinePhase.off;
  @override
  bool get holds => isOn && phase.index < MachinePhase.stays.index;
  @override
  bool get isBig => holds;
  @override
  bool get goes => phase == MachinePhase.runs;

  @override
  double get needs => 2.5 + values.time + values.volleys * values.apart;

  @override
  late final List<BodyCover> covers = [
    (clip: values.builds, legs: false),
    (clip: values.pulls, legs: false),
  ];

  @override
  List<(String, String, String)> get things => [
    for (final k in _spots)
      switch (k.kind) {
        _Kind.base => ('machine', values.base, ''),
        _Kind.wood => ('machine', values.wood, ''),
        _Kind.block => ('machine', values.block, values.stone),
        _Kind.face => ('machine', values.face, values.front),
        _Kind.lever => ('machine', values.lever, ''),
      },
    ('glow', '', ''),
    if (!values.smoke.isEmpty)
      for (var i = 0; i < 2; i++) ('puff', values.smoke.prop, ''),
  ];

  // alloc-cold: once per thing and fight
  @override
  bool take(GameSession s, String name, Agent a) {
    if (name == 'glow' && _lamp == null) {
      _lamp = Lamp(a)..joins(s, fight.player);
      return true;
    }
    if (name == 'puff' && _puffs.length < 2) {
      _puffs.add(Puff(a, values.smoke));
      return true;
    }
    if (name != 'machine' || _parts.length == _spots.length) return false;
    final p = ShowPart(a)..shown = true;
    lightAs(s, fight.player, a);
    p.shows(s, false);
    // The face of a dispenser is the upper side of a very flat block.
    if (_spots[_parts.length].kind == _Kind.face) p.axes(s, 1, _flat, 1);
    _parts.add(p);
    return true;
  }

  static const _flat = 0.02;

  void _to(MachinePhase next) {
    phase = next;
    time = 0;
  }

  @override
  bool begins(GameSession s) {
    if (_parts.length < _spots.length || !_find()) return false;
    _to(MachinePhase.runs);
    _step = _volley = 0;
    _world(_standX, _standZ * _side);
    goX = _wx;
    goZ = _wz;
    look = wrapAngle(yaw + _side * _quarter);
    friend.friends.leaves(friend);
    return true;
  }

  double _wx = 0, _wz = 0;

  /// Finds the place [lx] to the side of the machine, where the friend is on the
  /// side of the negative ones, and [lz] before it.
  void _world(double lx, double lz) {
    final sn = libm.sin(yaw), cs = libm.cos(yaw);
    final sx = lx * _side, sz = lz;
    _wx = x + sx * cs + sz * sn;
    _wz = z - sx * sn + sz * cs;
  }

  /// Finds the place before the player from which the most of the crowd are in the
  /// fan of the arrows, and nobody of ours.
  bool _find() {
    final f = fight, shows = friend.friends.shows, to = f.follow.yaw;
    var best = double.negativeInfinity;
    double bx = 0, bz = 0, byaw = 0, side = 1;
    for (final r in const [5.5, 6.5, 4.5, 7.5]) {
      for (final off in const [0.35, -0.35, 0.5, -0.5, 0.2, -0.2]) {
        _side = off > 0 ? 1 : -1;
        final px = f.x + libm.sin(to + off) * r;
        final pz = f.z + libm.cos(to + off) * r;
        if (!shows.stands(px, pz)) continue;
        if (!shows.seesWell(px, f.y + _high, pz, 5, 12)) continue;
        if (shows.toOurs(px, pz, friend) < 2.6) continue;
        for (var i = -3; i <= 3; i++) {
          x = px;
          z = pz;
          yaw = wrapAngle(to + off * 0.5 + i * 0.3);
          final hits = _before();
          if (hits < values.least || !_hasRoom()) continue;
          _world(_standX, _standZ * _side);
          final wx = _wx - friend.x, wz = _wz - friend.z;
          final way = rootOf(wx * wx + wz * wz);
          if (way > 10 || !shows.seesWell(_wx, f.y + 2, _wz, 4, 11)) continue;
          final worth = hits - way * 0.35 - i.abs() * 0.3;
          if (worth <= best) continue;
          best = worth;
          bx = px;
          bz = pz;
          byaw = yaw;
          side = _side;
        }
      }
    }
    x = bx;
    y = f.y;
    z = bz;
    yaw = byaw;
    _side = side;
    return best.isFinite;
  }

  /// The number of enemies in the fan before it, or -1 with one of ours there.
  int _before() {
    if (_isIn(fight.x, fight.z, 12)) return -1;
    for (final o in friend.friends.all) {
      if (identical(o, friend) || o.agent == null) continue;
      if (_isIn(o.x, o.z, 10)) return -1;
    }
    var n = 0;
    for (final o in fight.foes) {
      if (o.alive && _isIn(o.x, o.z, 11)) n++;
    }
    return n;
  }

  /// Whether the place is in the fan up to the distance [far].
  bool _isIn(double px, double pz, double far) {
    final dx = px - x, dz = pz - z;
    if (dx * dx + dz * dz > far * far) return false;
    return wrapAngle(libm.atan2(dx, dz) - yaw).abs() < values.fan + 0.2;
  }

  /// Whether the blocks, the friend and the arrows have room.
  bool _hasRoom() {
    final shows = friend.friends.shows;
    for (final (lx, lz) in const [
      (-1.7, 0.4), (1.0, 0.4), (-1.7, -0.4), (1.0, -0.4), (0.0, 1.6), //
    ]) {
      _world(lx, lz);
      if (!shows.stands(_wx, _wz)) return false;
    }
    _world(0, 5);
    final high = fight.y + _high;
    return fight.ground.flight(x, high, z, _wx, high - 0.4, _wz) > 0.9;
  }

  @override
  void update(GameSession s, double dt) {
    final k = values;
    time += dt;
    switch (phase) {
      case MachinePhase.runs:
        final dx = goX - friend.x, dz = goZ - friend.z;
        // The player has to see it.
        if (dx * dx + dz * dz < 0.35 * 0.35 &&
            friend.friends.shows.sees(x, y + _high, z)) {
          _to(MachinePhase.builds);
          friend
            ..acts(0, ends: k.time + 0.1)
            ..friends.say(s, friend, 'machine', now: true);
        } else if (time > 5) {
          // Somebody is in the way.
          _to(MachinePhase.off);
          wait = 3;
          count--;
        }
      case MachinePhase.builds:
        _build(s);
        // The first block comes under the feet.
        friend.lift = time < 0.16 ? time / 0.16 : 1;
        if (time < k.time + 0.15) return;
        _to(MachinePhase.pulls);
        friend.acts(1, from: 0.2);
      case MachinePhase.pulls:
        if (time < k.click - 0.2) return;
        _placeLever(down: true);
        fight.impact.says(k.clicks, 1);
        _world(0, 0.8);
        _lamp?.agent.placeWorld(_wx, y + _high, _wz, 0, 0, 0, 1);
        _to(MachinePhase.fires);
      case MachinePhase.fires:
        _shakes(s);
        if (time < 0.25 + _volley * k.apart) return;
        if (_volley == k.volleys) {
          // One of the two got too hot.
          _smokes(s, 0, 0.5, _high + 0.55);
          return _to(MachinePhase.stays);
        }
        _shoots(s);
        _volley++;
        if (_volley == 2) friend.friends.say(s, friend, 'works', now: true);
        if (_volley == k.volleys) friend.play(FriendAct.thanks);
      case MachinePhase.stays:
        final dies = 1 - time / k.stays, down = time / 0.3;
        _lamp?.shine(s, k.glow, dies > 0 ? k.bright * dies : 0.0, k.shines);
        // The friend jumps off.
        friend.lift = down < 1 ? 1 - down * down : 0;
        _trembles(k.stays - time);
        if (time < k.stays) return;
        fight.impact.says(k.breaks, 1);
        _smokes(s, 0, -0.5, 1.5);
        _smokes(s, 1, 0.5, 1.5);
        _to(MachinePhase.falls);
      case MachinePhase.falls:
        _fall(s);
        if (time < _falls) return;
        end(s);
        wait = times.every;
      case MachinePhase.off:
    }
    final there = isOn && phase != MachinePhase.runs;
    _world(-0.5, 0);
    fight.eyes.crowd.keeps(
      0,
      _wx,
      _wz,
      there && phase != MachinePhase.falls ? 1.7 : 0,
    );
  }

  /// The parts pop up one after another.
  void _build(GameSession s) {
    final apart = values.time / _steps;
    if (_step < _steps && time >= _step * apart) {
      fight.impact.says(values.places, 1);
      _step++;
    }
    for (var i = 0; i < _parts.length; i++) {
      final t = time - _spots[i].step * apart;
      if (t < 0 || t > 0.3) continue;
      final p = _parts[i]..shows(s, true);
      // Somewhat too large for a moment.
      final size = t < 0.12
          ? 0.3 + 0.85 * t / 0.12
          : t < 0.22
          ? 1.15 - 0.15 * (t - 0.12) / 0.1
          : 1.0;
      p.sizes(s, size);
      _put(i, 0, 0);
    }
  }

  /// Puts the part [i] to its place, [back] and [up] off it.
  void _put(int i, double back, double up) {
    if (i == _lever) {
      return _placeLever(down: phase.index > MachinePhase.pulls.index);
    }
    final k = _spots[i];
    _world(k.x, -back);
    _place(i, _wx, y + k.y + up, _wz, yaw, k.over);
  }

  /// Puts the middle of the block of the part [i] there. A face is at the front
  /// of its block.
  void _place(int i, double x, double y, double z, double yaw, double over) {
    final p = _parts[i];
    if (_spots[i].kind != _Kind.face) return p.place(x, y, z, yaw, over);
    final out = 0.5 * p.size, flat = out * libm.cos(over);
    p.place(
      x + flat * libm.sin(yaw),
      y - out * libm.sin(over),
      z + flat * libm.cos(yaw),
      yaw,
      over + _quarter,
    );
  }

  void _placeLever({required bool down}) {
    final k = _spots[_lever];
    _world(k.x, 0);
    final to = yaw + _side * _quarter;
    down
        ? _parts[_lever].place(_wx, y + k.y, _wz, to, -_quarter)
        : _parts[_lever].place(_wx, y + k.y, _wz, to + math.pi, _quarter);
  }

  /// The dispensers jump back at a volley, and the light is brighter.
  void _shakes(GameSession s) {
    final since = time - 0.25 - (_volley - 1) * values.apart;
    final hot = _volley == 0 || since > 0.25 ? 0.0 : 1 - since / 0.25;
    final k = values;
    _lamp?.shine(s, k.glow, k.bright * (1 + 1.5 * hot), k.shines);
    for (var i = 5; i < _lever; i++) {
      _put(i, 0.12 * hot, 0.03 * hot);
    }
  }

  /// The dispensers tremble before the machine falls apart in [left] seconds.
  void _trembles(double left) {
    if (left > 0.6 || left < 0) return;
    final far = 0.05 * (1 - left / 0.6);
    for (var i = 5; i < _lever; i++) {
      final way = libm.sin(left * 70 + i);
      _put(i, far * way, far * way.abs());
    }
  }

  // alloc-cold: some times in a show
  /// Lets the puff [i] burst at the side [lx] of the machine at the height [up].
  void _smokes(GameSession s, int i, double lx, double up) {
    if (i >= _puffs.length) return;
    _world(lx, 0);
    _puffs[i].bursts(s, _wx, y + up, _wz);
  }

  /// The distances at which the arrows come down to the height of a body.
  static const _ways = [5.5, 11.0, 8.0];

  // alloc-cold: some times in a show
  void _shoots(GameSession s) {
    final k = values, f = fight, arrows = f.hands.arrows;
    f.impact.says(k.volley, 1);
    final n = 2 * k.arrows;
    for (var i = 0; i < n; i++) {
      final hole = i.isEven ? -0.5 : 0.5;
      _world(hole, 0.7);
      // A hole shoots over the whole fan, the one between those of the other.
      final part = n < 2 ? 0.0 : 2 * i / (n - 1) - 1;
      final to = yaw + k.fan * part + 0.05 * (_volley - 1);
      final v = k.speed * (1 - 0.02 * (i % 3));
      arrows.shoot(
          _wx,
          y + _high,
          _wz,
          libm.sin(to) * v,
          arrows.risesTo(_ways[i % 3], 1.1 - _high, v),
          libm.cos(to) * v,
        )
        ?..by = friend
        ..harm = k.harm
        ..push = k.push
        ..hop = k.hop;
    }
  }

  static const _falls = 1.3;

  /// The parts fly apart and get small.
  void _fall(GameSession s) {
    final t = time, end = (t - 0.9) / 0.35;
    final size = end < 0 ? 1.0 : (end > 0.98 ? 0.02 : 1 - end);
    final flown = t < 0.75 ? t : 0.75, turned = t < 0.7 ? t : 0.7;
    for (var i = 0; i < _parts.length; i++) {
      final k = _spots[i];
      // A face goes with its block.
      final n = k.kind == _Kind.face ? i - 2 : i;
      final a = n * 2.4 + 0.4, out = 1.1 + 0.25 * (n % 3);
      _world(k.x + libm.sin(a) * out * flown, libm.cos(a) * out * flown);
      final low = 0.5 * size + 0.02;
      final high = k.y + (2.2 + 0.4 * (n % 2)) * t - 9 * t * t;
      final turn = k.over + (n.isEven ? 3.0 : -3.0) * turned;
      _parts[i].sizes(s, size);
      _place(
        i,
        _wx,
        y + (high > low ? high : low),
        _wz,
        yaw + a * t * 0.3,
        turn,
      );
    }
  }

  // alloc-cold: once per show and fight
  @override
  void end(GameSession s) {
    for (final p in _parts) {
      if (p.agent.alive) p.shows(s, false);
    }
    _lamp?.shine(s, values.glow, 0, values.shines);
    friend.lift = 0;
    fight.eyes.crowd.keeps(0, x, z, 0);
    _to(MachinePhase.off);
  }

  @override
  void snapWrite(SnapWriter w) {
    super.snapWrite(w);
    w
      ..uint(phase.index)
      ..doubles([time, x, y, z, yaw, _side])
      ..uint(_step)
      ..uint(_volley)
      ..list(_parts, (p) {
        w
          ..ref(p.agent)
          ..boolean(p.shown)
          ..doubles([p.size]);
      })
      ..list(_puffs, (p) => w.ref(p.agent))
      ..ref(_lamp?.agent);
  }

  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    phase = MachinePhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    x = d[1];
    y = d[2];
    z = d[3];
    yaw = d[4];
    _side = d[5];
    _step = r.uint();
    _volley = r.uint();
    r.listInto(
      _parts,
      () => ShowPart(r.ref<Agent>())
        ..shown = r.boolean()
        ..size = r.doubles()[0],
    );
    r.listInto(_puffs, () => Puff(r.ref<Agent>(), values.smoke));
    final lamp = r.ref<Agent?>();
    _lamp = lamp == null ? null : Lamp(lamp);
  }
}

// The room between the bodies of a fight. No body goes into another one, however
// it leans in its pose, and the enemies give way to the player.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent, Bone, Game;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'friend.dart';
import 'gait.dart' show rootOf, sizeOf;
import 'ground.dart';
import 'values.dart';
import 'vault.dart';

/// The values of the room between bodies.
final class BodiesValues {
  BodiesValues(ValueMap v)
    : apart = v.number('apart', 1.1),
      blow = v.number('blow', 1),
      among = v.number('among', 1),
      room = v.number('room', 0.03),
      most = v.number('most', 2.5),
      yields = v.number('yields', 9),
      walks = v.number('walks', 0.34) {
    v.check();
  }

  /// The least distance between the middles of two grown bodies, and that of one
  /// who strikes to the one whom it strikes.
  final double apart, blow;

  /// The least distance between the middles of two enemies.
  final double among;

  /// The room between the head or the trunk of one and that of another where their
  /// poses have them, and the most distance that a pose asks for.
  final double room, most;

  /// The most speed with which one goes out of another one.
  final double yields;

  /// The share of the speed that the player keeps against a body in the way.
  final double walks;
}

/// The boxes of the head, of the chest, of the waist and of the two lower arms of
/// a body in its pose, from its feet. The pose is that of the last frame, thus
/// each box goes on by its last way.
final class BodyShape {
  static const parts = 5;
  static const _names = ['head', 'spine4', 'spine1', 'elbow_L', 'elbow_R'];

  /// The boxes before the arms.
  static const trunk = 3;

  /// Half of the length of the legs.
  static const legs = 0.37;

  /// The middle of each box over its joint or, for an arm, ahead of it, and half
  /// of its lengths.
  static const _up = [0.215, 0.03, 0.05, 0.215, 0.215];
  static const _half = [
    [0.255, 0.26, 0.255],
    [0.27, 0.25, 0.14],
    [0.27, 0.2, 0.14],
    [0.11, 0.11, 0.215],
    [0.11, 0.11, 0.215],
  ];

  /// The middle of each box, and its three axes with half of its lengths.
  final middle = Float64List(3 * parts), axes = Float64List(9 * parts);

  /// The middles in the pose of the last frame, and the number of that frame.
  final _was = Float64List(3 * parts);
  int _read = -9;

  /// How far the body went out of others in this frame.
  double shifted = 0;

  /// The most that a box goes on in a frame.
  static const _step = 0.12;

  List<Bone>? _bones;

  /// Whether the body has these boxes at all.
  bool get isKnown => _read >= 0;

  // alloc-cold: once per body
  static List<Bone> _find(Agent a) => [for (final n in _names) ?a.bone(n)];

  /// The bones of the body of [a] that [read] needs, or none.
  List<Bone> bonesOf(Agent a) {
    final all = _bones ??= _find(a);
    return all.length == parts ? all : const [];
  }

  /// Reads the pose of the frame [n] out of the bones. The agent has the place
  /// [at], and the body stands at [x], [y], [z] and is [size] times as large as a
  /// grown one.
  void read(int n, Float64List at, double x, double y, double z, double size) {
    final bones = _bones!;
    if (bones.length != parts) return;
    final goesOn = _read == n - 1;
    shifted = 0;
    // The agent stands upright, thus only its turn counts.
    final sn = 2 * at[4] * at[6], cs = 1 - 2 * at[4] * at[4];
    for (var i = 0; i < parts; i++) {
      final m = bones[i];
      if (!m.isKnown) return;
      final up = _up[i], half = _half[i], o = 3 * i, c = i < trunk ? 4 : 8;
      final jx = (m[12] + m[c] * up) * size;
      final jz = (m[14] + m[c + 2] * up) * size;
      _goes(o, at[0] + jx * cs + jz * sn - x, goesOn);
      _goes(o + 1, at[1] + (m[13] + m[c + 1] * up) * size - y, goesOn);
      _goes(o + 2, at[2] - jx * sn + jz * cs - z, goesOn);
      for (var k = 0; k < 3; k++) {
        final h = half[k] * size, ax = m[4 * k], az = m[4 * k + 2];
        axes
          ..[9 * i + 3 * k] = (ax * cs + az * sn) * h
          ..[9 * i + 3 * k + 1] = m[4 * k + 1] * h
          ..[9 * i + 3 * k + 2] = (az * cs - ax * sn) * h;
      }
    }
    _read = n;
  }

  void _goes(int i, double now, bool goesOn) {
    final went = goesOn ? now - _was[i] : 0.0;
    _was[i] = now;
    middle[i] = now + (went > _step ? _step : (went < -_step ? -_step : went));
  }

  /// How far the box [i] goes to each side along [nx], [ny], [nz].
  double wide(int i, double nx, double ny, double nz) {
    final a = axes, o = 9 * i;
    return sizeOf(a[o] * nx + a[o + 1] * ny + a[o + 2] * nz) +
        sizeOf(a[o + 3] * nx + a[o + 4] * ny + a[o + 5] * nz) +
        sizeOf(a[o + 6] * nx + a[o + 7] * ny + a[o + 8] * nz);
  }

  void snapWrite(SnapWriter w) => w
    ..doubles(_was)
    ..int_(_read);

  void snapRead(SnapReader r) {
    _was.setAll(0, r.doubles());
    _read = r.int_();
  }
}

/// A body in the fight.
abstract interface class Solid {
  double get x;
  double get y;
  double get z;

  /// How large it is against a grown one.
  double get scale;
  BodyShape get shape;

  /// Goes by [dx], [dz] over [ground] as another one is there, and does not press
  /// on.
  void shifts(Ground ground, double dx, double dz);

  /// Shows it at its new place.
  void stands(Game game);

  /// The place that its agent has by now.
  Float64List get shown;
}

/// The room between the bodies of [fight].
final class Bodies {
  Bodies(this.fight);
  final Fight fight;
  BodiesValues get values => fight.values.bodies;

  /// The enemies near the player or a friend in this frame.
  final _near = KeptList<Foe>();
  final _moved = KeptList<Solid>();

  /// The number of the frame, by which a body knows its last pose.
  int _frame = 0;

  void snapWrite(SnapWriter w) => w.int_(_frame);
  void snapRead(SnapReader r) => _frame = r.int_();

  /// The distance from which on two are not near.
  static const _far = 2.8;

  /// The passes in a frame, as one who goes out of a body can come into the next.
  static const _passes = 3;

  /// The heights of the feet of two on the same floor differ by less.
  static const _level = 0.5;

  /// The least distance between the middles of [a] and [b]. Only the poses count
  /// for one in the air, for a dying one and for one on a block.
  double _least(Solid a, Solid b) {
    final k = values, size = (a.scale + b.scale) / 2;
    if (sizeOf(a.y - b.y) > _level) return 0;
    if (a is Friend && _flies(a) || b is Friend && _flies(b)) return 0;
    if (a is Foe && a.isLeaping || b is Foe && b.isLeaping) return 0;
    if (a is Foe && b is Foe) return a.alive && b.alive ? k.among * size : 0;
    final foe = a is Foe ? a : (b is Foe ? b : null);
    if (foe != null) {
      if (!foe.alive) return 0;
      if (foe.striking >= 0) return k.blow * size;
    }
    return k.apart * size;
  }

  /// The distance that the poses of [a] and [b] need along [nx], [nz] from [b] to
  /// [a], so that neither the head nor the trunk of one is in that of the other.
  /// With [arms] it is the one for the arms of [a], and with [legs] these get to
  /// the legs of [b] too.
  double _asks(
    Solid a,
    Solid b,
    double nx,
    double nz, {
    bool arms = false,
    bool legs = false,
  }) {
    final p = a.shape, q = b.shape, up = a.y - b.y, k = values;
    if (!p.isKnown || !q.isKnown) return 0;
    var out = 0.0;
    final from = arms ? BodyShape.trunk : 0;
    final to = arms ? BodyShape.parts : BodyShape.trunk;
    for (var i = from; i < to; i++) {
      for (var n = legs ? -1 : 0; n < BodyShape.trunk; n++) {
        // The legs stand under the waist and are as wide.
        final j = n < 0 ? BodyShape.trunk - 1 : n;
        final low = BodyShape.legs * b.scale;
        final dx = p.middle[3 * i] - q.middle[3 * j];
        final dy =
            p.middle[3 * i + 1] - (n < 0 ? low : q.middle[3 * j + 1]) + up;
        final dz = p.middle[3 * i + 2] - q.middle[3 * j + 2];
        final high = p.wide(i, 0, 1, 0) + (n < 0 ? low : q.wide(j, 0, 1, 0));
        if (sizeOf(dy) >= high) continue;
        final side = p.wide(i, nz, 0, -nx) + q.wide(j, nz, 0, -nx);
        if (sizeOf(dx * nz - dz * nx) >= side) continue;
        final room = p.wide(i, nx, 0, nz) + q.wide(j, nx, 0, nz) + k.room;
        final asks = room - (dx * nx + dz * nz);
        if (asks > out) out = asks;
      }
    }
    return out < k.most ? out : k.most;
  }

  /// Whether [f] is in the air over the others.
  static bool _flies(Friend f) {
    final v = f.stunt;
    return v is Vault && v.flies;
  }

  static bool _isThere(Friend f) => f.agent != null;

  /// The speed with which one goes back until its hands are free.
  static const _back = 2.5;

  /// The share of the player's speed with which one goes to the side.
  static const _slides = 0.8;

  // alloc-cold: a body that comes near for the first time
  void _notes(Solid o) => _moved.add(o);

  /// Moves [a] out of [b] by a part of the way in [dt]. Where the player walks
  /// into it, it also goes to the side. True when it had to.
  bool _parts(Solid a, Solid b, double dt, {required bool aside}) {
    // In the moment of a hit both stand still.
    if (a is Foe && a.held > 0) return false;
    var dx = a.x - b.x, dz = a.z - b.z, d = rootOf(dx * dx + dz * dz);
    if (d > _far || sizeOf(a.y - b.y) > 1.5) return false;
    if (d < 1e-3) {
      dx = 1e-3;
      dz = 0;
      d = 1e-3;
    }
    final nx = dx / d, nz = dz / d, k = values;
    final least = _least(a, b), asks = _asks(a, b, nx, nz);
    var gap = (least > asks ? least : asks) - d;
    // A hit throws a dying one, at about this speed in its first frame.
    final falls = a is Foe && !a.alive;
    var most = k.yields * dt * (falls ? 2 : 1);
    if (gap < 0.003) {
      // The hands touch the other one in a blow alone, and go back slowly. Those of
      // a crowd may touch each other.
      if (a is! Foe || b is Foe || !a.alive) return false;
      if (a.isInBlow || a.isLeaping) return false;
      gap = _asks(a, b, nx, nz, arms: true) - d;
      if (gap < 0.003) return false;
      most = _back * dt;
    }
    final left = most - a.shape.shifted, way = gap < left ? gap : left;
    if (way <= 0) return false;
    a.shape.shifted += way;
    var mx = nx * way, mz = nz * way;
    if (aside) {
      final f = fight, into = f.vx * nx + f.vz * nz;
      if (into > 0.5) {
        // To the side on which it is already.
        final left = f.vx * nz - f.vz * nx, by = left < 0 ? -into : into;
        mx -= nz * by * dt * _slides;
        mz += nx * by * dt * _slides;
      }
    }
    a.shifts(fight.ground, mx, mz);
    if (!_moved.contains(a)) _notes(a);
    return true;
  }

  /// The bones of all who are near, for one request.
  final _all = KeptList<Bone>();

  final _agents = KeptList<Agent>();

  void _takes(BodyShape shape, Agent a) {
    final bones = shape.bonesOf(a);
    for (var i = 0; i < bones.length; i++) {
      _all.add(bones[i]);
    }
    _agents.add(a);
  }

  /// Parts all bodies after their steps of [dt] seconds.
  void settle(double dt) {
    final f = fight, foes = f.foes, friends = f.friends.all;
    _near.clear();
    _moved.clear();
    _frame++;
    final game = f.game;
    _all.clear();
    _agents.clear();
    _takes(f.shape, f.player);
    for (var i = 0; i < friends.length; i++) {
      if (_isThere(friends[i])) _takes(friends[i].shape, friends[i].agent!);
    }
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i];
      if (!o.agent.exists || o.agent.isHidden || !_isNear(o)) continue;
      _takes(o.shape, o.agent);
      _near.add(o);
    }
    // An agent on another one gets a place that is rounded.
    game
      ..readAgents(_agents)
      ..readBones(_all);
    f.player.worldInto(f.shown);
    f.shape.read(_frame, f.shown, f.x, f.y, f.z, 1);
    for (var i = 0; i < friends.length; i++) {
      final p = friends[i];
      if (!_isThere(p)) continue;
      p.agent!.worldInto(p.shown);
      p.shape.read(_frame, p.shown, p.x, p.y, p.z, 1);
    }
    for (var i = 0; i < _near.length; i++) {
      final o = _near[i]..readsBack();
      o.shape.read(_frame, o.shown, o.x, o.y, o.z, o.scale);
    }
    for (var n = 0; n < _passes; n++) {
      if (!_pass(dt, first: n == 0)) break;
    }
    // One between two others or with a wall behind it cannot go. Then the friends
    // do, and at last the player.
    for (var i = 0; i < friends.length; i++) {
      if (_isThere(friends[i])) _goesOff(friends[i], dt);
    }
    _goesOff(f, dt);
    for (var i = 0; i < friends.length; i++) {
      if (_isThere(friends[i])) _gives(f, friends[i], dt);
    }
    for (var i = 0; i < _near.length; i++) {
      _reaches(_near[i]);
      _stops(_near[i]);
    }
    for (var i = 0; i < _moved.length; i++) {
      _moved[i].stands(game);
    }
  }

  /// Tells [o] from where it is at a body, so that it does not press on.
  void _stops(Foe o) {
    final f = fight, friends = f.friends.all;
    if (!o.alive) return;
    _stopsAt(o, f);
    for (var i = 0; i < friends.length; i++) {
      if (_isThere(friends[i])) _stopsAt(o, friends[i]);
    }
  }

  void _stopsAt(Foe o, Solid b) {
    final dx = o.x - b.x, dz = o.z - b.z, d = rootOf(dx * dx + dz * dz);
    if (d > _far || d < 1e-3 || sizeOf(o.y - b.y) > 1.5) return;
    final nx = dx / d, nz = dz / d, least = _least(o, b);
    var asks = _asks(o, b, nx, nz);
    if (!o.isInBlow) {
      final arms = _asks(o, b, nx, nz, arms: true);
      if (arms > asks) asks = arms;
    }
    if (d > (least > asks ? least : asks) + _touch) return;
    o
      ..stopX = nx
      ..stopZ = nz
      ..stopLeft = _stopsFor;
  }

  /// One that is this near to its least distance does not come nearer by itself.
  static const _touch = 0.05;

  /// The seconds for which it stays so, as the other one can swing its trunk.
  static const _stopsFor = 0.12;

  /// The height of a body over an enemy from which on its hands are at the legs,
  /// and the one from which on they do not get there at all.
  static const _onBlock = 0.5, _tooHigh = 1.5;

  /// Tells [o] in its blow how near its hands are.
  void _reaches(Foe o) {
    if (o.striking < 0) return;
    final t = o.target;
    if (t != null && t is! Friend) return;
    final Solid b = t is Friend ? t : fight;
    final dx = o.x - b.x, dz = o.z - b.z, d = rootOf(dx * dx + dz * dz);
    final high = b.y - o.y;
    if (high > _tooHigh) {
      o.handGap = double.infinity;
      return;
    }
    o.handGap = d < 1e-3
        ? 0
        : d -
              _asks(o, b, dx / d, dz / d, arms: true, legs: high > _onBlock) +
              values.room;
  }

  /// Moves [a] out of the enemies that could not go.
  void _goesOff(Solid a, double dt) {
    for (var i = 0; i < _near.length; i++) {
      final o = _near[i];
      if (o.alive && !o.feet.free) _gives(a, o, dt);
    }
  }

  /// Moves [a], the player or a friend, out of [b]. Nobody is pushed off a block
  /// by one below, nor away from a wall of blocks by one behind it.
  void _gives(Solid a, Solid b, double dt) {
    if (a.y - b.y > _level) return;
    if (fight.blocks.all.isNotEmpty &&
        (_isShut(a, b, 0.5) || _isShut(a, b, 1.3))) {
      return;
    }
    _parts(a, b, dt, aside: false);
  }

  /// Whether a block is between [a] and [b] at [high] over their feet.
  bool _isShut(Solid a, Solid b, double high) =>
      fight.blocks.between(a.x, a.y + high, a.z, b.x, b.y + high, b.z) != null;

  bool _pass(double dt, {required bool first}) {
    final f = fight, friends = f.friends.all;
    var any = _amongFoes(dt);
    for (var i = 0; i < friends.length; i++) {
      final p = friends[i];
      if (!_isThere(p)) continue;
      any |= _parts(p, f, dt, aside: first);
      for (var j = 0; j < i; j++) {
        if (!_isThere(friends[j])) continue;
        any |= _parts(p, friends[j], dt, aside: false);
      }
    }
    for (var i = 0; i < _near.length; i++) {
      final o = _near[i];
      for (var j = 0; j < friends.length; j++) {
        if (!_isThere(friends[j])) continue;
        any |= _parts(o, friends[j], dt, aside: false);
      }
      any |= _parts(o, f, dt, aside: first);
    }
    return any;
  }

  /// Moves the enemies out of each other. The one who is farther from the player
  /// goes, thus nobody is pushed into him.
  bool _amongFoes(double dt) {
    var any = false;
    for (var i = 1; i < _near.length; i++) {
      final o = _near[i];
      if (!_canMeet(o)) continue;
      for (var n = 0; n < i; n++) {
        final p = _near[n];
        if (!_canMeet(p)) continue;
        any |= o.fromPlayer >= p.fromPlayer
            ? _parts(o, p, dt, aside: false)
            : _parts(p, o, dt, aside: false);
      }
    }
    return any;
  }

  /// Whether [o] stands on its feet and goes around others.
  static bool _canMeet(Foe o) => o.alive && !o.isLeaping && !o.push.on;

  bool _isNear(Foe o) {
    final f = fight, friends = f.friends.all;
    if (_isBy(o, f.x, f.z)) return true;
    for (var i = 0; i < friends.length; i++) {
      if (_isThere(friends[i]) && _isBy(o, friends[i].x, friends[i].z)) {
        return true;
      }
    }
    return false;
  }

  static bool _isBy(Foe o, double x, double z) {
    final dx = o.x - x, dz = o.z - z;
    return dx * dx + dz * dz < _far * _far;
  }

  /// The step of the player of [x], [z] among the bodies in the way. They go
  /// aside, and the player keeps a part of the step of a free way, [wants].
  double stepX = 0, stepZ = 0;
  void slows(double x, double z, double wants) {
    stepX = x;
    stepZ = z;
    final f = fight, foes = f.foes, all = rootOf(x * x + z * z);
    if (all < 1e-5) return;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i];
      if (!o.alive || o.isLeaping || sizeOf(o.y - f.y) > _level) continue;
      final dx = o.x - f.x - stepX, dz = o.z - f.z - stepZ;
      final d = rootOf(dx * dx + dz * dz);
      if (d < 1e-3 || d > values.apart * (1 + o.scale) / 2) continue;
      final into = (stepX * dx + stepZ * dz) / d;
      if (into <= 0) continue;
      stepX -= dx / d * into * (1 - values.walks);
      stepZ -= dz / d * into * (1 - values.walks);
    }
    // The next step begins with the speed of this one, thus its part is that of
    // the free way and not of the step.
    final along = (stepX * x + stepZ * z) / all, k = values.walks;
    var least = (all > wants ? all : wants) * k;
    if (least > all) least = all;
    if (along >= least) return;
    stepX += x / all * (least - along);
    stepZ += z / all * (least - along);
  }
}

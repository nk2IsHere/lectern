// The arrows that fly, those of the enemies and those of the player.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'fight.dart';
import 'foe.dart';
import 'friend.dart';
import 'gait.dart' show rootOf;
import 'reach.dart';
import 'turn.dart';

/// One arrow. Its agent is far under the ground while it is not in use.
final class Arrow {
  Arrow(this.agent);
  final Agent agent;

  double x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;

  /// The seconds since the shot or since the landing, or -1 for one that is not
  /// in use.
  double age = -1;

  /// Whether it flies, and whether it still harms.
  bool flies = false, harms = false;

  /// Whether it is in the frame. Near the camera an arrow would be a beam.
  bool shows = true;

  /// The enemy that shot it, or null for the player.
  Foe? from;

  /// The friend of the player who shot it, or null.
  Friend? by;

  /// The harm of the player's arrow and the way of an enemy that it hits.
  double harm = 0, push = 0;

  /// The height to which it throws an enemy, or 0 for one that stays on the
  /// ground.
  double hop = 0;
}

/// The arrows of a fight.
final class Arrows {
  Arrows(this.fight);
  final Fight fight;
  final all = <Arrow>[];
  int _next = 0;
  final _line = Line(), _turn = Turn();

  /// The way of an arrow in one frame counts from this far before its tip.
  static const _long = 0.5;

  // alloc-cold: once per arrow and fight
  void take(Agent agent) {
    all.add(Arrow(agent));
    _park(all.last);
  }

  static void _park(Arrow a) {
    a
      ..age = -1
      ..flies = a.harms = false;
    if (a.agent.alive) a.agent.placeWorld(0, -500, 0, 0, 0, 0, 1);
  }

  /// Lets one fly from [x], [y], [z] with the speed [vx], [vy], [vz].
  Arrow? shoot(
    double x,
    double y,
    double z,
    double vx,
    double vy,
    double vz, {
    Foe? from,
  }) {
    if (all.isEmpty) return null;
    // The oldest one is taken when all are in use.
    final a = all[_next];
    _next = (_next + 1) % all.length;
    a
      ..x = x
      ..y = y
      ..z = z
      ..vx = vx
      ..vy = vy
      ..vz = vz
      ..age = 0
      ..flies = a.harms = true
      ..from = from
      ..by = null
      ..harm = a.push = a.hop = 0;
    _show(a);
    return a;
  }

  /// The speed upwards that brings an arrow of the speed [speed] over the ground
  /// to a place [flat] away and [up] above.
  double risesTo(double flat, double up, double speed) {
    final t = math.max(flat, 0.1) / speed;
    return up / t + fight.values.arrows.falls * t / 2;
  }

  void update(double dt) {
    final k = fight.values.arrows;
    for (var i = 0; i < all.length; i++) {
      final a = all[i];
      if (a.age < 0) continue;
      a.age += dt;
      if (!a.flies) {
        if (a.age > k.lies) {
          _park(a);
        } else if (a.shows != _clear(a)) {
          _show(a);
        }
        continue;
      }
      if (a.age > 6) {
        _park(a);
        continue;
      }
      _fly(a, dt);
    }
  }

  void _fly(Arrow a, double dt) {
    final g = fight.values.arrows.falls;
    final nx = a.x + a.vx * dt, nz = a.z + a.vz * dt;
    final ny = a.y + a.vy * dt - g * dt * dt / 2;
    a.vy -= g * dt;
    final wall = fight.ground.flight(a.x, a.y, a.z, nx, ny, nz);
    if (a.harms && _meets(a, nx, ny, nz, wall)) return;
    a
      ..x += (nx - a.x) * wall
      ..y += (ny - a.y) * wall
      ..z += (nz - a.z) * wall;
    if (wall < 1) {
      _land(a);
      return;
    }
    _show(a);
  }

  /// Sticks where it is. One that a shield threw back lies down.
  void _land(Arrow a) {
    if (!a.harms) a.vy = 0;
    if (a.harms) {
      final v = fight.values.arrows;
      final dx = a.x - fight.x, dz = a.z - fight.z;
      final near = 1 - rootOf(dx * dx + dz * dz) / 20;
      if (near > 0.1) fight.tells.sound(v.lands, near);
    }
    a
      ..flies = a.harms = false
      ..age = 0;
    _show(a);
  }

  /// Whether it meets a body on its way to [nx], [ny], [nz], of which the share
  /// [free] is free.
  bool _meets(Arrow a, double nx, double ny, double nz, double free) {
    final speed = rootOf(a.vx * a.vx + a.vy * a.vy + a.vz * a.vz);
    final back = speed < 1e-3 ? 0.0 : _long / speed;
    final wide = fight.values.arrows.wide;
    _line.set(
      a.x - a.vx * back,
      a.y - a.vy * back,
      a.z - a.vz * back,
      a.x + (nx - a.x) * free,
      a.y + (ny - a.y) * free,
      a.z + (nz - a.z) * free,
    );
    if (a.from case final foe?) {
      final f = fight;
      if (!_line.touches(f.x, f.y, f.z, Foe.playerBody + wide, 1.85)) {
        return false;
      }
      if (f.isSafe) return false;
      if (f.parry.stops(-a.vx, -a.vz)) {
        f.parry.meets(null, a.vx, a.vz);
        _sendBack(a, foe);
        return true;
      }
      if (f.hands.stops(-a.vx, -a.vz)) {
        f.hands.block(null, a.vx, a.vz);
        _bounce(a);
        return true;
      }
      _park(a);
      f.tells.reached(foe);
      return true;
    }
    Foe? first;
    var least = 2.0;
    for (var i = 0; i < fight.foes.length; i++) {
      final o = fight.foes[i], k = o.values;
      if (!o.alive || !_line.touches(o.x, o.y, o.z, k.body + wide, k.height)) {
        continue;
      }
      if (_line.share < least) {
        least = _line.share;
        first = o;
      }
    }
    if (first == null) return false;
    _hit(a, first);
    return true;
  }

  // alloc-cold: once per hit
  void _hit(Arrow a, Foe o) {
    final f = fight, flat = rootOf(a.vx * a.vx + a.vz * a.vz);
    final by = a.by;
    if (o.armour case final k? when k.isWhole) {
      if (by == null) f.attack.bounces(o, k.values);
      return _bounce(a);
    }
    _park(a);
    if (o.noHarm > 0) return;
    f.tells.sound(f.values.arrows.hits, by == null ? 1 : 0.6);
    if (by != null && flat > 0) {
      final dx = a.vx / flat, dz = a.vz / flat;
      return by.lands(o, dx, dz, push: a.push, harm: a.harm, hop: a.hop);
    }
    final stops = o.hit(
      flat > 0 ? a.vx / flat : 0,
      flat > 0 ? a.vz / flat : 0,
      a.push,
      f.values.sword,
      stops: a.harm >= f.values.bow.harm * 0.95,
      flies: false,
    );
    f.hits++;
    f.tells.hit((
      foe: o,
      harm: a.harm,
      swing: 0,
      weak: true,
      stops: stops,
      critical: false,
      arrow: true,
    ));
  }

  /// It flies back to its archer [foe] and hits as one of the player.
  void _sendBack(Arrow a, Foe foe) {
    final k = fight.values, speed = k.arrows.speed;
    final dx = foe.x - a.x, dz = foe.z - a.z;
    final flat = math.max(0.1, rootOf(dx * dx + dz * dz));
    a
      ..from = a.by = null
      ..age = 0
      ..harm = k.bow.harm
      ..push = k.bow.push
      ..vx = dx / flat * speed
      ..vz = dz / flat * speed
      ..vy = risesTo(flat, foe.y + 1.15 - a.y, speed);
    _show(a);
  }

  /// The shield throws it back. It harms nobody then.
  void _bounce(Arrow a) {
    final d = fight.eyes.dice;
    a
      ..harms = false
      ..from = null
      ..vx = -a.vx * 0.18 + d.between(-1.5, 1.5)
      ..vz = -a.vz * 0.18 + d.between(-1.5, 1.5)
      ..vy = d.between(2, 3.5);
    _show(a);
  }

  /// Whether the arrow is far enough from the camera.
  bool _clear(Arrow a) {
    final c = fight.follow, least = fight.values.arrows.clear;
    final dx = a.x - c.x, dy = a.y - c.y, dz = a.z - c.z;
    return dx * dx + dy * dy + dz * dz > least * least;
  }

  void _show(Arrow a) {
    a.shows = _clear(a);
    if (!a.shows) {
      a.agent.placeWorld(0, -500, 0, 0, 0, 0, 1);
      return;
    }
    final l = rootOf(a.vx * a.vx + a.vy * a.vy + a.vz * a.vz);
    if (l < 1e-3) {
      _turn.setFacing(0, 0, 1);
    } else if (a.flies && !a.harms) {
      // One that the shield threw back tumbles.
      _turn.setFacing(libm.sin(a.age * 9), libm.cos(a.age * 9) * 0.8, 0.6);
    } else {
      _turn.setFacing(a.vx / l, a.vy / l, a.vz / l);
    }
    final t = _turn;
    a.agent.placeWorld(a.x, a.y, a.z, t.x, t.y, t.z, t.w);
  }

  // alloc-cold: once per snapshot
  void snapWrite(SnapWriter w) => w
    ..uint(_next)
    ..list(all, (a) {
      w
        ..ref(a.agent)
        ..doubles([a.x, a.y, a.z, a.vx, a.vy, a.vz, a.age, a.harm, a.push])
        ..boolean(a.flies)
        ..boolean(a.harms)
        ..boolean(a.shows)
        ..int_(a.from == null ? -1 : fight.foes.indexOf(a.from!))
        ..int_(a.by == null ? -1 : fight.friends.all.indexOf(a.by!));
    });

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    _next = r.uint();
    r.listInto(all, () {
      final a = Arrow(r.ref<Agent>()), d = r.doubles();
      a
        ..x = d[0]
        ..y = d[1]
        ..z = d[2]
        ..vx = d[3]
        ..vy = d[4]
        ..vz = d[5]
        ..age = d[6]
        ..harm = d[7]
        ..push = d[8]
        ..flies = r.boolean()
        ..harms = r.boolean()
        ..shows = r.boolean();
      final from = r.int_(), by = r.int_();
      if (from >= 0) a.from = fight.foes[from];
      if (by >= 0) a.by = fight.friends.all[by];
      return a;
    });
  }
}

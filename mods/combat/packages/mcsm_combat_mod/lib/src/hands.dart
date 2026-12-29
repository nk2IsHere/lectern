// What the player holds beside the sword, the shield at the left arm and the bow.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'arms.dart';
import 'arrows.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart';
import 'reach.dart';
import 'turn.dart';
import 'values_hold.dart';

final _visible = symbolOfLua('Runtime: Visible');

/// The shield and the bow of a fight's player.
final class Hands {
  Hands(this.fight)
    : shield = ShieldArm(fight.values.shield),
      cross = SwordArm(fight.values.parry);
  final Fight fight;
  final ShieldArm shield;
  final SwordArm cross;
  late final arrows = Arrows(fight);
  ShieldValues get _s => fight.values.shield;
  BowValues get _b => fight.values.bow;

  /// The agents of the shield, of the bow at rest and drawn, and of the arrow on
  /// its string.
  GameAgent? _shield, _nock;
  final _bows = <GameAgent>[];

  bool get hasShield => _shield != null;
  bool get hasBow => _bows.isNotEmpty;

  /// Whether the player holds the bow in place of the sword.
  bool bowOut = false;

  /// How far the shield is up, 0 to 1, and the seconds until a tired player can
  /// raise it again.
  double raised = 0, _down = 0;

  /// The hits that the shield stopped so far, and the seconds since the last.
  int blocks = 0;
  double sinceBlock = 9;

  /// The seconds of the draw, or -1, and those until the next one.
  double drawn = -1, _again = 0;

  /// The buttons have to be let go before a draw after a change of the weapon.
  bool _waits = false;

  /// How far the player aims, 0 to 1, and the seconds for which the arms stay up
  /// after a shot.
  double aims = 0, _after = 0;

  /// How far the body bends down for a blow from above.
  double _bend = 0;

  /// The weight of the arm with the shield and that of the stand with the bow.
  double _holds = 0, _stands = 0;
  final _at = Float64List(7);
  final _line = Line();

  /// The turn of the bow in the hand.
  final _grip = Turn();

  /// The factor of the speed.
  double get steps => raised > 0 ? _s.steps : (drawn >= 0 ? _b.steps : 1);

  /// The share of the draw's power, 0 to 1.
  double get power => drawn < 0 ? 0 : _b.powerAt(drawn);

  // alloc-cold: once per fight
  void start(GameSession s) {
    final p = fight.player, sk = _skeleton(s);
    for (final a in [shield.arm, cross.arm]) {
      a.start(s.runtime.engine, sk, p.name, p.scene.name, s.animations);
    }
    _measure(sk);
  }

  SkeletonData? _skeleton(GameSession s) =>
      switch (fight.player.data.skeleton) {
        final n? => s.slice.skeleton(n),
        null => null,
      };

  // alloc-cold: once per restore
  void restored(GameSession s) {
    final sk = _skeleton(s);
    shield.arm.measure(sk, s.animations);
    cross.arm.measure(sk, s.animations);
    _measure(sk);
  }

  // alloc-cold: once per fight and restore
  void _measure(SkeletonData? sk) {
    for (final j in sk?.joints ?? const []) {
      if (j.name == _chestName || j.name == symbolOf(_chestName)) {
        _chestJoint = j.name;
      }
    }
  }

  /// The joint of the chest as the skeleton names it.
  String _chestJoint = '';
  static const _chestName = 'spine4';

  // alloc-cold: once per thing and fight
  /// Takes the agent of a thing that the scripts made.
  void take(GameSession s, String name, GameAgent a) {
    final g = shield.grip;
    switch (name) {
      case 'shield':
        _shield = a;
        g.rotate(0, 0, _s.grip);
        a.setLocal(g.vx, g.vy, g.vz, g.x, g.y, g.z, g.w);
      case 'bow':
        _bows.add(a);
        final q = _grip;
        a.setLocal(0, 0, 0, q.x, q.y, q.z, q.w);
      case 'nock':
        _nock = a;
      default:
        arrows.take(a);
    }
    show(s);
  }

  // alloc-cold: once per fight
  void end(GameSession s) {
    shield.arm.stop(0.15);
    cross.arm.stop(0.15);
    if (fight.attack.swordOf(s) case final w?) _show(s, w, true);
  }

  static void _show(GameSession s, GameAgent a, bool on) {
    if (!a.alive || a.hidden != on) return;
    s.setVisible(a, on);
    s.runtime
        .agentRuntimeSet(a.name, entry: a.data)
        .setLocal(_visible, 'bool', on);
  }

  /// Shows what the player holds now.
  void show(GameSession s) {
    if (hasBow) {
      if (fight.attack.swordOf(s) case final w?) _show(s, w, !bowOut);
    }
    if (_shield case final a?) _show(s, a, !bowOut);
    final step = drawn < 0 ? 0 : (drawn < 0.7 * _b.full ? 1 : 2);
    for (var i = 0; i < _bows.length; i++) {
      _show(s, _bows[i], bowOut && i == math.min(step, _bows.length - 1));
    }
    if (_nock case final a?) _show(s, a, bowOut && drawn >= 0);
  }

  /// Goes on by [dt] seconds with the keys of the player.
  void update(GameSession s, double dt) {
    final f = fight, c = f.controls;
    sinceBlock = math.min(9, sinceBlock + dt);
    _down = math.max(0, _down - dt);
    _again = math.max(0, _again - dt);
    _after = math.max(0, _after - dt);
    final to = c.swaps ? !bowOut : (c.slot == 0 ? bowOut : c.slot == 2);
    if (to != bowOut && hasBow && !f.attack.strikes) {
      bowOut = to;
      drawn = -1;
      _waits = true;
      _after = 0;
      show(s);
    }
    if (_shows) {
      _shows = false;
      show(s);
    }
    _raise(dt, c.guard);
    if (bowOut) _draw(s, dt, c.guard || c.attackHeld);
    final up = drawn >= 0 || _after > 0;
    aims += ((up ? 1 : 0) - aims) * easeShare(dt, up ? 0.08 : 0.14);
    if (aims < 1e-3) aims = 0;
    _stands += ((bowOut ? 1 : 0) - _stands) * easeShare(dt, 0.08);
    if (_stands < 1e-3) _stands = 0;
    final hold = hasShield && !bowOut ? 1.0 : 0.0;
    _holds += (hold - _holds) * easeShare(dt, 0.08);
    if (_holds < 1e-3) _holds = 0;
    f.body.stances[1].share = _stands;
    f.body.stances[2].share = aims;
    _bend += (f.attack.bends - _bend) * easeShare(dt, 0.05);
    if (_bend < 1e-3) _bend = 0;
    f.body.open = _s.open * raised;
    f.body.pitch = aims * clampDouble(f.follow.tilt, -0.7, 0.7) + _bend;
  }

  void _raise(double dt, bool held) {
    // It lowers for a swing and a dodge.
    final can =
        !bowOut && _down == 0 && !fight.attack.strikes && !fight.dodge.moves;
    fight.parry.update(dt, held: held, can: can);
    final up = held && hasShield && can;
    raised = up
        ? math.min(1, raised + dt / _s.raise)
        : math.max(0, raised - dt / _s.lower);
    if (raised > 0) fight.sprinting = false;
  }

  /// A dodge lets go of the string.
  void cancel() {
    if (drawn < 0) return;
    drawn = -1;
    _again = _b.again;
    _waits = true;
    _shows = true;
  }

  /// Whether the things in the hands have to change in the next frame.
  bool _shows = false;

  void _draw(GameSession s, double dt, bool held) {
    final f = fight;
    if (_waits) {
      if (!held) _waits = false;
      return;
    }
    if (drawn < 0) {
      if (!held || _again > 0 || f.stamina.tired) return;
      drawn = 0;
      f.tells.sound(_b.draws, 0.8);
      show(s);
      return;
    }
    final was = drawn;
    drawn += dt;
    f.sprinting = false;
    // Only the hold after the full draw costs.
    final over = math.min(dt, drawn - _b.full);
    if (over > 0) f.stamina.use(f.values.stamina.draw * over);
    if ((was < 0.7 * _b.full) != (drawn < 0.7 * _b.full)) show(s);
    if (held && !f.stamina.tired) return;
    if (drawn >= _b.least) _shoot();
    drawn = -1;
    _again = _b.again;
    show(s);
  }

  /// The place that the middle of the frame covers, into [_line] as its end.
  void _aim() {
    const far = 60.0;
    final f = fight, c = f.follow, flat = libm.cos(c.tilt);
    final dx = libm.sin(c.yaw) * flat, dy = -libm.sin(c.tilt);
    final dz = libm.cos(c.yaw) * flat;
    // From the depth of the player on, as nothing before it is meant.
    final from = c.away * 0.9;
    final x = c.x + dx * from, y = c.y + dy * from, z = c.z + dz * from;
    final tx = c.x + dx * far, ty = c.y + dy * far, tz = c.z + dz * far;
    var share = f.ground.flight(x, y, z, tx, ty, tz);
    _line.set(x, y, z, tx, ty, tz);
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i], k = o.values;
      if (!o.alive || !_line.touches(o.x, o.y, o.z, k.body, k.height)) continue;
      share = math.min(share, _line.share);
    }
    _line
      ..bx = x + (tx - x) * share
      ..by = y + (ty - y) * share
      ..bz = z + (tz - z) * share;
  }

  void _shoot() {
    final f = fight, k = _b, p = power;
    _bows.first.worldInto(_at, 0);
    _aim();
    final dx = _line.bx - _at[0], dy = _line.by - _at[1];
    final dz = _line.bz - _at[2];
    final way = math.max(0.5, math.sqrt(dx * dx + dy * dy + dz * dz));
    final speed = k.slow + (k.fast - k.slow) * p, t = way / speed;
    // It goes a little up for the fall. A weak shot falls short.
    final rise = f.values.arrows.falls * math.min(t, 0.8) / 2;
    final a = arrows.shoot(
      _at[0],
      _at[1],
      _at[2],
      dx / t,
      dy / t + rise,
      dz / t,
    );
    a
      ?..harm = k.harm * (k.part + (1 - k.part) * p)
      ..push = k.push * (0.4 + 0.6 * p);
    f.tells.sound(k.shoots, 0.5 + 0.5 * p);
    _after = 0.35;
    f.did.add('bow');
  }

  /// Gives the arms and the things in them their poses, after the body has its
  /// own and its place.
  void pose(GameSession s) {
    final f = fight, p = f.player;
    shield.arm.weight = _holds;
    final crosses = f.parry.share;
    cross.arm.weight = crosses;
    if (_holds > 0 || crosses > 0) {
      // The chest as the look sees it. It leans in its stand and in its steps.
      final m = s.runtime.world.jointLocal(p.name, _chestJoint, into: _joint);
      if (m != null) _turn.setMatrix(_joint.storage);
      _chest
        ..setYaw(f.body.yaw + f.body.turned - f.gait.trunk)
        ..setProduct(_chest, _turn);
      // In a roll the arm keeps to the chest, however that turns.
      final rolls = f.dodge.rolling;
      if (rolls > 0) _chest.setMix(_chest, _upright, rolls);
    }
    if (crosses > 0) {
      // alloc: in a parry with the sword only
      if (f.attack.swordOf(s) case final w?) cross.hold(w, _chest);
    }
    if (_holds > 0) {
      final t = raised;
      shield.hold(t * t * (3 - 2 * t), _chest, jolt: _jolt);
      final g = shield.grip..rotate(0, 0, _s.grip - _s.gives * _jolt);
      _shield?.placeLocal(g.vx, g.vy, g.vz, g.x, g.y, g.z, g.w);
    }
    if (bowOut && _bows.isNotEmpty) _turnBow();
  }

  final _joint = Matrix4.zero();
  final _upright = Turn();
  final _chest = Turn(), _hand = Turn(), _to = Turn(), _low = Turn();

  /// Turns the bow in the hand to the aim, or to its rest at the side.
  void _turnBow() {
    final f = fight, k = _b.rest, flat = libm.cos(f.follow.tilt);
    _bows.first.worldInto(_at, 0);
    _hand.set(_at[3], _at[4], _at[5], _at[6]);
    _turn.set(-_grip.x, -_grip.y, -_grip.z, _grip.w);
    // The rounding of each frame would else add up.
    _hand
      ..setProduct(_hand, _turn)
      ..normalize();
    final l = math.sqrt(k[0] * k[0] + k[1] * k[1] + k[2] * k[2]);
    _low.setFacing(k[0] / l, k[1] / l, k[2] / l);
    _to
      ..setFacing(0, -libm.sin(f.follow.tilt), flat)
      ..setProduct(_to, _tilt)
      ..setMix(_low, _to, aims);
    _turn.setYaw(f.gait.trunk);
    _to.setProduct(_turn, _to);
    _grip.setWithin(_hand, _to);
    for (var i = 0; i < _bows.length; i++) {
      _bows[i].placeLocal(0, 0, 0, _grip.x, _grip.y, _grip.z, _grip.w);
    }
    final n = _nock;
    if (n == null || drawn < 0) return;
    // The arrow goes back with the string.
    _to.rotate(0, 0, 0.3 - 0.27 * math.min(1, drawn / _b.full));
    n.placeWorld(
      _at[0] + _to.vx,
      _at[1] + _to.vy,
      _at[2] + _to.vz,
      _to.x,
      _to.y,
      _to.z,
      _to.w,
    );
  }

  final _turn = Turn();
  late final _tilt = Turn()
    ..set(0, 0, libm.sin(_b.tilt / 2), libm.cos(_b.tilt / 2));

  /// How far the shield is back from a blow, or ahead in a parry.
  double get _jolt {
    final p = fight.parry.sinceHit;
    if (p < 0.3) return -1.4 * libm.sin(math.pi * p / 0.3);
    return sinceBlock > 0.25 ? 0 : 1 - sinceBlock / 0.25;
  }

  /// Whether the shield stops a blow from the way [dx], [dz].
  bool stops(double dx, double dz) {
    if (raised < 0.99) return false;
    final from = wrapAngle(libm.atan2(dx, dz) - fight.gait.trunk);
    return from.abs() <= _s.angle;
  }

  /// The shield takes a blow that goes along [dx], [dz], of the enemy [by] or of
  /// an arrow.
  void block(Foe? by, double dx, double dz) {
    final f = fight, d = math.sqrt(dx * dx + dz * dz);
    final wx = d < 1e-3 ? 0.0 : dx / d, wz = d < 1e-3 ? 0.0 : dz / d;
    blocks++;
    sinceBlock = 0;
    f.impact.block(by, _s);
    f.did.add('guard');
    // One without stamina cannot hold it.
    if (f.stamina.tired) {
      _down = _s.down;
      raised = 0;
    }
    f.stamina.use(f.values.stamina.block);
    f.push.start(wx, wz, _s.back, 0.2, 0);
    by?.repel(-wx, -wz, math.max(_s.push, _s.room - by.away), _s.stop);
  }

  // alloc-cold: once per snapshot
  void snapWrite(SnapWriter w) {
    w
      ..ref(_shield)
      ..ref(_nock)
      ..list(_bows, w.ref)
      ..boolean(bowOut)
      ..boolean(_waits)
      ..boolean(_shows)
      ..int_(blocks)
      ..doubles([raised, _down, sinceBlock, drawn, _again])
      ..doubles([aims, _after, _holds, _stands, _bend])
      ..doubles([_grip.x, _grip.y, _grip.z, _grip.w]);
    shield.arm.snapWrite(w);
    cross.arm.snapWrite(w);
    arrows.snapWrite(w);
  }

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    _shield = r.ref<GameAgent?>();
    _nock = r.ref<GameAgent?>();
    r.listInto(_bows, r.ref<GameAgent>);
    bowOut = r.boolean();
    _waits = r.boolean();
    _shows = r.boolean();
    blocks = r.int_();
    final a = r.doubles(), b = r.doubles(), g = r.doubles();
    _grip.set(g[0], g[1], g[2], g[3]);
    raised = a[0];
    _down = a[1];
    sinceBlock = a[2];
    drawn = a[3];
    _again = a[4];
    aims = b[0];
    _after = b[1];
    _holds = b[2];
    _stands = b[3];
    _bend = b[4];
    shield.arm.snapRead(r);
    cross.arm.snapRead(r);
    arrows.snapRead(r);
  }
}

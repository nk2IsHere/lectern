// Who attacks and who only pretends. As in a film one or two enemies attack at
// the same time, and those are where the player looks.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show rootOf, sizeOf, wrapAngle;
import 'pretend.dart';
import 'siege.dart';
import 'target.dart';
import 'values_fight.dart';

/// Gives the turns of a fight and lets the others pretend.
final class Director {
  Director(this.fight);
  final Fight fight;

  /// The seconds since an enemy that the frame does not show got a turn.
  double _sinceHidden = 9;

  /// The seconds since an enemy began each act.
  final _sinceAct = Float64List(Act.values.length)
    ..fillRange(0, Act.values.length, 9);

  /// The seconds for which nobody begins a blow at the player.
  double _rest = 0;

  /// The seconds for which the shield is up, and those since the enemy that comes
  /// from behind it gave a sound.
  double _guards = 0, _sinceWarned = 9;
  Foe? _warned;

  /// The seconds of a raised shield in which nobody comes from behind it, and
  /// those from the sound of one who does to its turn.
  static const _behindFrom = 2.0, _warns = 0.7;

  /// The seconds within which the blow of one with a turn has to be possible. One
  /// who is farther away leaves the turn to the others, and it walks on.
  static const _comes = 2.0;

  /// How much farther away than for its attack one can be after them.
  static const _reach = 1.0;

  /// Whether [o] is near enough for a turn. An archer needs no way.
  bool _isNear(Foe o) => o.values.manner != Manner.press || o.comesIn <= _comes;

  /// Whether [o] had its time and did not get there.
  bool _isLate(Foe o) =>
      o.values.manner == Manner.press &&
      o.turnTime > _comes &&
      o.striking < 0 &&
      !o.begins &&
      o.away > o.values.begin + _reach;

  /// How far within the angle of the shield one has to be for a turn, as both go
  /// on until its blow lands.
  static const _margin = 0.35;

  /// Whether [o] gets no turn as the shield is up and does not cover its way. Such
  /// a blow cannot be stopped, thus it comes only when nobody is on the other
  /// side, and after a sound.
  bool _isBehindShield(Foe o) =>
      _guards > 0 &&
      !fight.hands.covers(o.x - fight.x, o.z - fight.z, margin: _margin);

  /// Goes on with the shield. Those behind it leave their turn.
  void _guard(double dt) {
    final f = fight, all = f.foes;
    _sinceWarned = math.min(9, _sinceWarned + dt);
    _guards = f.hands.raised > 0.5 ? _guards + dt : 0;
    if (_guards == 0) {
      _warned = null;
      return;
    }
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (o.target != null || identical(o, _warned) || !_isBehindShield(o)) {
        continue;
      }
      if (o.turn && o.striking < 0 && !o.begins) o.yields(f.eyes);
      // A blow that is about to land as the shield goes up lands.
      final lands = f.hands.covers(o.x - f.x, o.z - f.z) || o.landsIn < 0.15;
      if (o.striking >= 0 && !lands) o.breaksOff(f.eyes);
    }
  }

  /// Whether [o], behind the raised shield, may come now. It gives a sound first.
  bool _mayComeBehind(Foe o) {
    final all = fight.foes;
    if (_guards < _behindFrom) return false;
    for (var i = 0; i < all.length; i++) {
      final p = all[i];
      if (!p.alive || p.target != null || p.away > 4) continue;
      if (!_isBehindShield(p)) return false;
    }
    if (!identical(_warned, o)) {
      _warned = o;
      _sinceWarned = 0;
      fight.impact.says(o.values.pretend.voices, 1);
    }
    return _sinceWarned >= _warns;
  }

  /// The player opened an enemy by a parry or a dodge and has a moment for it.
  /// Those on their way to a blow leave their turn.
  void rests() {
    _rest = fight.setting.breath;
    final all = fight.foes;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.turn || o.striking >= 0 || o.begins || o.target != null) continue;
      if (!o.values.isFar) o.yields(fight.eyes);
    }
  }

  /// The distance within which an enemy in the view is before the player.
  static const before = 2.5;

  /// The angle between the middle of the frame and [o].
  double _off(Foe o) {
    final c = fight.follow;
    return sizeOf(wrapAngle(libm.atan2(o.x - c.x, o.z - c.z) - c.yaw));
  }

  /// Whether the frame shows [o].
  bool sees(Foe o) => _off(o) < fight.lens.side;

  /// Whether the player has [o] before the camera and near.
  bool isBefore(Foe o) =>
      o.target == null &&
      o.attacks &&
      o.away < before &&
      sees(o) &&
      !_isBehindShield(o);

  /// Goes on by [dt] seconds.
  void update(double dt) {
    _sinceHidden += dt;
    _rest = math.max(0.0, _rest - dt);
    for (var i = 0; i < _sinceAct.length; i++) {
      _sinceAct[i] += dt;
    }
    _bump();
    if (fight.stage.isOver) return;
    _guard(dt);
    // Nobody begins a blow at one who lies there.
    if (!fight.thrown.isSafe && _rest <= 0) {
      _give();
      _giveFar();
    }
    final beside = fight.enemies.targets;
    for (var i = 0; i < beside.length; i++) {
      if (beside[i].mayBeHit) _giveOf(beside[i]);
    }
    _pretend(dt);
  }

  /// Gives a free turn. One place is kept for those before the player, so nobody
  /// there is left out, and only one attacks from outside the frame.
  void _give() {
    final f = fight, k = f.setting, all = f.foes;
    // A leap has the frame for itself.
    if (f.eyes.lane.isTaken) return;
    final turns = k.turns + (f.enemies.rush > 0 ? 1 : 0);
    var taken = 0, others = 0, hidden = 0, leaps = false;
    Foe? coming;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive || !o.turn) continue;
      // Who breaks a block of the player is an attacker too.
      if (o.target is Breach) {
        taken++;
        others++;
      }
      if (o.target != null || o.values.alone) continue;
      if (_isLate(o)) {
        o.yields(f.eyes);
        continue;
      }
      taken++;
      if (o.leap != null) leaps = true;
      if (!sees(o)) hidden++;
      if (isBefore(o)) continue;
      others++;
      if (o.striking < 0 && !o.begins) coming = o;
    }
    Foe? next;
    var best = double.negativeInfinity;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive || o.turn || o.target != null) continue;
      if (o.values.alone) continue;
      final near = isBefore(o);
      if (near) o.hurry(k.attention);
      if (!o.ready || !o.mayBegin(f.eyes) || !_isNear(o)) continue;
      // Two leaps would need two free ways, and one comes from the view alone.
      if (o.leap != null && (leaps || !sees(o))) continue;
      if (!near) {
        if (o.row > 0 || others >= math.max(1, turns - 1)) continue;
        if (!sees(o) && (hidden > 0 || _sinceHidden < k.behind)) continue;
        if (taken > 0 && f.eyes.sinceAttack < k.gap) continue;
      }
      // Those whom the shield covers come first.
      final worth = _worth(o, near: near) - (_isBehindShield(o) ? 100 : 0);
      if (worth <= best) continue;
      best = worth;
      next = o;
    }
    if (next == null) return;
    if (_isBehindShield(next) && !_mayComeBehind(next)) return;
    if (taken >= turns) {
      // One that is still on its way leaves its turn to the one before the
      // player.
      if (coming == null || !isBefore(next)) return;
      coming.yields(f.eyes);
    }
    if (!sees(next)) _sinceHidden = 0;
    next.takeTurn(f.eyes);
  }

  /// Gives a turn to one of those whose turns are beside those of the crowd, such
  /// as the archers at its edge, one at a time.
  void _giveFar() {
    final all = fight.foes, v = fight.eyes;
    Foe? next;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive || !o.values.alone || o.target != null) continue;
      if (o.turn) return;
      if (!o.ready || !o.mayBegin(v) || !_isNear(o)) continue;
      if (!sees(o)) {
        if (o.leap != null || _sinceHidden < fight.setting.behind) continue;
      }
      final behind = _isBehindShield(o);
      final other = next != null && _isBehindShield(next);
      if (next == null || !behind && other || o.waited > next.waited) {
        if (behind && next != null && !other) continue;
        next = o;
      }
    }
    if (next == null) return;
    if (_isBehindShield(next) && !_mayComeBehind(next)) return;
    if (!sees(next)) _sinceHidden = 0;
    next.takeTurn(v);
  }

  /// Gives a turn to the nearest one of those who fight [t], one at a time.
  void _giveOf(Target t) {
    final all = fight.foes, v = t.view;
    Foe? next;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive || !identical(o.target, t)) continue;
      if (o.turn) return;
      if (o.row > 0 || !o.ready || !o.mayBegin(v)) continue;
      if (next == null || o.away < next.away) next = o;
    }
    if (next == null || v.sinceAttack < t.every) return;
    next.takeTurn(v);
  }

  /// How much the turn of [o] is worth. It goes to the one before the player, at
  /// which the player looks or that was just hit.
  double _worth(Foe o, {required bool near}) {
    final look = math.max(0.0, 1 - _off(o) / fight.lens.side);
    return (near ? 10.0 : 0.0) +
        3 * look +
        o.values.eager +
        (o.noHarm > 0 || o.sinceStop < 1.5 ? 2.0 : 0.0) +
        math.min<double>(2.0, o.waited * 0.5) -
        o.away * 0.2;
  }

  /// The most who break off a blow at the same time.
  static const _feints = 2;

  void _pretend(double dt) {
    final all = fight.foes, dice = fight.eyes.dice;
    var feints = 0;
    for (var i = 0; i < all.length; i++) {
      if (all[i].alive && all[i].pretence.act == Act.feint) feints++;
    }
    for (var i = 0; i < all.length; i++) {
      final o = all[i], p = o.pretence;
      if (!o.alive || !o.attacks || o.turn) continue;
      if (o.striking >= 0 || o.stagger > 0) continue;
      if (p.act != Act.none || p.wait > 0) continue;
      final shoots = o.values.manner == Manner.shoot;
      if (!shoots && (o.away > 6.5 || o.row > 1)) continue;
      final first = 1 + (dice.roll() * (Act.values.length - 1)).floor();
      for (var n = 0; n < Act.values.length - 1; n++) {
        final a = Act.values[1 + (first - 1 + n) % (Act.values.length - 1)];
        // Never two the same in the same moment.
        if (!p.may(a) || _sinceAct[a.index] < 0.35) continue;
        if (a == Act.feint && (feints >= _feints || o.row > 0 || !sees(o))) {
          continue;
        }
        if (shoots && (a == Act.aside || a == Act.lean)) continue;
        if (a == Act.feint) feints++;
        _sinceAct[a.index] = 0;
        p.starts(a, dice);
        break;
      }
    }
  }

  /// One who is thrown back runs into those behind, and they stumble.
  void _bump() {
    final all = fight.foes;
    for (var i = 0; i < all.length; i++) {
      final o = all[i], px = o.push.stepX, pz = o.push.stepZ;
      if (!o.push.on || px * px + pz * pz < 0.03 * 0.03) continue;
      final way = rootOf(px * px + pz * pz);
      for (var n = 0; n < all.length; n++) {
        final p = all[n];
        if (identical(p, o) || !p.alive || p.push.on) continue;
        final dx = p.x - o.x, dz = p.z - o.z, d = rootOf(dx * dx + dz * dz);
        if (d > 1 || d < 1e-3 || dx * px + dz * pz < 0.4 * d * way) continue;
        p.bumped(dx / d, dz / d);
      }
    }
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([_sinceHidden, _rest, _guards, _sinceWarned, ..._sinceAct])
    ..int_(_warned == null ? -1 : fight.foes.indexOf(_warned!));

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _sinceHidden = d[0];
    _rest = d[1];
    _guards = d[2];
    _sinceWarned = d[3];
    _sinceAct.setRange(0, _sinceAct.length, d, 4);
    final i = r.int_();
    _warned = i < 0 ? null : fight.foes[i];
  }
}

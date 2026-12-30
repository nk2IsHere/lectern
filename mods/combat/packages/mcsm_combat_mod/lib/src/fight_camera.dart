// The camera of a fight. It stands behind the player, takes the view that fits
// the enemies around and turns a little to the one that the player fights.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'clear_way.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show easeShare, rootOf, wrapAngle;
import 'lens.dart';
import 'pull.dart';
import 'values.dart';
import 'views.dart';

final _pans = symbolOfLua('Pan Cam - Enabled');

/// The camera of [fight] over the game's own one, [agent].
final class FightCamera {
  FightCamera(this.fight, this.agent)
    : values = fight.values.camera,
      follow = FollowCamera(fight.values.camera.followOf(fight.values.look)),
      lens = Lens(fight.values.camera.lens),
      plane = NearPlane(fight.values.camera.clip),
      way = ClearWay(fight.values.camera.clear, fight.values.camera.clearNear),
      pull = Pull(fight.values.camera.pull, fight.options.camera),
      views = Views(fight),
      shoulder = Shoulder(fight);
  final Fight fight;

  /// The camera of the fight, which the story shows and takes away.
  final Agent agent;
  final CameraValues values;
  final FollowCamera follow;
  final Lens lens;
  final NearPlane plane;
  final ClearWay way;
  final Pull pull;
  final Views views;
  final Shoulder shoulder;

  /// The share of the wider view of a sprint, and the seconds since the player
  /// looked around by hand.
  double _run = 0, _still = 0;

  /// How far the camera is back for a dodge.
  final _dodges = Eased(0);

  /// The agent that gets the place of the camera. The game's shake of a hit
  /// sets the camera itself back to its place on its carrier.
  Agent get carrier => switch (agent.liveParent) {
    final p? when p.alive && !identical(p, fight.player) => p,
    _ => agent,
  };

  /// The local places of the carrier and of the camera before the fight.
  final _was = Float64List(14);

  /// The enemies of the attack that the pull saw, and the one that has its turn.
  int _events = 0;
  Foe? _turn;

  // alloc-cold: once per fight
  void begin(GameSession s, double look) {
    _was
      ..setAll(0, carrier.localTransform)
      ..setAll(7, agent.localTransform);
    lens.begin(s, agent);
    way.begin(s, agent, fight.player);
    _pointer(s, false);
    final v = values.usual, f = fight;
    follow
      ..yaw = look
      ..cut(
        f.x,
        f.y,
        f.z,
        distance: v.distance,
        height: v.height,
        aside: v.aside,
        room: f.ground,
      );
    _show();
  }

  /// Some cameras of the game turn by up to three degrees after the pointer,
  /// which a fight does not have [LOCAL S1 ReticleCameraControl.lua].
  // alloc-cold: twice per fight
  void _pointer(GameSession s, bool on) {
    final own = s.runtime.agentTransientSet(agent.name, entry: agent.data);
    if (on) {
      own.remove(_pans);
    } else {
      own.setLocal(_pans, 'bool', false);
    }
  }

  // alloc-cold: once per fight
  void end(GameSession s) {
    if (!agent.alive) return;
    _pointer(s, true);
    lens.end(s, agent);
    plane.end(s, agent);
    way.end(s, agent);
    final v = _was;
    agent.setLocal(v[7], v[8], v[9], v[10], v[11], v[12], v[13]);
    carrier.setLocal(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
  }

  /// Turns with the player's look, and by the pull after it.
  void turn(double dt) {
    final c = fight.controls;
    final looks = c.lookRight != 0 || c.lookDown != 0;
    if (looks) pull.yields();
    _still = looks ? 0 : math.min(9, _still + dt);
    follow.turn(-c.lookRight, c.lookDown);
    _behind(dt);
    if (pull.strength == 0 || fight.hands.aims > 0) return;
    _lead();
    final by = pull.update(dt);
    if (by != 0) follow.turn(by, 0);
  }

  /// Goes slowly behind a player who walks somewhere with the stick alone while
  /// no enemy is near. One with a mouse never sees it.
  void _behind(double dt) {
    final k = values, f = fight;
    if (!f.controls.byPad || _still < k.behindAfter) return;
    final speed = rootOf(f.vx * f.vx + f.vz * f.vz);
    if (speed < 1) return;
    for (var i = 0; i < f.foes.length; i++) {
      if (f.foes[i].alive && f.foes[i].fromPlayer < k.behindFrom) return;
    }
    final off = wrapAngle(libm.atan2(f.vx, f.vz) - follow.yaw);
    // It begins softly, and a way straight to the camera turns nothing.
    final part =
        math.min(1.0, _still - k.behindAfter) * math.min<double>(1, speed / 4);
    follow.turn(k.behindSpeed * libm.sin(off) * part * dt, 0);
  }

  /// The enemy that the player fights now, or null.
  Foe? get _goal {
    final a = fight.attack;
    final o = a.busyWith ?? (a.sinceHit < pull.values.holds ? a.lastHit : null);
    return o != null && o.alive ? o : null;
  }

  /// The enemy that the player has to see now, or null: the one that strikes or is
  /// about to, else the one that the player fights.
  Foe? watched;

  Foe? get _attacker {
    Foe? out;
    for (var i = 0; i < fight.foes.length; i++) {
      final o = fight.foes[i];
      if (!o.alive || !o.turn && o.striking < 0 || o.target != null) continue;
      if (o.away < 7 && (out == null || o.away < out.away)) out = o;
    }
    return out ?? _goal;
  }

  /// Gives the pull its goal: the enemy of a swing or a hit as it happens, else
  /// one that gets its turn to attack.
  void _lead() {
    final a = fight.attack, wakes = pull.wakes;
    final fresh = a.events != _events;
    _events = a.events;
    if (_goal case final o?) {
      if (fresh || wakes) _pullTo(o, 1);
      return;
    }
    Foe? turn;
    for (var i = 0; i < fight.foes.length; i++) {
      final f = fight.foes[i];
      if (f.alive && f.turn && f.target == null && f.away < 8) turn = f;
    }
    if (turn != null && (!identical(turn, _turn) || wakes)) {
      _pullTo(turn, pull.values.waits);
    }
    _turn = turn;
  }

  void _pullTo(Foe to, double part) {
    final way = libm.atan2(to.x - follow.x, to.z - follow.z);
    // One outside of the frame is for the player to find.
    final off = wrapAngle(way - follow.yaw);
    if (part < 1 && off.abs() > lens.side) return;
    pull.to(off, pad: fight.controls.byPad, part: part);
  }

  /// Goes on by [dt] seconds after the player's step.
  void update(GameSession s, double dt) {
    final f = fight;
    views.update(dt);
    final v = views.now;
    shoulder.update(dt, v, _goal);
    final k = values, d = f.dodge, on = d.moves;
    _dodges.to(on ? 1 : 0, on ? k.dodgeIn : k.dodgeOut, dt);
    final leap = _dodges.value < 1e-3 ? 0.0 : clampDouble(_dodges.value, 0, 1);
    final toIt = leap * math.max<double>(0.0, -d.ahead);
    // The one that attacks has to be seen.
    final by = watched = _attacker;
    by == null ? follow.rest() : follow.watch(by.x, by.y + 1.2, by.z);
    // The camera goes up with a jump in part.
    final over = f.feet.height * 0.55;
    follow.dips = views.dips;
    follow.update(
      dt,
      f.x,
      f.y - over,
      f.z,
      views.distance,
      views.height,
      views.aside * shoulder.side,
      f.ground,
      over: over,
      // An aim has no weight. The camera comes after a leap to the side later, so
      // that one sees it, and sooner after one back, which goes to it.
      after:
          k.follow * (1 - math.max<double>(f.hands.aims, 0.7 * toIt)) +
          k.later * leap * d.aside,
      back: k.dodgeBack * leap,
      // The bow is at the right side.
      keeps: f.hands.aims > 0,
    );
    _run += ((f.sprinting ? 1 : 0) - _run) * easeShare(dt, 0.25);
    if (_run < 1e-3) _run = 0;
    final closer = f.values.bow.closer * f.hands.power - k.run * _run;
    lens.update(s, agent, dt, closer);
    plane.update(s, agent, dt, _nearest);
    _show();
  }

  /// The metres from the camera along its view to the nearest one who has to be
  /// whole: the player or an enemy that strikes.
  double get _nearest {
    final f = fight, c = follow;
    final sn = libm.sin(c.yaw), cs = libm.cos(c.yaw);
    final st = libm.sin(c.tilt), ct = libm.cos(c.tilt);
    var out = 0.0;
    // The player is the first one.
    for (var i = -1; i < f.foes.length; i++) {
      var x = f.x, y = f.feet.shown, z = f.z;
      if (i >= 0) {
        final o = f.foes[i];
        if (!o.alive || o.striking < 0 || o.target != null) continue;
        x = o.x;
        y = o.y;
        z = o.z;
      }
      final flat = ((x - c.x) * sn + (z - c.z) * cs) * ct;
      // The head or the feet, whichever is nearer.
      final d = flat - math.max<double>((y + 1.7 - c.y) * st, (y - c.y) * st);
      // One at the side of the lens is not in the frame.
      if (i < 0 || d > 0.6 && d < out) out = d;
    }
    return out;
  }

  /// The way from the player to the place that the middle of the frame shows
  /// some metres in front.
  double get aim {
    const reach = 8.0;
    final s = libm.sin(follow.yaw), c = libm.cos(follow.yaw);
    final ax = follow.x + s * (follow.away + reach) - fight.x;
    final az = follow.z + c * (follow.away + reach) - fight.z;
    return libm.atan2(ax, az);
  }

  /// A shake of this frame, the turn to the left, the turn down and the way up. It
  /// comes on top of the place of the camera and moves nothing else. Who shakes the
  /// camera sets it in each frame before [update], and it is gone after that.
  double shakeTurn = 0, shakeTilt = 0, shakeUp = 0;

  /// Puts the camera of the game where the follow camera is.
  void _show() {
    final f = follow;
    final p = (f.tilt + shakeTilt) / 2, w = (f.yaw + shakeTurn) / 2;
    final sp = libm.sin(p), cp = libm.cos(p);
    final sy = libm.sin(w), cy = libm.cos(w);
    // A shake would else leave its last place on the camera.
    agent.putLocal(0, 0, 0, 0, 0, 0, 1);
    final hit = fight.impact, on = hit.push, flat = on * libm.cos(f.tilt);
    var ax = hit.awayX, az = hit.awayZ;
    if (ax != 0 || az != 0) {
      // A blast does not push the camera into a wall.
      final k = fight.ground.flight(f.x, f.y, f.z, f.x + ax, f.y, f.z + az);
      ax *= k;
      az *= k;
    }
    carrier.placeWorld(
      f.x + libm.sin(f.yaw) * flat + ax,
      f.y - libm.sin(f.tilt) * on + shakeUp,
      f.z + libm.cos(f.yaw) * flat + az,
      sp * cy,
      cp * sy,
      -sp * sy,
      cp * cy,
    );
    shakeTurn = shakeTilt = shakeUp = 0;
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles(_was)
      ..doubles([_run, _still])
      ..int_(_events)
      ..int_(_turn == null ? -1 : fight.foes.indexOf(_turn!));
    follow.snapWrite(w);
    lens.snapWrite(w);
    plane.snapWrite(w);
    way.snapWrite(w);
    _dodges.snapWrite(w);
    pull.snapWrite(w);
    views.snapWrite(w);
    shoulder.snapWrite(w);
  }

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    _was.setAll(0, r.doubles());
    final d = r.doubles();
    _run = d[0];
    _still = d[1];
    _events = r.int_();
    final turn = r.int_();
    _turn = turn < 0 ? null : fight.foes[turn];
    follow.snapRead(r);
    lens.snapRead(r);
    plane.snapRead(r);
    way.snapRead(r);
    _dodges.snapRead(r);
    pull.snapRead(r);
    views.snapRead(r);
    shoulder.snapRead(r);
  }
}

// The camera of a fight. It stands behind the player, takes the view that fits
// the enemies around and turns a little to the one that the player fights.
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show wrapAngle;
import 'lens.dart';
import 'pull.dart';
import 'values.dart';

/// The camera of [fight] over the game's own one, [agent].
final class FightCamera {
  FightCamera(this.fight, this.agent)
    : values = fight.values.camera,
      follow = FollowCamera(fight.values.camera.followOf(fight.values.look)),
      lens = Lens(fight.values.camera.lens),
      pull = Pull(fight.values.camera.pull, fight.options.camera);
  final Fight fight;

  /// The camera of the fight, which the story shows and takes away.
  final GameAgent agent;
  final CameraValues values;
  final FollowCamera follow;
  final Lens lens;
  final Pull pull;

  /// The agent that gets the place of the camera. The game's shake of a hit
  /// sets the camera itself back to its place on its carrier.
  GameAgent get carrier => switch (agent.parent) {
    final p? when p.alive && !identical(p, fight.player) => p,
    _ => agent,
  };

  /// The local places of the carrier and of the camera before the fight.
  final _was = Float64List(14);

  /// Whether an enemy is near enough for the close view.
  bool _near = false;

  /// The enemies of the attack that the pull saw, and the one that has its turn.
  int _events = 0;
  Foe? _turn;

  // alloc-cold: once per fight
  void begin(GameSession s, double look) {
    _was
      ..setAll(0, carrier.localTransform)
      ..setAll(7, agent.localTransform);
    lens.begin(s, agent);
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

  // alloc-cold: once per fight
  void end(GameSession s) {
    if (!agent.alive) return;
    lens.end(s, agent);
    final v = _was;
    agent.setLocal(v[7], v[8], v[9], v[10], v[11], v[12], v[13]);
    carrier.setLocal(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
  }

  /// Turns with the player's look, and by the pull after it.
  void turn(double dt) {
    final c = fight.controls;
    if (c.lookRight != 0 || c.lookDown != 0) pull.yields();
    follow.turn(-c.lookRight, c.lookDown);
    if (pull.strength == 0 || fight.hands.aims > 0) return;
    _goal();
    final by = pull.update(dt);
    if (by != 0) follow.turn(by, 0);
  }

  /// Gives the pull its goal: the enemy of a swing or a hit as it happens, else
  /// one that gets its turn to attack.
  void _goal() {
    final a = fight.attack, wakes = pull.wakes;
    final fresh = a.events != _events;
    _events = a.events;
    final to =
        a.busyWith ?? (a.sinceHit < pull.values.holds ? a.lastHit : null);
    if (to != null && to.alive) {
      if (fresh || wakes) _pullTo(to, 1);
      return;
    }
    Foe? turn;
    for (var i = 0; i < fight.foes.length; i++) {
      final f = fight.foes[i];
      if (f.alive && f.turn && f.away < 8) turn = f;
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
    final f = fight, v = _choose();
    // The camera goes up with a jump in part.
    final over = f.feet.height * 0.55;
    follow.update(
      dt,
      f.x,
      f.y - over,
      f.z,
      v.distance,
      v.height,
      v.aside,
      f.ground,
      over: over,
    );
    lens.update(s, agent, dt, f.values.bow.closer * f.hands.power);
    _show();
  }

  /// The view for the enemies around the player.
  ViewValues _choose() {
    final k = values, foes = fight.foes;
    if (fight.hands.aims > 0.4) return k.bow;
    var close = false, around = 0;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      if (f.away < (_near ? k.closeAt + 0.8 : k.closeAt)) close = true;
      if (f.away < k.groupIn) around++;
    }
    _near = close;
    if (around >= 5) return k.crowd;
    if (around >= 3) return k.group;
    return close ? k.close : k.usual;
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

  /// Puts the camera of the game where the follow camera is.
  void _show() {
    final f = follow, p = f.tilt / 2, w = f.yaw / 2;
    final sp = libm.sin(p), cp = libm.cos(p);
    final sy = libm.sin(w), cy = libm.cos(w);
    // A shake would else leave its last place on the camera.
    agent.placeLocal(0, 0, 0, 0, 0, 0, 1);
    final on = fight.impact.push, flat = on * libm.cos(f.tilt);
    carrier.placeWorld(
      f.x + libm.sin(f.yaw) * flat,
      f.y - libm.sin(f.tilt) * on,
      f.z + libm.cos(f.yaw) * flat,
      sp * cy,
      cp * sy,
      -sp * sy,
      cp * cy,
    );
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles(_was)
      ..boolean(_near)
      ..int_(_events)
      ..int_(_turn == null ? -1 : fight.foes.indexOf(_turn!));
    follow.snapWrite(w);
    lens.snapWrite(w);
    pull.snapWrite(w);
  }

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    _was.setAll(0, r.doubles());
    _near = r.boolean();
    _events = r.int_();
    final turn = r.int_();
    _turn = turn < 0 ? null : fight.foes[turn];
    follow.snapRead(r);
    lens.snapRead(r);
    pull.snapRead(r);
  }
}

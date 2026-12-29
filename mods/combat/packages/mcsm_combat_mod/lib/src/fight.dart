// A fight that runs. It moves the player by the input, turns the camera and
// gives both their place in each frame.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart';
import 'controls.dart';
import 'gait.dart';
import 'values.dart';

final _movement = symbolOfLua('Combat Character - Movement Enabled');

/// The fight of [player] at a place with [values].
final class Fight {
  Fight(this.values, this.player, this.view)
    : gait = Gait(values.steps),
      follow = FollowCamera(values.camera.followOf(values.look)) {
    body = BodyLayers(gait);
  }

  final FightValues values;
  final GameAgent player;

  /// The camera of the fight, which the story shows and takes away.
  final GameAgent view;

  final Gait gait;
  final FollowCamera follow;
  late final BodyLayers body;
  final controls = FightControls();

  /// The place of the player and the speed over the ground.
  double x = 0, y = 0, z = 0, vx = 0, vz = 0;

  /// Whether the player runs, until the way forward ends.
  bool sprinting = false;

  /// The time since the last press of the way forward, whose second press runs.
  double _sinceForward = 9;
  bool _forward = false;

  WalkBoxes? _boxes;
  CameraRoom _room = const OpenRoom();
  final _at = Float64List(7);

  /// The local place of the camera before the fight.
  final _viewWas = Float64List(7);

  // alloc-cold: once per fight
  /// Takes the player and the camera over, looking along [look] in radians.
  void begin(GameSession s, double look) {
    player.worldInto(_at, 0);
    x = _at[0];
    y = _at[1];
    z = _at[2];
    _viewWas.setAll(0, view.localTransform);
    _place(s);
    gait.stand(look);
    final missing = body.start(
      s.runtime.engine,
      player.name,
      player.scene.name,
    );
    for (final m in missing) {
      s.log('Free Combat: the game has no clip $m');
    }
    follow.yaw = look;
    final v = values.camera.usual;
    follow.cut(
      x,
      y,
      z,
      distance: v.distance,
      height: v.height,
      aside: v.aside,
      room: _room,
    );
    _show();
  }

  // alloc-cold: once per fight and restore
  void _place(GameSession s) {
    _boxes = s.walkBoxesOf(player);
    if (_boxes case final b?) _room = WalkRoom(b, margin: values.camera.wall);
  }

  // alloc-cold: once per fight
  /// Gives the player and the camera back to the game.
  void end(GameSession s) {
    body.stop(0.15);
    controls.travel.release(s);
    final v = _viewWas;
    if (view.alive) {
      view.setLocal(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
    }
  }

  /// Goes on by the frame of [s]. A paused game stands.
  void step(GameSession s) {
    final dt = s.dt * player.scene.timeScale;
    if (!(dt > 0) || !player.alive) return;
    if (_boxes == null) _place(s);
    controls.read(s, values.look, dt);
    follow.turn(-controls.lookRight, controls.lookDown);
    _walk(s, dt);
    final a = _aim();
    gait.update(dt, vx, vz, a, follow.yaw);
    body.apply();
    final half = gait.hips / 2;
    player.placeWorld(x, y, z, 0, libm.sin(half), 0, libm.cos(half));
    final v = values.camera.usual;
    follow.update(dt, x, y, z, v.distance, v.height, v.aside, _room);
    _show();
  }

  /// The way from the player to the place that the middle of the frame shows
  /// some metres in front.
  double _aim() {
    const reach = 8.0;
    final s = libm.sin(follow.yaw), c = libm.cos(follow.yaw);
    final ax = follow.x + s * (follow.away + reach) - x;
    final az = follow.z + c * (follow.away + reach) - z;
    return libm.atan2(ax, az);
  }

  void _walk(GameSession s, double dt) {
    final k = values.steps, c = controls;
    _sprint(dt);
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw);
    final can = s.propsOf(player).get(_movement)?.value != false;
    var top = 0.0;
    if (can) {
      // The way against the trunk decides the speed, as it decides the steps.
      final away = c.forward < 0 && c.forward.abs() * 2.2 > c.right.abs();
      top = sprinting ? k.sprint : (away ? k.back : k.walk);
    }
    final wx = (c.forward * sn - c.right * cs) * top;
    final wz = (c.forward * cs + c.right * sn) * top;
    final share = easeShare(dt, wx == 0 && wz == 0 ? k.stop : k.start);
    vx += (wx - vx) * share;
    vz += (wz - vz) * share;
    if (vx * vx + vz * vz < 1e-4) vx = vz = 0;
    var nx = x + vx * dt, nz = z + vz * dt;
    if (_boxes case final b?) {
      final off = b.nearestFlat(nx, y, nz, _at);
      if (off.isFinite) {
        nx = _at[0];
        nz = _at[2];
        y = _at[1];
      }
    }
    // The steps follow the way that a wall leaves.
    if (dt > 0) {
      vx = (nx - x) / dt;
      vz = (nz - z) / dt;
    }
    x = nx;
    z = nz;
  }

  void _sprint(double dt) {
    final c = controls, ahead = c.forward > 0.5;
    _sinceForward = math.min(9, _sinceForward + dt);
    if (ahead && !_forward) {
      if (_sinceForward < 0.3) sprinting = true;
      _sinceForward = 0;
    }
    _forward = ahead;
    if (!ahead) sprinting = false;
    if (ahead && c.sprint) sprinting = true;
  }

  /// Puts the camera of the game where the follow camera is.
  void _show() {
    final f = follow, p = f.tilt / 2, w = f.yaw / 2;
    final sp = libm.sin(p), cp = libm.cos(p);
    final sy = libm.sin(w), cy = libm.cos(w);
    view.placeWorld(f.x, f.y, f.z, sp * cy, cp * sy, -sp * sy, cp * cy);
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles([x, y, z, vx, vz, _sinceForward, ..._viewWas])
      ..boolean(sprinting)
      ..boolean(_forward);
    gait.snapWrite(w);
    body.snapWrite(w);
    follow.snapWrite(w);
    controls.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    x = d[0];
    y = d[1];
    z = d[2];
    vx = d[3];
    vz = d[4];
    _sinceForward = d[5];
    _viewWas.setAll(0, d.sublist(6));
    sprinting = r.boolean();
    _forward = r.boolean();
    gait.snapRead(r);
    body.snapRead(r);
    follow.snapRead(r);
    controls.snapRead(r);
  }
}

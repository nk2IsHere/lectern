// The showy acts of friends: one after another and only before the eyes of the
// player.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show BodyCover;
import 'bridge.dart';
import 'fight.dart';
import 'friend.dart';
import 'friends.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'show_values.dart';
import 'shown.dart';

final _size = symbolOfLua('Render Global Scale');
final _axes = symbolOfLua('Render Axis Scale');

/// A thing of a show that a script made. It has a place, a turn and a size. The
/// middle of its mesh is [middle] above the origin of the mesh.
final class ShowPart {
  ShowPart(this.agent, {this.middle = 0});
  final Agent agent;
  final double middle;
  bool shown = false;

  /// Its size, which moves the middle with it.
  double size = 1;

  // alloc-cold: some times in a show
  void shows(GameSession s, bool on) {
    if (shown == on) return;
    shown = on;
    show(s, agent, on);
  }

  // alloc-cold: once per thing and fight
  /// Makes it [x], [y] and [z] times as long along its sides.
  void axes(GameSession s, double x, double y, double z) => s.runtime
      .agentTransientSet(agent.name, entry: agent.data)
      .setLocal(_axes, 'Vector3', [x, y, z]);

  // alloc-cold: some frames of a show
  void sizes(GameSession s, double size) {
    this.size = size;
    s.runtime
        .agentTransientSet(agent.name, entry: agent.data)
        .setLocal(_size, 'float', size);
  }

  /// Puts its middle at [x], [y], [z], turned around the height by [yaw] and
  /// before that forward over its side by [over].
  void place(double x, double y, double z, double yaw, double over) {
    final sh = libm.sin(yaw / 2), ch = libm.cos(yaw / 2);
    final sf = libm.sin(over / 2), cf = libm.cos(over / 2);
    final m = middle * size, out = m * libm.sin(over);
    agent.placeWorld(
      x - out * libm.sin(yaw),
      y - m * libm.cos(over),
      z - out * libm.cos(yaw),
      ch * sf,
      sh * cf,
      -sh * sf,
      ch * cf,
    );
  }
}

/// A showy act of [friend].
abstract base class Show {
  Show(this.friend, this.times);
  final Friend friend;
  final ShowTimes times;
  Fight get fight => friend.fight;

  /// The clips that the friend needs for it on the whole body.
  List<BodyCover> get covers;

  /// The names, the meshes and the textures of its things.
  List<(String, String, String)> get things;

  /// Takes the thing [a] with the [name] of [things]. False for another one.
  bool take(GameSession s, String name, Agent a);

  /// The seconds until the next one, and how many there were.
  double wait = 0;
  int count = 0;

  /// Whether it is time for the next one.
  bool get isDue => wait <= 0 && count < times.most;

  /// Whether something of it is in the scene, and whether the friend does nothing
  /// else.
  bool get isOn;
  bool get holds;

  /// Whether it is so big that no other one may be there.
  bool get isBig => isOn;

  /// The place to which the friend goes for it, and the way of its look.
  double goX = 0, goZ = 0, look = 0;
  bool get goes;

  /// The seconds that it takes until the best of it is over.
  double get needs;

  // alloc-cold: some times in a second while it may begin
  /// Finds a place for it in the view of the player and begins there, or not.
  bool begins(GameSession s);

  void update(GameSession s, double dt);

  // alloc-cold: once per fight
  /// Takes its things out of the scene.
  void end(GameSession s);

  void snapWrite(SnapWriter w) => w
    ..doubles([wait, goX, goZ, look])
    ..uint(count);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    wait = d[0];
    goX = d[1];
    goZ = d[2];
    look = d[3];
    count = r.uint();
  }
}

/// The shows of a fight. There is one big thing at a time.
final class Shows {
  Shows(this.friends);
  final Friends friends;
  Fight get fight => friends.fight;

  late final all = <Show>[for (final f in friends.all) ?f.stunt];

  /// The seconds until one may look for its place again, and those since the last
  /// one was over.
  double _next = 1, _since = 9;
  static const _apart = 6.0;

  // alloc-cold: once per thing and fight
  bool take(GameSession s, String name, Agent a) =>
      all.any((o) => o.take(s, name, a));

  /// The last push of the crowd began, and nobody has to wait any more.
  void pushes() {
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (o.wait > 2 && o.count < o.times.most) o.wait = 2;
    }
  }

  void update(GameSession s, double dt) {
    if (all.isEmpty) return;
    var on = false;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (o.isOn) {
        o.update(s, dt);
        on |= o.isBig;
      } else if (o.friend.isFree) {
        o.wait -= dt;
      }
    }
    fight.eyes.quiet = on;
    _since = on ? 0 : _since + dt;
    _next -= dt;
    if (on || _next > 0 || _since < _apart || fight.stage.isOver) return;
    _next = 0.4;
    if (_isBusy) return;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.isDue || o.isOn) continue;
      if (!o.friend.isFree) continue;
      if (o.needs > _left || _waits(o)) continue;
      if (!o.begins(s)) continue;
      o.count++;
      return;
    }
  }

  /// Whether [o] lets another one go first that had fewer turns and is ready for
  /// a short time.
  bool _waits(Show o) {
    for (var i = 0; i < all.length; i++) {
      final p = all[i];
      if (p.count >= o.count || p.count >= p.times.most) continue;
      if (p.wait < 2 && p.wait > -8 && p.friend.isFree) return true;
    }
    return false;
  }

  /// The seconds until the fight can be over.
  double get _left {
    final f = fight;
    if (f.stage.inNeed != 0) return double.infinity;
    return f.values.place.goal.after - f.stage.freedFor;
  }

  /// Whether the player has another big thing before the eyes.
  bool get _isBusy {
    if (fight.eyes.lane.isTaken || fight.thrown.isSafe) return true;
    final foes = fight.foes;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive && (foes[i].fuse?.burns ?? false)) return true;
    }
    return false;
  }

  final _at = Float64List(7);

  /// Whether one can stand at [x], [z] on the height of the player.
  bool stands(double x, double z) => standsAt(x, fight.y, z);

  /// The same near the height [y].
  bool standsAt(double x, double y, double z) {
    final k = fight.values.place.limits;
    if (!k.isEmpty && !k.holds(x, z)) return false;
    final off = fight.ground.nearest(x, y, z, _at);
    return off < 0.45 && (_at[1] - y).abs() < 0.4;
  }

  /// Whether a body has room at [x], [z], off each wall and each block of the
  /// player.
  bool hasRoom(double x, double z) => hasRoomAt(x, fight.y, z);

  /// The same near the height [y].
  bool hasRoomAt(double x, double y, double z) {
    for (var i = 0; i < 4; i++) {
      final dx = i == 0 ? 0.6 : (i == 1 ? -0.6 : 0.0);
      final dz = i == 2 ? 0.6 : (i == 3 ? -0.6 : 0.0);
      if (!standsAt(x + dx, y, z + dz)) return false;
    }
    return true;
  }

  /// Whether the player sees the place [x], [y], [z] in the frame.
  bool sees(double x, double y, double z) {
    final c = fight.follow, dx = x - c.x, dz = z - c.z;
    final off = wrapAngle(libm.atan2(dx, dz) - c.yaw).abs();
    if (off > fight.lens.side * 0.8) return false;
    if (dx * dx + dz * dz > 18 * 18) return false;
    return fight.ground.flight(c.x, c.y, c.z, x, y, z) > 0.95;
  }

  /// Whether the player sees the place [x], [y], [z] well: in the middle [part]
  /// of the frame and between [near] and [far] from the camera.
  bool seesWell(
    double x,
    double y,
    double z,
    double near,
    double far, {
    double part = 2 / 3,
  }) {
    final c = fight.follow, dx = x - c.x, dz = z - c.z;
    final way = dx * dx + dz * dz;
    if (way < near * near || way > far * far || !sees(x, y, z)) return false;
    return offAt(x, z) < part;
  }

  /// How far from the middle of the frame the place [x], [z] is, from 0 there to 1
  /// at its side. It is 9 behind the camera.
  double offAt(double x, double z) {
    final c = fight.follow;
    final off = wrapAngle(libm.atan2(x - c.x, z - c.z) - c.yaw).abs();
    return off > 1.4 ? 9 : libm.tan(off) / libm.tan(fight.lens.side);
  }

  /// The distance from [x], [z] to the nearest of the player and the friends but
  /// for [who].
  double toOurs(double x, double z, Friend? who) {
    var out = _far(fight.x - x, fight.z - z);
    for (var i = 0; i < friends.all.length; i++) {
      final f = friends.all[i];
      if (identical(f, who) || f.agent == null) continue;
      final far = _far(f.x - x, f.z - z);
      if (far < out) out = far;
    }
    return out;
  }

  static double _far(double dx, double dz) => rootOf(dx * dx + dz * dz);

  // alloc-cold: once per fight
  void end(GameSession s) {
    for (final o in all) {
      o.end(s);
    }
    fight.eyes.quiet = false;
  }

  void snapWrite(SnapWriter w) {
    w.doubles([_next, _since]);
    for (final o in all) {
      o.snapWrite(w);
    }
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _next = d[0];
    _since = d[1];
    for (final o in all) {
      o.snapRead(r);
    }
    fight.eyes.quiet = all.any((o) => o.isBig);
  }
}

// The field of view of the camera in a fight. It gets a little closer with a
// drawn bow.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show easeShare;

final _view = symbolOfLua('Field of View');

/// The field of view of one fight, in the game's own number. The frame shows
/// three quarters of so many degrees from its top to its bottom.
final class Lens {
  Lens(this.usual) : now = usual;

  /// The number without a draw of the bow, and the one of this frame.
  final double usual;
  double now;

  /// Half of the angle from the top to the bottom of the frame, in radians.
  static double halfOf(double view) => view * 0.75 * math.pi / 360;

  /// The factor of the places in the frame against a view of 45 degrees from top
  /// to bottom, in which the screen of the fight counts.
  double get scale => libm.tan(math.pi / 8) / libm.tan(halfOf(now));

  /// Half of the angle that a frame of 16 to 9 shows from side to side.
  double get side => libm.atan2(libm.tan(halfOf(now)) * 16 / 9, 1);

  // alloc-cold: once per fight
  void begin(GameSession s, GameAgent camera) => _set(s, camera);

  void _set(GameSession s, GameAgent camera) => s.runtime
      .agentTransientSet(camera.name, entry: camera.data)
      .setLocal(_view, 'float', now);

  /// Goes to the share [closer] nearer than the usual view.
  void update(GameSession s, GameAgent camera, double dt, double closer) {
    final goal = usual * (1 - closer);
    if (now == goal) return;
    now += (goal - now) * easeShare(dt, 0.12);
    if ((now - goal).abs() < 0.01) now = goal;
    // alloc: some frames of a draw
    _set(s, camera);
  }

  // alloc-cold: once per fight
  void end(GameSession s, GameAgent camera) => s.runtime
      .agentTransientSet(camera.name, entry: camera.data)
      .remove(_view);

  void snapWrite(SnapWriter w) => w.f64(now);
  void snapRead(SnapReader r) => now = r.f64();
}

final _plane = symbolOfLua('Clip Plane - Near');

/// The distance from the camera of one fight at which the frame begins. A leaf
/// right before the lens would cover the half of it.
final class NearPlane {
  NearPlane(this.usual) : _now = Eased(usual);

  /// The distance while nobody is near, or 0 for that of the game.
  final double usual;
  final Eased _now;
  double _set = -1;
  double get now => _now.value;

  /// The room before the body of somebody who has to be whole, and the half of
  /// such a body with its arms.
  static const _room = 0.4, _body = 0.55;

  /// Goes on by [dt] seconds. The middle of the nearest one who has to be seen is
  /// [depth] metres before the camera.
  void update(GameSession s, GameAgent camera, double dt, double depth) {
    if (usual <= 0) return;
    final goal = clampDouble(depth - _body - _room, _least, usual);
    _now.within(goal, goal < now ? 0.1 : 0.4, dt, 12, 3);
    // It never cuts into the body itself.
    if (now > depth - _body) _now.set(math.max(_least, depth - _body));
    if ((now - _set).abs() < 0.005) return;
    _set = now;
    // alloc: the frames in which it changes
    s.runtime
        .agentTransientSet(camera.name, entry: camera.data)
        .setLocal(_plane, 'float', now);
  }

  static const _least = 0.25;

  // alloc-cold: once per fight
  void end(GameSession s, GameAgent camera) {
    if (_set < 0) return;
    _set = -1;
    s.runtime.agentTransientSet(camera.name, entry: camera.data).remove(_plane);
  }

  void snapWrite(SnapWriter w) {
    _now.snapWrite(w);
    w.f64(_set);
  }

  void snapRead(SnapReader r) {
    _now.snapRead(r);
    _set = r.f64();
  }
}

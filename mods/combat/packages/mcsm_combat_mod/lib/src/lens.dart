// The field of view of the camera in a fight. It gets a little closer with a
// drawn bow.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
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

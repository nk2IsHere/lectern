// The frames of a camera cut's hold, which a player of Original Game Fixes with
// quick cuts does not wait for.
import 'dart:math' as math;

import 'session.dart';

/// Runs the frames for which the game holds the old shot at a cut right after
/// the cut's own frame. The game counts them to give its scripts time for the
/// lights and the places of the new shot (docs/areas/player.md, "Quick cuts").
/// They are short, and the frames after them give their time back.
final class QuickCuts {
  QuickCuts(this._game);
  final GameSession _game;
  final _clock = Stopwatch();
  double _ahead = 0;

  /// The time in milliseconds after which the rest of a hold waits for the next
  /// frame. A check of the cuts takes all the time that it needs.
  double budget = 12;

  /// The length of the next frame, for one of [dt] seconds. It is up to a
  /// quarter shorter until the game's clock is back at the time that passed.
  double frame(double dt) {
    if (_ahead <= 0) return dt;
    final back = math.min(_ahead, dt / 4);
    _ahead -= back;
    return dt - back;
  }

  /// Runs the rest of a hold after a frame of the game. Calls [between] before
  /// each of its frames, for the sound of the frame before. Returns the seconds
  /// that it took in the game.
  double follow(void Function() between) {
    if (!_game.render.hurries) return 0;
    _clock
      ..reset()
      ..start();
    var frames = 0;
    while (_game.render.hurries &&
        frames < RenderGate.mostQuick &&
        _clock.elapsedMicroseconds < budget * 1000 &&
        _game.loadsBeforeTick == null &&
        _game.sliceEnded == null) {
      between();
      _game.tick(RenderGate.quickStep);
      frames++;
    }
    final took = frames * RenderGate.quickStep;
    _ahead += took;
    return took;
  }
}

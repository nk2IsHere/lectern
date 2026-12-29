// The frames of a camera cut's hold, which a player of Original Game Fixes with
// quick cuts does not wait for.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show afterCut, onCut;

import 'session.dart';

/// Runs the frames for which the game holds the old shot at a cut in the frame
/// of the cut. The game counts them to give its scripts time for the lights and
/// the places of the new shot (docs/areas/player.md, "Quick cuts").
///
/// A frame with a cut runs up to the cut first. The scripts look at the
/// characters then and see them as in the game, before the switches of the new
/// shot ([afterCut]). The held frames share the rest of its time.
final class QuickCuts {
  QuickCuts(this._game);
  final GameSession _game;
  final _clock = Stopwatch();

  /// How far the game's clock is ahead of the time that passed, in seconds, and
  /// what is left of the frame that runs.
  double _ahead = 0, _left = 0;

  /// The time in milliseconds after which the rest of a hold waits for the next
  /// frame. A check of the cuts takes all the time that it needs.
  double budget = 12;

  /// The length of the next frame of the game, for one of [dt] seconds. It is up
  /// to a quarter shorter until the game's clock is back at the time that passed.
  double frame(double dt) {
    final back = math.min(_ahead, dt / 4);
    _ahead -= back;
    final whole = dt - back;
    final first = _upToCut(whole);
    _left = whole - first;
    return first;
  }

  /// The length of a frame of [step] seconds or up to a cut in it.
  double _upToCut(double step) {
    final cut = _game.toNextCut(step);
    _again = cut < step && !_game.render.drawn;
    return math.min(step, cut + onCut);
  }

  /// Whether the last frame has a cut within a hold.
  bool _again = false;

  /// Runs the rest of a frame of the game and of a hold after it. Calls
  /// [between] before each of its frames, for the sound of the frame before.
  /// Returns the seconds that it took in the game.
  double follow(void Function() between) {
    final render = _game.render;
    if (_again) render.again();
    if (_left < onCut && !render.hurries) {
      _ahead -= _left;
      _left = 0;
      return 0;
    }
    _clock
      ..reset()
      ..start();
    var took = 0.0;
    while (_game.loadsBeforeTick == null && _game.sliceEnded == null) {
      var step = _left - took;
      if (render.hurries && _clock.elapsedMicroseconds < budget * 1000) {
        step = math.max(RenderGate.quickStep, step / (render.delay + 1));
      } else if (step < onCut) {
        break;
      }
      step = _upToCut(step);
      between();
      _game.tick(step);
      took += step;
      if (_again) render.again();
    }
    _ahead += took - _left;
    _left = 0;
    return took;
  }
}

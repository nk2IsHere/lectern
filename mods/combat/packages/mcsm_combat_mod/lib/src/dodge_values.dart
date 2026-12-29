// The values of a dodge and the clips that it has.
import 'dart:math' as math;

import 'gait.dart' show wrapAngle;
import 'impact.dart' show SoundPick;
import 'values.dart';

/// A clip for a dodge.
final class DodgeMove {
  DodgeMove(ValueMap v, {this.rolls = false})
    : clip = v.text('clip'),
      goes = v.angle('goes', 0),
      legs = v.flag('legs'),
      hop = v.number('hop', 0),
      lands = v.number('lands', 0.3),
      lean = v.angle('lean', 0),
      _keys = v.points('keys') {
    v.check();
  }
  final String clip;

  /// Whether the player rolls over the ground.
  final bool rolls;

  /// The way of the clip as the body sees it, to the left of its front.
  final double goes;

  /// Whether the legs alone play it, under a trunk that stays as it is.
  final bool legs;

  /// The height of the leap, the seconds until the foot comes down and the lean
  /// of the trunk ahead.
  final double hop, lands, lean;

  /// Times of the dodge in seconds, each with the time of the clip that it
  /// shows.
  final List<List<double>> _keys;

  /// The time in the clip for the time [t] of the dodge.
  double at(double t) {
    final k = _keys, last = k.length - 1;
    if (last < 0) return t;
    if (t <= k.first[0] || last == 0) return k.first[1];
    for (var i = 1; i <= last; i++) {
      if (t > k[i][0]) continue;
      final u = (t - k[i - 1][0]) / (k[i][0] - k[i - 1][0]);
      return k[i - 1][1] + (k[i][1] - k[i - 1][1]) * u;
    }
    return k[last][1];
  }

  /// The highest speed of the clip against its own.
  double get rate {
    var most = 0.0;
    for (var i = 1; i < _keys.length; i++) {
      final [t0, c0] = _keys[i - 1];
      final [t1, c1] = _keys[i];
      most = math.max(most, (c1 - c0) / (t1 - t0));
    }
    return most;
  }
}

/// The values of a dodge.
final class DodgeValues {
  DodgeValues(ValueMap v)
    : style = v.text('style', 'step'),
      way = v.number('way', 2.2),
      time = v.number('time', 0.38),
      rollTime = v.number('roll_time', 0.55),
      safe = v.number('safe', 0.22),
      again = v.number('again', 0.5),
      early = v.number('early', 0.15),
      within = v.number('within', 6),
      late = v.number('late', 0.15),
      opens = v.number('opens', 0.6),
      begins = v.number('begins', 0.04),
      fades = v.number('fades', 0.18),
      moves = [
        for (final n in _steps) DodgeMove(v.part(n)),
        for (final n in _rolls) DodgeMove(v.part(n), rolls: true),
      ],
      sounds = SoundPick.list(v, 'sounds') {
    v.check();
  }

  /// The places of the clips in [moves] and their names in the files.
  static const _steps = ['left', 'right', 'back', 'ahead'];
  static const _rolls = ['roll_left', 'roll_right'];

  /// Whether a dodge to a side is a step or a roll, `step` or `roll`.
  final String style;

  /// The way, the seconds that it takes in a leap and in a roll, those of them
  /// without harm and those from one dodge to the next.
  final double way, time, rollTime, safe, again;

  /// The seconds for which a press waits until the player can dodge.
  final double early;

  /// The distance of an enemy within which the button of the sprint dodges.
  final double within;

  /// A dodge at most this many seconds before a blow opens the enemy, for
  /// [opens] seconds.
  final double late, opens;

  /// The seconds until the body has the pose of the clip, and those after the
  /// way in which it leaves it.
  final double begins, fades;

  /// The clips, those of a leap to the left, to the right, back and ahead and
  /// those of a roll to the left and to the right.
  final List<DodgeMove> moves;
  final List<SoundPick> sounds;

  /// Whether the game has the clips of the rolls here.
  bool get hasRolls => moves[4].clip.isNotEmpty;

  /// The clip for the way [off] from the look, to the left. In a way between two
  /// of them the hips turn by the rest, by 45 degrees at most.
  int moveFor(double off, {required bool rolls}) {
    const wide = 0.9;
    final a = wrapAngle(off).abs();
    if (a <= wide) return 3;
    if (a >= math.pi - wide) return 2;
    return (off > 0 ? 0 : 1) + (rolls && hasRolls ? 4 : 0);
  }
}

// The values of a dodge and the clips that it has.
import 'dart:math' as math;

import 'gait.dart' show wrapAngle;
import 'impact.dart' show SoundPick;
import 'values.dart';

/// A clip for a dodge.
final class DodgeMove {
  DodgeMove(ValueMap v, double way)
    : clip = v.text('clip'),
      goes = v.angle('goes', 0),
      way = v.number('way', way),
      legs = v.flag('legs'),
      hop = v.number('hop', 0),
      lands = v.number('lands', 0.3),
      lean = v.angle('lean', 0),
      _keys = v.points('keys') {
    v.check();
  }
  final String clip;

  /// The way of the clip as the body sees it, to the left of its front.
  final double goes;

  /// How far it goes.
  final double way;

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
    : time = v.number('time', 0.38),
      safe = v.number('safe', 0.22),
      again = v.number('again', 0.5),
      early = v.number('early', 0.15),
      within = v.number('within', 6),
      late = v.number('late', 0.15),
      opens = v.number('opens', 0.6),
      begins = v.number('begins', 0.04),
      fades = v.number('fades', 0.18),
      moves = [
        for (final n in _names) DodgeMove(v.part(n), v.number('way', 2.2)),
      ],
      sounds = SoundPick.list(v, 'sounds') {
    v.check();
  }

  /// The places of the clips in [moves] and their names in the files.
  static const _names = ['left', 'right', 'back', 'ahead'];

  /// The seconds of the way, those of them without harm and those from one dodge
  /// to the next.
  final double time, safe, again;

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

  /// The clips to the left, to the right, back and ahead.
  final List<DodgeMove> moves;
  final List<SoundPick> sounds;

  /// The clip for the way [off] from the look, to the left. In a way between two
  /// of them the hips turn by the rest, by 45 degrees at most.
  int moveFor(double off) {
    const wide = 0.9;
    final a = wrapAngle(off).abs();
    if (a <= wide) return 3;
    if (a >= math.pi - wide) return 2;
    return off > 0 ? 0 : 1;
  }
}

// The bow and the arrow in the hands of an enemy whose scripts have no shot. The
// arrow goes out of the hand as the chore of the shot lets it go, and the fight
// lets one of its own fly then.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'shown.dart';
import 'values.dart';

/// The values of a bow in the hands of an enemy.
final class ArcherValues {
  ArcherValues(ValueMap v)
    : bow = v.text('bow'),
      arrow = v.text('arrow'),
      plays = v.text('plays'),
      at = v.numbers('at', const [0, 0, 0, 0, 0, 0, 1]),
      nock = v.numbers('nock', const [0, 0, 0, 0, 0, 0, 1]),
      drawn = v.text('drawn'),
      again = v.number('again', 0.65) {
    v.check();
  }

  /// The files of the two things, and the name that the bow has in the chore of
  /// the shot.
  final String bow, arrow, plays;

  /// Their places at the joints of the wrists and their turns.
  final List<double> at, nock;

  /// The mesh of the bow with the string drawn. The others are hidden at first.
  final String drawn;

  /// The time of the attack from which the next arrow is in the hand.
  final double again;

  bool get isEmpty => bow.isEmpty;
}

/// The bow and the arrow of one enemy.
final class Archer {
  Archer(this.values);
  final ArcherValues values;
  Agent? _bow, _arrow;
  double _was = -1;
  bool _has = true;

  /// The name of the bow for the chore of the shot.
  String? get bow => _bow?.name;

  // alloc-cold: once per archer
  /// Takes the bow and the arrow that the scripts made and put to the wrists.
  void take(GameSession s, Agent bow, Agent arrow) {
    _bow = bow;
    _arrow = arrow;
    void put(Agent a, List<double> p) =>
        a.setLocal(p[0], p[1], p[2], p[3], p[4], p[5], p[6]);
    put(bow, values.at);
    put(arrow, values.nock);
    show(s, bow, true);
    show(s, arrow, _has = true);
  }

  /// Goes on with the attack at the time [striking] of it, or -1. True in the
  /// frame in which the arrow leaves, at the time [leaves].
  bool update(GameSession s, double striking, double leaves) {
    final goes = _was >= 0 && _was < leaves && striking >= leaves;
    _was = striking;
    final has = striking < leaves || striking > values.again;
    final a = _arrow;
    if (a != null && has != _has) show(s, a, _has = has);
    return goes;
  }

  // alloc-cold: once per archer
  /// The two go with the enemy.
  void ends(GameSession s) {
    for (final a in [?_bow, ?_arrow]) {
      show(s, a, false);
    }
    _bow = _arrow = null;
  }

  void snapWrite(SnapWriter w) => w
    ..ref(_bow)
    ..ref(_arrow)
    ..f64(_was)
    ..boolean(_has);

  void snapRead(SnapReader r) {
    _bow = r.ref<Agent?>();
    _arrow = r.ref<Agent?>();
    _was = r.f64();
    _has = r.boolean();
  }
}

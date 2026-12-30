// Whom the enemies of a fight fight: the player, and others beside the player.
import 'dart:typed_data';

import 'package:prismarine_snap/prismarine_snap.dart';

import 'arc.dart';
import 'crowd.dart';
import 'dice.dart';
import 'foe.dart';
import 'ground.dart';
import 'leap.dart' show Lane;
import 'space_ground.dart';

/// The facts of the fight that an enemy decides by. Each one whom enemies fight
/// has a view of its own.
final class FoeView {
  FoeView(this.ground, this.dice) : crowd = Crowd();

  /// The view on another one in the same fight as [of]. The enemies, the bodies
  /// that only stand there and the chance are the same.
  FoeView.beside(FoeView of)
    : ground = of.ground.twin(),
      dice = of.dice,
      crowd = of.crowd,
      foes = of.foes,
      pause = of.pause,
      windup = of.windup,
      apart = of.apart;
  Ground ground;
  final Dice dice;
  final Crowd crowd;

  /// The places of those who wait in a crowd.
  final arc = Arc();

  /// The way of one who leaps at that one.
  final lane = Lane();

  /// The place of the one whom they fight and the way along which that one looks.
  double x = 0, y = 0, z = 0, look = 0;

  /// The way along which the camera looks.
  double view = 0;

  /// The least distance to the middle of that one.
  double apart = 1.1;

  /// How much wider than a body that one is.
  double wide = 0;

  /// Whether blocks of the player are there, and whether nothing of them is
  /// between [o] and that one.
  bool built = false;
  bool isOpen(Foe o) =>
      !built || ground.flight(o.x, o.y + 1.1, o.z, x, y + 1.1, z) >= 1;

  /// Whether a friend has a show on. No bomb comes near and lights itself then.
  bool quiet = false;

  /// Whether that one holds a shield up.
  bool isCovered = false;

  /// The enemy at which that one swings now, or null.
  Foe? busyWith;

  /// The factor of the setting on the pauses, and the least seconds from the
  /// beginning of an attack to its blow.
  double pause = 1, windup = 0;

  /// The seconds since the last attack of an enemy began, and since the last
  /// shot.
  double sinceAttack = 9, sinceShot = 9;

  List<Foe> foes = const [];

  /// Kept room for the questions to the ground.
  final at = Float64List(7);

  void snapWrite(SnapWriter w) {
    w.doubles([sinceAttack, sinceShot]);
    arc.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    sinceAttack = d[0];
    sinceShot = d[1];
    arc.snapRead(r);
  }
}

/// One beside the player whom enemies fight. `Enemies.turnTo` sends them.
abstract class Target {
  Target(FoeView of) : view = FoeView.beside(of);

  /// The fight as the enemies of this one see it. The target keeps its place and
  /// its look there.
  final FoeView view;

  /// Whether enemies can fight this one at all now.
  bool get isThere => true;

  /// Whether one of them may begin a blow now, and the least seconds between two.
  bool get mayBeHit;
  double get every;

  /// The blow of [o] got to this one.
  void reached(Foe o);

  /// The state of the ways of the ground from a snapshot, until the ground is
  /// there.
  List<double> _ways = const [];

  // alloc-cold: once per ground
  /// Takes the ground of the fight, [of], with ways of its own.
  void takeGround(Ground of) {
    final own = view.ground = of.twin();
    // A restored fight has the open ground until its space is there again.
    if (own is! SpaceGround) return;
    if (_ways.isNotEmpty) own.restore(_ways);
    _ways = const [];
  }

  void snapWrite(SnapWriter w) {
    w.doubles([view.x, view.y, view.z, view.look]);
    view.snapWrite(w);
    w.doubles(switch (view.ground) {
      final SpaceGround g => g.state,
      _ => const [],
    });
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    view
      ..x = d[0]
      ..y = d[1]
      ..z = d[2]
      ..look = d[3]
      ..snapRead(r);
    _ways = r.doubles();
  }
}

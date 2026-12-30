// The values of the blocks that the player puts into the place of a fight.
import 'package:mcsm_game/mcsm_game.dart' show symbolOfLua;

import 'blast.dart' show BlastValues;
import 'impact.dart' show SoundPick;
import 'values.dart';
import 'values_hold.dart' show ArmValues;

/// The values of building.
final class BlockValues {
  BlockValues(ValueMap v)
    : mesh = v.text('mesh'),
      icon = v.text('icon'),
      count = v.number('count', 0).toInt(),
      most = v.number('most', 12).toInt(),
      ahead = v.number('ahead', 1.7),
      reach = v.number('reach', 4),
      high = v.number('high', 2).toInt(),
      wide = v.number('wide', 2).toInt(),
      early = v.number('early', 0.4),
      pops = v.number('pops', 0.14),
      holds = v.number('holds', 4),
      every = v.number('every', 0.2),
      after = v.number('after', 0.35),
      breakers = v.number('breakers', 3).toInt(),
      rest = v.number('rest', 0.9),
      pieces = BlastValues(v.part('pieces')) {
    final c = v.part('cracks'), rows = c.number('of', 16);
    crack = c.text('mesh');
    stage = symbolOfLua('${c.text('texture')} - Move V');
    stages = [
      for (final n in c.numbers('stages', const [2, 5, 8])) n / rows,
    ];
    c.check();
    final h = v.part('hand');
    size = h.number('size', 0.35);
    at = h.numbers('at', const [0, 0, 0.24]);
    ArmValues pose(String name, List<double> u, List<double> l) =>
        ArmValues(h.part(name), u, l, const [0, 0, 1]);
    carry = pose('carry', const [-0.25, -0.9, 0.3], const [0.05, -0.3, 0.95]);
    puts = pose('puts', const [-0.1, -0.3, 0.95], const [0.05, -0.25, 1]);
    under = pose('under', const [-0.35, -0.9, 0.3], const [-0.1, -1, 0.25]);
    h.check();
    final g = v.part('gains');
    byBlast = g.number('blast', 0).toInt();
    byArmour = g.number('armour', 0).toInt();
    g.check();
    places = SoundPick.list(v, 'places');
    struck = SoundPick.list(v, 'struck');
    breaks = SoundPick.list(v, 'breaks');
    v.check();
  }

  /// The mesh of a block, a cube of one unit around its middle, and its picture
  /// in an inventory.
  final String mesh, icon;

  /// The blocks at the start of a fight and the most that the player has.
  final int count, most;

  /// The seconds for which the button has to be held until the next block, and
  /// those from there to each further one.
  final double after, every;

  /// The way before the player at which a block stands when the look goes far, and
  /// the longest one at which the look chooses the place.
  final double ahead, reach;

  /// The blocks of a wall above each other, and beside the middle one to each
  /// side.
  final int high, wide;

  /// The seconds for which a press in a jump waits until the feet are high
  /// enough for a block under them.
  final double early;

  /// The seconds in which a new block comes to its size.
  final double pops;

  /// The blows of an enemy that a block takes.
  final double holds;

  /// The mesh of the cracks, the property that moves its texture, and how far it
  /// is moved after each blow but the last.
  late final String crack;
  late final int stage;
  late final List<double> stages;

  /// The most enemies who break blocks at once, and the least seconds between two
  /// blows of one of them.
  final int breakers;
  final double rest;

  /// The edge of the block in the hand and its place seen from the wrist.
  late final double size;
  late final List<double> at;

  /// The poses of the arm with it: at rest, as it puts one ahead and as it puts
  /// one under the feet.
  late final ArmValues carry, puts, under;

  /// How many the player gets when a creeper goes off and when one with an armour
  /// is beaten.
  late final int byBlast, byArmour;

  /// The small pieces of a broken one.
  final BlastValues pieces;
  late final List<SoundPick> places, struck, breaks;
}

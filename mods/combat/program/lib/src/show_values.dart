// The values of the showy acts of friends.
import 'blast.dart' show BlastValues;
import 'bomb.dart' show BombValues;
import 'impact.dart' show SoundPick;
import 'puff.dart' show PuffValues;
import 'values.dart';

/// The times of an act.
final class ShowTimes {
  ShowTimes(ValueMap v)
    : from = v.number('from', 6),
      every = v.number('every', 20),
      most = v.number('most', 2).toInt();

  /// The seconds for which the friend is free before the first one, those from
  /// one to the next, and the most of them in a fight.
  final double from, every;
  final int most;
}

/// The values of a small machine that shoots arrows.
final class MachineValues {
  MachineValues(ValueMap v)
    : times = ShowTimes(v),
      block = v.text('block'),
      stone = v.text('stone'),
      face = v.text('face'),
      front = v.text('front'),
      lever = v.text('lever'),
      base = v.text('base'),
      wood = v.text('wood'),
      builds = v.text('builds'),
      pulls = v.text('pulls'),
      time = v.number('time', 1.8),
      click = v.number('click', 0.66),
      volleys = v.number('volleys', 3).toInt(),
      apart = v.number('apart', 0.8),
      arrows = v.number('arrows', 4).toInt(),
      fan = v.angle('fan', 25),
      speed = v.number('speed', 26),
      harm = v.number('harm', 0.8),
      push = v.number('push', 2.2),
      hop = v.number('hop', 0.35),
      stays = v.number('stays', 1.2),
      least = v.number('least', 4).toInt(),
      glow = v.numbers('glow', const [1, 0.12, 0.05]),
      bright = v.number('bright', 0.4),
      shines = v.number('shines', 3.5),
      smoke = PuffValues(v.part('smoke')) {
    final s = v.part('sounds');
    places = SoundPick.list(s, 'places');
    clicks = SoundPick.list(s, 'clicks');
    volley = SoundPick.list(s, 'volley');
    breaks = SoundPick.list(s, 'breaks');
    s.check();
    v.check();
  }

  /// The times of it.
  final ShowTimes times;

  /// The meshes of the lower and the upper blocks of the wall and of a dispenser,
  /// cubes of a metre around their middle, that of the lever, and the texture of
  /// a dispenser's sides.
  final String base, wood, block, lever, stone;

  /// The mesh of a dispenser's face, a cube of a metre over its origin, and the
  /// texture that has the face on the upper side of it.
  final String face, front;

  /// The clip of the one who builds and the one of the lever.
  final String builds, pulls;

  /// The seconds in which the parts come, and the time in the clip of the lever
  /// at which it is down.
  final double time, click;

  /// The volleys and the seconds between two, the arrows of one dispenser in each
  /// and the angle to each side over which they spread.
  final int volleys, arrows;
  final double apart, fan;

  /// The speed of an arrow, its harm in whole swings of the player, the way by
  /// which it throws an enemy and the height of that.
  final double speed, harm, push, hop;

  /// The seconds from the last volley until it falls apart.
  final double stays;

  /// The least enemies before it for which one builds it.
  final int least;

  /// The colour of its light, its strength and the distance at which it ends.
  final List<double> glow;
  final double bright, shines;

  /// The smoke of the hot dispensers and of the machine that falls apart.
  final PuffValues smoke;

  late final List<SoundPick> places, clicks, volley, breaks;

  bool get isEmpty => block.isEmpty;
}

/// The values of a block of TNT that a friend throws.
final class ChargeValues {
  ChargeValues(ValueMap v)
    : times = ShowTimes(v),
      block = v.text('block'),
      white = v.text('white'),
      holds = v.text('holds'),
      tosses = v.text('tosses'),
      like = v.text('like'),
      lifts = v.number('lifts', 0.9),
      begin = v.number('begin', 0.3),
      leaves = v.number('leaves', 0.5),
      flies = v.number('flies', 1),
      middle = v.number('middle', 0),
      turns = v.number('turns', 1.25),
      lies = v.number('lies', 1),
      size = v.number('size', 1),
      least = v.number('least', 4).toInt(),
      clear = v.numbers('clear', const [6, 5]),
      reach = v.numbers('reach', const [4, 13]),
      takes = v.number('takes', 3.8),
      staggers = v.number('staggers', 6),
      throws = v.number('throws', 5),
      breaks = v.number('breaks', 3.3) {
    final s = v.part('sounds');
    fuse = SoundPick.list(s, 'fuse');
    toss = SoundPick.list(s, 'toss');
    lands = SoundPick.list(s, 'lands');
    s.check();
    v.check();
  }

  final ShowTimes times;

  /// The mesh of the block, a cube of a metre, and the texture of its white
  /// flashes.
  final String block, white;

  /// The height of the middle of the mesh over its origin.
  final double middle;

  /// The clip in which one holds it over the head and the one that throws it,
  /// from the time [begin] on. It is out of the hands at [leaves].
  final String holds, tosses;
  final double begin, leaves;

  /// The kind of enemies whose blast it has.
  final String like;

  /// The seconds over the head, in the air and on the ground, and the turns on its
  /// way.
  final double lifts, flies, lies, turns;
  final double size;

  /// The least enemies around the place to which it flies, the distance of that
  /// to the player and to each friend, and the least and the most from the one who
  /// throws.
  final int least;
  final List<double> clear;
  final List<double> reach;

  /// The distances of the blast, as those of [BombValues], and the way by which it
  /// throws one beside it.
  final double takes, staggers, throws;

  /// The metres within which it breaks the blocks of the player.
  final double breaks;

  late final List<SoundPick> fuse, toss, lands;

  bool get isEmpty => block.isEmpty;
}

/// The values of a leap into the crowd.
final class VaultValues {
  VaultValues(ValueMap v)
    : times = ShowTimes(v),
      clip = v.text('clip'),
      begin = v.number('begin', 0),
      jumps = v.number('jumps', 0.9),
      lands = v.number('lands', 1.6),
      ends = v.number('ends', 2.1),
      grip = v.numbers('grip', const [0, 0, 0, 0, 0, 0, 0]),
      reach = v.numbers('reach', const [1.4, 3.6]),
      least = v.number('least', 3).toInt(),
      takes = v.number('takes', 2.4),
      clear = v.number('clear', 1.8),
      harm = v.number('harm', 1),
      throws = v.number('throws', 3),
      hop = v.number('hop', 0.5),
      holds = v.number('holds', 0.05),
      dirt = BlastValues(v.part('dirt')) {
    final s = v.part('sounds');
    jump = SoundPick.list(s, 'jump');
    land = SoundPick.list(s, 'land');
    s.check();
    v.check();
  }

  final ShowTimes times;

  /// The clip and the times in it at which it begins, the feet leave the ground
  /// and touch it again, and the body goes back to its steps.
  final String clip;
  final double begin, jumps, lands, ends;

  /// The place and the turn of the weapon in the hand for the clip, x, y, z and
  /// the four numbers of the turn, or all 0 for its own.
  final List<double> grip;

  late final bool turnsGrip = grip.any((n) => n != 0);

  /// The least and the most way of the leap, and the least enemies around the
  /// place of the landing.
  final List<double> reach;
  final int least;

  /// The distance within which the landing throws one, the least one to the player
  /// and to each friend, and the harm in whole swings of the player.
  final double takes, clear, harm;

  /// The way by which it throws one, the height of that, and the seconds for which
  /// one stands still in the blow before.
  final double throws, hop, holds;

  /// The pieces of the ground that fly up at the landing.
  final BlastValues dirt;

  late final List<SoundPick> jump, land;

  bool get isEmpty => clip.isEmpty;
}

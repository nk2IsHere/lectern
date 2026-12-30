// The values of the weapons, of the hits and of the enemies.
import 'archer.dart' show ArcherValues;
import 'armour.dart' show ArmourValues;
import 'bomb.dart' show BombValues;
import 'crawler.dart' show CrawlValues;
import 'hat.dart' show HatValues;
import 'impact.dart' show SoundPick;
import 'leap.dart' show LeapValues;
import 'pretend.dart' show PretendValues;
import 'prowl.dart' show ProwlValues;
import 'sweep.dart' show SweepValues;
import 'values.dart';

/// A swing of the sword, a chore of the game. Its times are those of the chore.
final class SwingClip {
  SwingClip(ValueMap v, {double rateOf = 1.3})
    : chore = v.text('chore'),
      _clip = v.text('clip'),
      rate = v.number('rate', rateOf),
      begin = v.number('begin', 0),
      from = v.number('from', 0.12),
      to = v.number('to', 0.25),
      full = v.number('full', 0.055),
      ends = v.number('ends', 0.85) {
    v.check();
  }
  final String chore;

  final String _clip;

  /// The clip of the chore on the body. It has the name of the chore unless the
  /// file gives another one.
  String get clip => _clip.isNotEmpty
      ? _clip
      : chore.endsWith('.chore')
      ? chore.substring(0, chore.length - '.chore'.length)
      : chore;

  /// The speed of the chore until the blow is over.
  final double rate;

  /// The time from which the chore plays.
  final double begin;

  /// The time in which the blade hits.
  final double from, to;

  /// The seconds after [begin] from which the chore has the whole pose, and the
  /// time at which it begins to give it back.
  final double full, ends;

  /// The share of the pose that the chore of [length] has at [time].
  double shareAt(double time, double length) {
    final t = time - begin;
    if (t < full) return t <= 0 ? 0 : t / full;
    if (time <= ends || length <= ends) return 1;
    return time >= length ? 0 : (length - time) / (length - ends);
  }
}

/// The values of the sword.
final class SwordValues {
  SwordValues(ValueMap v)
    : points = v.number('points', 0),
      cooldown = v.number('cooldown', 0.85),
      least = v.number('least', 0.2),
      early = v.number('early', 0.15),
      again = v.number('again', 0.45),
      reach = v.number('reach', 3),
      cone = v.angle('cone', 40),
      side = v.angle('side', 20),
      sideCone = v.angle('side_cone', 50),
      bladeFrom = v.number('blade_from', 0.1),
      bladeTo = v.number('blade_to', 1.15),
      wide = v.number('wide', 0.3),
      help = v.angle('help', 25),
      step = v.number('step', 0.9),
      stepTo = v.number('step_to', 1.5),
      sweep = SweepValues(v.part('sweep')),
      push = v.number('push', 1.4),
      pushOn = v.number('push_on', 0.5),
      sprintPush = v.number('sprint_push', 2.8),
      hop = v.number('hop', 0.2),
      noHarm = v.number('no_harm', 0.5),
      opens = v.number('opens', 0.35),
      stop = v.number('stop', 0.35),
      stopAgain = v.number('stop_again', 2),
      critical = CriticalValues(v.part('critical')),
      weak = WeakValues(v.part('weak')),
      tired = TiredValues(v.part('tired')),
      swings = [for (final c in v.list('swings')) SwingClip(c)] {
    v.check();
  }

  /// The points of an enemy's health that a whole swing takes, or 0 for those of
  /// the game's weapon.
  final double points;

  /// The seconds from a swing to the next one with its whole harm, the harm of
  /// a swing without any charge, the seconds before the end of the cooldown in
  /// which a press waits for it and the least time between two swings.
  final double cooldown, least, early, again;

  /// The distance and the angle from the middle of the view within which an
  /// enemy can be the one that is meant.
  final double reach, cone;

  /// The angle between the way of the keys and the look from which on a swing
  /// goes along the keys, and the angle around it for the enemy that is meant.
  final double side, sideCone;

  /// The ends of the blade along the sword, and the length by which the bodies
  /// are wider for it than they look.
  final double bladeFrom, bladeTo, wide;

  /// The most that the trunk turns to the enemy that is meant, the longest step
  /// to it and the distance from it at which the step ends.
  final double help, step, stepTo;

  /// A whole swing on the ground that is not from a sprint.
  final SweepValues sweep;

  /// The way of an enemy that is hit, the share of it for one that a hit does
  /// not stop, the way after a hit in a sprint and the height of the hop.
  final double push, pushOn, sprintPush, hop;

  /// The seconds in which a hit enemy takes no harm, those for which a whole
  /// hit stops it and those until it can be stopped again.
  final double noHarm, stop, stopAgain;

  /// The seconds for which an open enemy stays so after a swing at it began.
  final double opens;

  /// A whole swing that hits while the player falls, and not in a sprint.
  final CriticalValues critical;
  final WeakValues weak;
  final TiredValues tired;
  final List<SwingClip> swings;
}

/// The values of a jump.
final class JumpValues {
  JumpValues(ValueMap v)
    : height = v.number('height', 1.25),
      early = v.number('early', 0.12),
      steer = v.number('steer', 0.3),
      sprint = v.number('sprint', 1.15),
      sound = v.text('sound'),
      land = v.text('land') {
    v.check();
  }
  final double height;

  /// The sound events of the jump and of the landing.
  final String sound, land;

  /// The seconds before a landing in which a press waits for it.
  final double early;

  /// The time to most of a new speed in the air, and the factor of the speed in
  /// a jump of a sprint.
  final double steer, sprint;
}

/// The values of a hit from above.
final class CriticalValues {
  CriticalValues(ValueMap v) : harm = v.number('harm', 1.5) {
    v.check();
  }

  /// The factor of the harm.
  final double harm;
}

/// The values of a swing before the end of the cooldown.
final class WeakValues {
  WeakValues(ValueMap v)
    : part = v.number('part', 0.7),
      rate = v.number('rate', 1.6),
      volume = v.number('volume', 0.5),
      push = v.number('push', 0.3) {
    v.check();
  }

  /// The share of the swing in the pose, its speed and the volume of its
  /// sounds.
  final double part, rate, volume;

  /// The way of an enemy that is hit.
  final double push;
}

/// The values of the swing without stamina.
final class TiredValues {
  TiredValues(ValueMap v)
    : swing = SwingClip(v.part('swing'), rateOf: 1),
      cooldown = v.number('cooldown', 2),
      harm = v.number('harm', 0.4),
      idle = v.text('idle') {
    v.check();
  }
  final SwingClip swing;
  final double cooldown, harm;

  /// The clip in which a tired body stands.
  final String idle;
}

/// The values of the stamina in points.
final class StaminaValues {
  StaminaValues(ValueMap v)
    : most = v.number('most', 100),
      swing = v.number('swing', 7),
      weak = v.number('weak', 10),
      sprint = v.number('sprint', 4),
      free = v.number('free', 0),
      dodge = v.number('dodge', 12),
      answer = v.number('answer', 12),
      jump = v.number('jump', 3),
      block = v.number('block', 10),
      draw = v.number('draw', 10),
      wait = v.number('wait', 0.35),
      slow = v.number('slow', 0),
      run = v.number('run', 1),
      back = v.number('back', 40),
      again = v.number('again', 25),
      ownBar = v.text('bar') == 'own' {
    v.check();
  }
  final double most;

  /// The costs of a whole and of a weak swing, of a second of sprint, of a
  /// dodge, of a jump, of a blocked hit and of a second with a drawn bow.
  final double swing, weak, sprint, dodge, jump, block, draw;

  /// The cost of a dodge while a blow is on its way to the player.
  final double answer;

  /// The distance to the nearest enemy beyond which a sprint costs nothing, or 0
  /// where it always costs.
  final double free;

  /// The seconds after the last use from which it comes back, the points in a
  /// second and those at which the player is no longer tired.
  final double wait, back, again;

  /// The share of that speed at which it comes back before, after a light use: a
  /// whole swing or a dodge. The other one is that of a sprint near enemies.
  final double slow, run;

  /// Whether the screen of the mod draws the bar, for a game without one.
  final bool ownBar;
}

/// The values of a hit on the player.
final class HurtValues {
  HurtValues(ValueMap v)
    : hearts = v.number('hearts', 10),
      sound = v.text('sound'),
      noHarm = v.number('no_harm', 0.5),
      push = v.number('push', 1.1),
      hop = v.number('hop', 0),
      wait = v.number('wait', 4),
      heal = v.number('heal', 0.35),
      steps = v.number('steps', 0.35) {
    v.check();
  }

  /// The hearts with which a fight begins, or more where the game gives more.
  final double hearts;

  /// The sound event of the blow beside those of the game's chore, or empty.
  final String sound;

  /// The seconds without harm after a hit.
  final double noHarm;

  /// The way of the push and its hop.
  final double push, hop;

  /// The seconds without a hit after which the hearts come back, and the
  /// hearts in a second.
  final double wait, heal;

  /// The share of the speed that the player keeps right after a hit.
  final double steps;
}

/// The manner in which an enemy fights.
enum Manner {
  /// It comes near and strikes. While another one attacks it goes to the side
  /// or the back of the player.
  press,

  /// It keeps away and shoots from one place after another.
  shoot,

  /// It is a bomb, which goes to the player and goes off.
  blast,
}

/// The values of a kind of enemies. The game's scripts have its attack.
final class FoeValues {
  FoeValues(ValueMap v)
    : manner = switch (v.text('manner')) {
        'shoot' => Manner.shoot,
        'blast' => Manner.blast,
        _ => Manner.press,
      },
      like = v.text('like'),
      armour = ArmourValues(v.part('armour')),
      archer = ArcherValues(v.part('archer')),
      bomb = BombValues(v.part('bomb')),
      steps = StepValues(v.part('steps')),
      begin = v.number('begin', 2),
      near = v.number('near', 1.1),
      lunge = v.number('lunge', 1),
      waits = v.number('waits', 0),
      leap = LeapValues(v.part('leap')),
      crawl = CrawlValues(v.part('crawl')),
      prowl = ProwlValues(v.part('prowl')),
      hat = HatValues(v.part('hat')),
      size = v.number('size', 1),
      eager = v.number('eager', 0),
      alone = v.flag('alone'),
      hint = v.text('hint'),
      from = v.number('from', 2.4),
      to = v.number('to', 3.4),
      rows = v.flag('rows'),
      apart = v.number('apart', 2),
      between = v.number('between', 1.7),
      arc = v.angle('arc', 180),
      paces = v.number('paces', 0),
      room = v.number('room', 0),
      flat = v.flag('flat'),
      highest = v.number('highest', 9),
      flee = v.number('flee', 0),
      again = v.number('again', 1.2),
      health = v.number('health', 0),
      drops = v.number('drops', 0),
      climbs = v.number('climbs', 0),
      goesOn = v.number('goes_on', 0.5),
      gap = v.number('gap', 0),
      harm = v.number('harm', 1),
      sound = v.text('sound'),
      pretend = PretendValues(v.part('pretend')),
      stumble = v.text('stumble'),
      chore = v.text('chore'),
      role = v.text('role', 'default'),
      length = v.number('length', 0.94),
      rate = v.number('rate', 1),
      follow = v.number('follow', 0.2),
      strike = v.number('strike', 0.35),
      strikeEnd = v.number('strike_end', 0.5),
      body = v.number('body', 0.3),
      height = v.number('height', 1.9),
      arm = v.texts('arm'),
      armLonger = v.number('arm_longer', 0.2),
      wide = v.number('wide', 0.15),
      struck = SoundPick.list(v, 'struck') {
    v.check();
  }
  final Manner manner;

  /// The kind of the game that this one is like, or empty for one of the game.
  final String like;

  /// The armour that it wears, and the bow of one whose scripts have no shot.
  final ArmourValues armour;
  final ArcherValues archer;

  /// The additional sounds of a hit on it.
  final List<SoundPick> struck;
  final StepValues steps;

  /// The distance to the player at which it begins an attack, and the one to
  /// which it still comes during it.
  final double begin, near;

  /// The speed of its steps in a blow against the usual one, and the time of the
  /// attack until which it stands.
  final double lunge, waits;

  /// The leap of one that has it in place of a blow, and the thing on its head.
  final LeapValues leap;
  final HatValues hat;

  /// The body of one that crawls on many legs, and its way around the player.
  final CrawlValues crawl;
  final ProwlValues prowl;

  /// Whether its attack comes from afar.
  bool get isFar => manner == Manner.shoot || !leap.isEmpty;

  /// How much more a turn of it is worth, for one that the player shall meet
  /// before the others.
  final double eager;

  /// Whether its turns are beside those of the others and not among them.
  final bool alone;

  /// Its size against that of the model.
  final double size;

  /// The hint that comes with its first attack, or empty.
  final String hint;

  /// The distances between which it waits or shoots.
  final double from, to;

  /// Whether they wait in rows around the player, and the distance between two
  /// rows.
  final bool rows;
  final double apart;

  /// The least distance between two places of a row, and the angle of the arc
  /// around the player on which the rows are.
  final double between, arc;

  /// The share by which the speeds of single ones differ.
  final double paces;

  /// The least distance between the middles of two bodies, or 0 where they only
  /// give way.
  final double room;

  /// Whether the clip of a hit leaves the body on the ground, and the most by
  /// which the clip of the death lifts it.
  final bool flat;
  final double highest;

  /// The distance under which a shooter goes away.
  final double flee;

  /// The points of its health, or 0 for those that the game gives it.
  final double health;

  /// The height from which it falls into a fight that goes on, or 0 for one that
  /// comes on foot from where the player does not see it.
  final double drops;

  /// The height of a wall that it can climb, or 0.
  final double climbs;

  /// The seconds from a missed blow or a shot to the next attack, and those
  /// after a hit.
  final double again, goesOn;

  /// The least seconds between two attacks of this manner by any of them. It is
  /// half of that while the player is busy with another enemy.
  final double gap;

  /// The factor of the harm that the game's weapon does.
  final double harm;

  /// The sound event of the warning, or empty for none beside those of the
  /// attack's chore.
  final String sound;

  /// The chore of its attack, for an enemy whose script does not begin one by
  /// itself.
  final String chore;

  /// The name of the one in that chore whose part it plays.
  final String role;

  /// The values of its blast, for a bomb.
  final BombValues bomb;

  /// What it does while another one attacks, and the chore of its body as it is
  /// open after a parry.
  final PretendValues pretend;
  final String stumble;

  /// The seconds of the attack's chore, its speed, the seconds in it for which
  /// the enemy still turns to the player and those between which it hits.
  final double length, rate, follow, strike, strikeEnd;

  /// The width of the body to each side and its height.
  final double body, height;

  /// The joints of the arm that strikes, from the shoulder to the hand, the
  /// length past the last one and the length by which the player's body is
  /// wider for it.
  final List<String> arm;
  final double armLonger, wide;
}

/// The steps of the setting Difficulty.
final class DifficultyValues {
  DifficultyValues(ValueMap v)
    : turns = v.number('turns', 2).round(),
      gap = v.number('gap', 0.5),
      attention = v.number('attention', 0.8),
      behind = v.number('behind', 2.5),
      windup = v.number('windup', 0.45),
      harm = v.number('harm', 1),
      low = v.number('low', 0),
      lowHarm = v.number('low_harm', 1),
      more = v.number('more', 1),
      parry = v.number('parry', 0.2),
      breath = v.number('breath', 0),
      pause = v.number('pause', 1) {
    v.check();
  }

  /// The enemies that attack at the same time, and the least seconds between
  /// the beginnings of two attacks.
  final int turns;
  final double gap;

  /// The most seconds that one before the player waits, the least ones between
  /// two attacks from outside the frame, and those from the beginning of an
  /// attack to its blow.
  final double attention, behind, windup;

  /// The factors of the harm to the player and of the enemies' pauses.
  final double harm, pause;

  /// The hearts under which a blow does the factor [lowHarm] of its harm.
  final double low, lowHarm;

  /// The factor of the enemies that come beside those of the story.
  final double more;

  /// The seconds before a blow in which a guard that goes up parries it, and
  /// those after a parry or a dodge in the last moment in which no other enemy
  /// begins a blow.
  final double parry, breath;
}

/// A wave of enemies beside those of the story, or of some of those.
final class WaveValues {
  WaveValues(ValueMap v)
    : after = v.number('after', -1),
      left = v.number('left', -1).round(),
      own = [for (final n in v.texts('own')) n.toLowerCase()],
      add = [
        for (final k in v.part('add').keys) (k, v.part('add').number(k, 1)),
      ] {
    v.check();
  }

  /// It comes this many seconds after the beginning of the fight or as this many
  /// enemies are left, whichever is first, and in any case as none is. Without a
  /// value it is -1.
  final double after;
  final int left;

  /// The kinds of its enemies and their numbers.
  final List<(String, double)> add;

  /// The lower-case names of those of the story that come with it and are not
  /// there before.
  final List<String> own;
}

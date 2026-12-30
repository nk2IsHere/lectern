// The values of the friends who fight with the player.
import 'body.dart' show BodyCover;
import 'impact.dart' show SoundPick;
import 'show_values.dart';
import 'values.dart';

/// A blow of a friend.
final class FriendBlow {
  FriendBlow(ValueMap v)
    : clip = v.text('clip'),
      begin = v.number('begin', 0),
      at = v.number('at', 0.4),
      ends = v.number('ends', 0.8),
      rate = v.number('rate', 1.3),
      least = v.number('least', 0),
      reach = v.number('reach', 2),
      arrow = v.number('arrow', 0),
      wide = v.angle('wide', 50),
      most = v.number('most', 1).toInt(),
      push = v.number('push', 0.8),
      harm = v.number('harm', 1) {
    v.check();
  }
  final String clip;

  /// The time from which the clip plays, the time of the blow in it and the one
  /// from which on the body goes back to its steps, and the speed of the clip.
  final double begin, at, ends, rate;

  /// The distance to the enemy for this blow, the angle to each side, and the
  /// most enemies that it hits.
  final double least, reach, wide;
  final int most;

  /// The way over which it pushes an enemy, and its harm in whole swings of the
  /// player.
  final double push, harm;

  /// The speed of the arrow that it lets fly, or 0 for a blow of the hands.
  final double arrow;
}

/// What a friend does with the whole body beside the blows.
enum FriendAct { guard, hurt, calls, thanks, falls, rises }

/// The clip of an act, from [begin] on until it begins to end at [ends], at the
/// speed [rate].
final class ActClip {
  ActClip(ValueMap v)
    : clip = v.text('clip'),
      begin = v.number('begin', 0),
      rate = v.number('rate', 1),
      ends = v.number('ends', 99) {
    v.check();
  }
  final String clip;
  final double begin, rate, ends;
}

/// How a friend with some weapon fights.
final class FriendWay {
  FriendWay(ValueMap v, StepValues steps)
    : steps = v.has('steps') ? StepValues(v.part('steps')) : steps,
      blows = [for (final b in v.list('blows')) FriendBlow(b)],
      acts = [for (final a in FriendAct.values) ActClip(v.part(a.name))],
      stand = v.text('stand'),
      aims = v.flag('aims'),
      near = v.number('near', 1.4),
      far = v.number('far', 1.9),
      keeps = v.number('keeps', 1.1),
      from = v.number('from', 0.7),
      to = v.number('to', 1.8),
      guards = v.number('guards', 0.5) {
    v.check();
  }
  final StepValues steps;

  /// The clip in which it stands, and whether the arms keep it in the steps too.
  final String stand;
  final bool aims;
  final List<FriendBlow> blows;

  /// The clips of the acts in the order of [FriendAct].
  final List<ActClip> acts;

  /// The distance to the enemy that it fights, and the least one to any other.
  final double near, far, keeps;

  /// The seconds between two blows, and the share of the blows of enemies that it
  /// stops.
  final double from, to, guards;

  /// All clips of the whole body, first the blows and then the acts.
  late final List<BodyCover> covers = [
    for (final b in blows) (clip: b.clip, legs: false),
    for (final a in acts) (clip: a.clip, legs: false),
  ];
}

/// The values of one friend at one place.
final class FriendValues {
  FriendValues(ValueMap v, Map<String, FriendWay> ways)
    : agent = v.text('agent'),
      fights = v.texts('fights'),
      holds = [for (final n in v.texts('holds')) n.toLowerCase()],
      at = v.numbers('at', const [0, 0]),
      ring = v.number('ring', 4).toInt(),
      rings = {
        for (final k in v.part('rings').keys)
          k: v.part('rings').number(k, 0).toInt(),
      },
      way = ways[v.text('way', 'sword')],
      machine = MachineValues(v.part('machine')),
      charge = ChargeValues(v.part('charge')),
      vault = VaultValues(v.part('vault')),
      lines = {
        for (final k in v.part('says').keys)
          k: [for (final t in v.part('says').texts(k)) int.tryParse(t) ?? 0],
      } {
    final s = v.part('voices');
    attack = SoundPick.list(s, 'attack');
    hurt = SoundPick.list(s, 'hurt');
    s.check();
    v.check();
  }

  /// Its name, the fights of the place in which it is there, all of them for an
  /// empty list, the things that it holds, and the x and the z of its place.
  final String agent;
  final List<String> fights;
  final List<String> holds;
  final List<double> at;

  /// The enemies around it at the beginning, 0 for one who needs no help, and
  /// those in some of the fights of the place by their names.
  final int ring;
  final Map<String, int> rings;

  /// How it fights. Null for a way that the rules do not have.
  final FriendWay? way;

  /// Its showy act, of which it has one at most.
  final MachineValues machine;
  final ChargeValues charge;
  final VaultValues vault;

  /// The numbers of the voice lines by what they are for: `call`, `thanks`,
  /// `fights` and `warns`, and those of its show.
  final Map<String, List<int>> lines;

  /// The sounds of its blows and of the hits that it takes.
  late final List<SoundPick> attack, hurt;
}

/// The values of all friends of a fight.
final class FriendsValues {
  FriendsValues(ValueMap v, StepValues steps)
    : on = _isOn(v.flag('on')),
      hint = v.text('hint', 'Help your friends!'),
      room = v.number('room', 2.2),
      near = v.number('near', 5),
      sees = v.number('sees', 7),
      stays = v.number('stays', 11),
      share = v.number('share', 0.2),
      draws = v.number('draws', 0.33),
      each = v.number('each', 3).toInt(),
      quiet = v.number('quiet', 6),
      health = v.number('health', 5),
      heals = v.number('heals', 6),
      down = v.number('down', 5),
      every = v.number('every', 1.6),
      harm = v.number('harm', 1) {
    final h = v.part('helps');
    helpsFrom = h.number('from', 0);
    helpsEvery = h.number('every', 7);
    h.check();
    final w = v.part('ways');
    final ways = {for (final k in w.keys) k: FriendWay(w.part(k), steps)};
    all = [for (final f in v.list('all')) FriendValues(f, ways)];
    v.check();
  }

  /// Whether the fight has them. A test can say so for all places.
  final bool on;
  static bool? tried;
  static bool _isOn(bool own) => tried ?? own;

  /// The text of the hint that sends the player to them.
  final String hint;

  /// The distance that they keep to the player, the one to which they come when
  /// they have nobody to fight, the one within which they see an enemy, and the one
  /// of an enemy to the player beyond which they leave him.
  final double room, near, sees, stays;

  /// The most of the dead that are theirs, the most of the enemies who fight them,
  /// and the most who fight one of them.
  final double share, draws;
  final int each;

  /// The least seconds between two of their lines.
  final double quiet;

  /// The blows that one takes until it falls, the seconds without one after which
  /// it can take one more, and those for which it lies.
  final double health, heals, down;

  /// The least seconds between two blows at one of them, and the factor of the harm
  /// to the player in a fight with them.
  final double every, harm;

  /// The seconds of the fight after which one in need beats one of its ring now
  /// and then, 0 for never, and the least seconds from one to the next.
  late final double helpsFrom, helpsEvery;
  late final List<FriendValues> all;
}

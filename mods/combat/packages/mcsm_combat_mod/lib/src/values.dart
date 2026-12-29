// The values of the fights from the mod's files in fights/. Each has a
// default, so that a file lists only what it changes.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart' show FollowValues;
import 'package:yaml/yaml.dart';

const _rad = math.pi / 180;

/// The keys of a part of a values file. [notes] gets a line for each key that
/// nothing reads and for each value of another kind.
final class ValueMap {
  ValueMap(this._maps, this._path, this.notes);

  /// The part of [files], of which a later one counts before an earlier one.
  factory ValueMap.of(List<Object?> files, List<String> notes) => ValueMap(
    [
      for (final f in files.reversed)
        if (f is Map) f,
    ],
    '',
    notes,
  );

  final List<Map> _maps;
  final String _path;
  final List<String> notes;
  final _read = <String>{};

  Object? _get(String key) {
    _read.add(key);
    for (final m in _maps) {
      if (m.containsKey(key)) return m[key];
    }
    return null;
  }

  double number(String key, double otherwise) {
    final v = _get(key);
    if (v == null) return otherwise;
    if (v is num) return v.toDouble();
    notes.add('$_path$key is not a number');
    return otherwise;
  }

  /// An angle, in degrees in the file and in radians here.
  double angle(String key, double otherwise) => number(key, otherwise) * _rad;

  bool flag(String key) => _get(key) == true;

  String text(String key, [String otherwise = '']) => switch (_get(key)) {
    final String s => s,
    _ => otherwise,
  };

  ValueMap part(String key) {
    _read.add(key);
    return ValueMap(
      [
        for (final m in _maps)
          if (m[key] case final Map p) p,
      ],
      '$_path$key.',
      notes,
    );
  }

  /// The names of the parts in all files, in the order of the first file.
  Set<String> get keys => {
    for (final m in _maps.reversed)
      for (final k in m.keys) '$k',
  };

  /// The parts of the list [key], of the last file that has it.
  List<ValueMap> list(String key) => [
    if (_get(key) case final List l)
      for (final (i, e) in l.indexed)
        if (e is Map) ValueMap([e], '$_path$key ${i + 1}: ', notes),
  ];

  /// Notes the keys that nothing read.
  void check() {
    for (final m in _maps) {
      for (final k in m.keys) {
        if (!_read.contains(k)) notes.add('$_path$k is no value of the mod');
      }
    }
  }
}

/// A clip of the steps and the values of its cycle.
final class StepClip {
  StepClip(ValueMap v)
    : clip = v.text('clip'),
      arms = v.text('arms', v.text('clip')),
      back = v.flag('back'),
      at = v.number('at', 2),
      stride = v.number('stride', 1),
      cycle = v.number('cycle', 0.5),
      cycles = v.number('cycles', 1).round(),
      middle = v.number('middle', 0) {
    v.check();
  }

  /// The clip without its extension, and the one of the trunk and the arms. An
  /// empty one leaves them as they stand.
  final String clip, arms;

  /// True for a clip of steps backwards.
  final bool back;

  /// The speed for which the clip counts alone.
  final double at;

  /// The way of one cycle and its time in the clip.
  final double stride, cycle;

  /// The cycles in the clip, whose steps are not quite the same.
  final int cycles;

  /// The share of the cycle at which the left foot stands under the body.
  final double middle;
}

/// The values of the steps.
final class StepValues {
  StepValues(ValueMap v)
    : walk = v.number('walk', 4.3),
      sprint = v.number('sprint', 5.6),
      back = v.number('back', 3.6),
      backward = v.angle('backward', 112),
      start = v.number('start', 0.09),
      stop = v.number('stop', 0.07),
      turn = v.number('turn', 0.08),
      twist = v.angle('twist', 65),
      stand = v.angle('stand', 50),
      clips = [for (final c in v.list('clips')) StepClip(c)] {
    v.check();
  }

  final double walk, sprint, back, backward, start, stop, turn, twist, stand;
  final List<StepClip> clips;
}

/// A swing of the sword, a chore of the game that plays on the upper body.
final class SwingClip {
  SwingClip(ValueMap v)
    : chore = v.text('chore'),
      rate = v.number('rate', 1),
      strike = v.number('hit', 0.17) / v.number('rate', 1) {
    v.check();
  }
  final String chore;

  /// The speed of the chore.
  final double rate;

  /// The seconds from the begin of the swing to its hit.
  final double strike;
}

/// The values of the sword.
final class SwordValues {
  SwordValues(ValueMap v)
    : cooldown = v.number('cooldown', 0.625),
      least = v.number('least', 0.2),
      early = v.number('early', 0.15),
      again = v.number('again', 0.25),
      reach = v.number('reach', 3),
      cone = v.angle('cone', 60),
      push = v.number('push', 1.4),
      sprintPush = v.number('sprint_push', 2.8),
      sweep = v.number('sweep', 0.25),
      sweepAround = v.number('sweep_around', 1.4),
      hop = v.number('hop', 0.2),
      noHarm = v.number('no_harm', 0.5),
      stagger = v.number('stagger', 0.45),
      swings = [for (final c in v.list('swings')) SwingClip(c)] {
    v.check();
  }

  /// The seconds from a swing to the next one with its whole harm, the harm of
  /// a swing without any charge, the seconds before the end of the cooldown in
  /// which a press waits for it and the least time between two swings.
  final double cooldown, least, early, again;

  /// The reach from the player's middle to that of an enemy, and the angle to
  /// each side of the aim.
  final double reach, cone;

  /// The way of an enemy that is hit, also by a hit in a sprint, and the height
  /// of its hop.
  final double push, sprintPush, hop;

  /// The harm of a full swing to the others within [sweepAround] of the one
  /// that it hits.
  final double sweep, sweepAround;

  /// The seconds in which a hit enemy takes no harm, and those without a step.
  final double noHarm, stagger;
  final List<SwingClip> swings;
}

/// The values of a hit on the player.
final class HurtValues {
  HurtValues(ValueMap v)
    : noHarm = v.number('no_harm', 0.5),
      push = v.number('push', 1.1),
      hop = v.number('hop', 0),
      wait = v.number('wait', 4),
      heal = v.number('heal', 0.35),
      steps = v.number('steps', 0.35) {
    v.check();
  }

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
  /// It comes near and strikes. Without a turn it goes around the player.
  press,

  /// It keeps away and shoots from one place after another.
  shoot,
}

/// The values of a kind of enemies. The game's scripts have its attack.
final class FoeValues {
  FoeValues(ValueMap v)
    : manner = v.text('manner') == 'shoot' ? Manner.shoot : Manner.press,
      steps = StepValues(v.part('steps')),
      near = v.number('near', 1.3),
      from = v.number('from', 3),
      to = v.number('to', 4.5),
      flee = v.number('flee', 0),
      pause = v.number('pause', 1.4),
      length = v.number('length', 0.94),
      rate = v.number('rate', 1),
      follow = v.number('follow', 0.2),
      strike = v.number('strike', 0.35) {
    v.check();
  }
  final Manner manner;
  final StepValues steps;

  /// The distance to the player at which it strikes, and those between which it
  /// waits or shoots.
  final double near, from, to;

  /// The distance under which a shooter goes away.
  final double flee;

  /// The seconds between two of its attacks.
  final double pause;

  /// The seconds of the attack's chore, its speed, the seconds in it for which
  /// the enemy still turns to the player and the one at which it hits.
  final double length, rate, follow, strike;
}

/// The steps of the setting Difficulty.
final class DifficultyValues {
  DifficultyValues(ValueMap v, {this.turnsOf = 2})
    : turns = v.number('turns', turnsOf).round(),
      harm = v.number('harm', 1),
      pause = v.number('pause', 1) {
    v.check();
  }
  final double turnsOf;

  /// The enemies that attack at the same time.
  final int turns;

  /// The factors of the harm to the player and of the enemies' pauses.
  final double harm, pause;
}

/// The values of the player's look.
final class LookValues {
  LookValues(ValueMap v)
    : mouse = v.angle('mouse', 180),
      stick = v.angle('stick', 210),
      up = v.angle('up', 35),
      down = v.angle('down', 55) {
    v.check();
  }
  final double mouse, stick, up, down;
}

/// A view of the camera.
final class ViewValues {
  ViewValues(ValueMap v, double distance, double height, double aside)
    : distance = v.number('distance', distance),
      height = v.number('height', height),
      aside = v.number('aside', aside) {
    v.check();
  }
  final double distance, height, aside;
}

/// The values of the camera.
final class CameraValues {
  CameraValues(ValueMap v)
    : change = v.number('change', 0.4),
      follow = v.number('follow', 0.08),
      back = v.number('back', 0.45),
      wall = v.number('wall', 1),
      closeAt = v.number('close_at', 3),
      groupIn = v.number('group_in', 10) {
    final views = v.part('views');
    usual = ViewValues(views.part('usual'), 4.3, 2.3, 0.95);
    close = ViewValues(views.part('close'), 2.7, 1.95, 0.9);
    group = ViewValues(views.part('group'), 5.5, 3, 0.6);
    crowd = ViewValues(views.part('crowd'), 7, 4.6, 0.6);
    views.check();
    v.check();
  }
  final double change, follow, back, wall;

  /// The distance of an enemy for the close view, and the one within which the
  /// enemies count for the views of a group.
  final double closeAt, groupIn;
  late final ViewValues usual, close, group, crowd;

  FollowValues followOf(LookValues look) => FollowValues(
    up: -look.up,
    down: look.down,
    change: change,
    follow: follow,
    back: back,
  );
}

/// The rules of one place with a fight.
final class FightValues {
  FightValues(ValueMap v)
    : scene = v.text('scene').toLowerCase(),
      cameraAgent = v.text('camera', 'cam_combat'),
      steps = StepValues(v.part('steps')),
      look = LookValues(v.part('look')),
      sword = SwordValues(v.part('sword')),
      hurt = HurtValues(v.part('hurt')),
      difficulties = {
        for (final d in const ['easy', 'normal', 'hard'])
          d: DifficultyValues(v.part('difficulty').part(d)),
      },
      foes = {
        for (final k in v.part('enemies').keys)
          k: FoeValues(v.part('enemies').part(k)),
      } {
    camera = CameraValues(
      ValueMap(
        [
          for (final m in v._maps)
            if (m['camera'] case final Map c) c,
        ],
        'camera.',
        v.notes,
      ),
    );
    v.check();
  }

  /// The scene in lower case and without its extension.
  final String scene;

  /// The camera of the fight.
  final String cameraAgent;
  final StepValues steps;
  final LookValues look;
  final SwordValues sword;
  final HurtValues hurt;

  /// The steps of the setting by their names in lower case.
  final Map<String, DifficultyValues> difficulties;

  /// The kinds of enemies by the function of the game that starts them.
  final Map<String, FoeValues> foes;
  late final CameraValues camera;

  // alloc-cold: once per session
  /// Reads the fights of [episode], a list of places, over the rules [rules].
  /// Both are texts in YAML, and [notes] gets their mistakes.
  static List<FightValues> read(
    String rules,
    String episode,
    List<String> notes,
  ) {
    final Object? base, places;
    try {
      base = loadYaml(rules);
      places = loadYaml(episode);
    } on YamlException catch (e) {
      notes.add(
        'a mistake in line ${(e.span?.start.line ?? 0) + 1}: '
        '${e.message}',
      );
      return const [];
    }
    return [
      if (places is List)
        for (final p in places) FightValues(ValueMap.of([base, p], notes)),
    ];
  }
}

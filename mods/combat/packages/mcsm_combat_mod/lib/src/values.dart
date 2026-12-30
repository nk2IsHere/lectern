// The values of the fights from the mod's files in fights/. Each has a
// default, so that a file lists only what it changes.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart' show FollowValues;
import 'package:yaml/yaml.dart';

import 'beside.dart' show BesideValues;
import 'block_values.dart';
import 'bodies.dart';
import 'dodge_values.dart';
import 'effects.dart';
import 'friend_values.dart' show FriendsValues;
import 'guests.dart' show GuestValues;
import 'hints.dart';
import 'hunt.dart' show HuntValues;
import 'impact.dart' show ImpactValues;
import 'lens.dart';
import 'names.dart';
import 'others.dart' show OthersValues;
import 'parry.dart';
import 'place.dart';
import 'pull.dart';
import 'thrown.dart' show ThrownValues;
import 'values_fight.dart';
import 'values_hold.dart';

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

  bool has(String key) => _get(key) != null;

  /// The pairs of numbers in the list [key].
  List<List<double>> points(String key) {
    final v = _get(key);
    if (v == null) return const [];
    if (v is List &&
        v.every(
          (p) => p is List && p.length == 2 && p.every((e) => e is num),
        )) {
      return [
        for (final p in v) [for (final e in p as List) (e as num).toDouble()],
      ];
    }
    notes.add('$_path$key is not a list of pairs of numbers');
    return const [];
  }

  /// As many numbers as [otherwise] has.
  List<double> numbers(String key, List<double> otherwise) {
    final v = _get(key);
    if (v == null) return otherwise;
    if (v is List && v.length == otherwise.length && v.every((e) => e is num)) {
      return [for (final e in v) (e as num).toDouble()];
    }
    notes.add('$_path$key is not a list of ${otherwise.length} numbers');
    return otherwise;
  }

  List<String> texts(String key) => [
    if (_get(key) case final List l)
      for (final e in l) '$e',
  ];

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

  /// The part [key]. What it does not have itself is that of the part which its
  /// text `like` names.
  ValueMap partLike(String key) {
    final own = part(key), base = own.text('like');
    if (base.isEmpty) return own;
    return ValueMap([...own._maps, ...part(base)._maps], '$_path$key.', notes);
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
      turned = v.flag('turned'),
      at = v.number('at', 2),
      stride = v.number('stride', 1),
      cycle = v.number('cycle', 0.5),
      cycles = v.number('cycles', 1).round(),
      middle = v.number('middle', 0),
      lean = v.angle('lean', 0) {
    v.check();
  }

  /// The clip without its extension, and the one of the trunk and the arms. An
  /// empty one leaves them as they stand.
  final String clip, arms;

  /// True for a clip of steps backwards.
  final bool back;

  /// Whether the clip runs from its end to its start, thus steps forward carry
  /// the body backwards.
  final bool turned;

  /// The speed for which the clip counts alone.
  final double at;

  /// The way of one cycle and its time in the clip.
  final double stride, cycle;

  /// The cycles in the clip, whose steps are not quite the same.
  final int cycles;

  /// The share of the cycle at which the left foot stands under the body.
  final double middle;

  /// The lean of the hips to the way.
  final double lean;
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
      leanAside = v.number('lean_aside', 0.35),
      arm = v.number('arm', 0),
      standClip = v.text('stand_clip'),
      sideAhead = v.flag('side_ahead'),
      clips = [for (final c in v.list('clips')) StepClip(c)] {
    v.check();
  }

  final double walk, sprint, back, backward, start, stop, turn, twist, stand;

  /// The share of the lean that stays in steps to the side of the look.
  final double leanAside;

  /// The turn of the right arm for each part of a turn that the trunk does not
  /// take back, as the weapon would else be hidden behind it.
  final double arm;

  /// The clip of the stand, whose hips the swings start from.
  final String standClip;

  /// Whether the trunk keeps the pose of [standClip] over the steps, which has
  /// one side ahead, as with a bow.
  final bool sideAhead;
  final List<StepClip> clips;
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

/// A file of fights in YAML and its name in the folder of the mod.
typedef FightFile = ({String name, String text});

/// The values of the view of a low enemy, which a camera behind the player would
/// have under the arms and at the edge of the frame.
final class LowValues {
  LowValues(ValueMap v)
    : body = v.number('body', 0.9),
      grown = v.number('grown', 1.5),
      near = v.number('near', 4),
      far = v.number('far', 6),
      dips = v.angle('dips', 0),
      up = v.number('up', 0),
      back = v.number('back', 0),
      aside = v.number('aside', 0),
      time = v.number('time', 0.35) {
    v.check();
  }

  /// The height of a body that gets the whole of it, and that from which on there
  /// is none of it.
  final double body, grown;

  /// The distances to the player up to which an enemy counts whole and from which
  /// on it does not count.
  final double near, far;

  /// How far the camera looks down and goes around the player for it, and how much
  /// it goes up, back and farther to its side.
  final double dips, up, back, aside;

  /// The time of most of the change.
  final double time;
}

/// The values of the camera.
final class CameraValues {
  CameraValues(ValueMap v)
    : change = v.number('change', 0.4),
      follow = v.number('follow', 0.08),
      back = v.number('back', 0.45),
      wall = v.number('wall', 1),
      lens = v.number('lens', 60),
      sharp = v.flag('sharp'),
      near = v.number('near', 1.8),
      clip = v.number('clip', 1.3),
      clear = v.number('clear', 0),
      clearNear = v.number('clear_near', 0),
      waits = v.number('waits', 0.5),
      nearer = v.number('nearer', 4),
      farther = v.number('farther', 2),
      closeAt = v.number('close_at', 3),
      groupIn = v.number('group_in', 10),
      asks = v.number('asks', 0.6),
      run = v.number('run', 0.07),
      pull = PullValues(v.part('pull')) {
    final crowds = v.part('crowd'), shoulder = v.part('shoulder');
    final behind = v.part('behind'), dodge = v.part('dodge');
    crowdIn = crowds.number('in', 4);
    crowdBack = crowds.number('back', 0.8);
    crowdUp = crowds.number('up', 0.35);
    shoulderAfter = shoulder.number('after', 0.5);
    shoulderStays = shoulder.number('stays', 2.5);
    behindAfter = behind.number('after', 1.5);
    behindSpeed = behind.angle('speed', 50);
    behindFrom = behind.number('from', 8);
    dodgeBack = dodge.number('back', 0.4);
    later = dodge.number('later', 0.1);
    dodgeIn = dodge.number('in', 0.08);
    dodgeOut = dodge.number('out', 0.35);
    low = LowValues(v.part('low'));
    for (final p in [crowds, shoulder, behind, dodge]) {
      p.check();
    }
    final views = v.part('views');
    usual = ViewValues(views.part('usual'), 4.3, 2.3, 0.95);
    close = ViewValues(views.part('close'), 2.7, 1.95, 0.9);
    group = ViewValues(views.part('group'), 5.5, 3, 0.6);
    crowd = ViewValues(views.part('crowd'), 7, 4.6, 0.6);
    bow = ViewValues(views.part('bow'), 2.2, 1.8, 0.8);
    views.check();
    v.check();
  }
  final double change, follow, back, wall;

  /// The field of view as the game counts it.
  final double lens;

  /// Whether the game's blur of this camera is off.
  final bool sharp;

  /// The least distance to the head. With less room behind the camera goes up.
  final double near;

  /// The distance from the camera at which the frame begins, 0 for the game's own.
  final double clip;

  /// The radius at the player of the way that leaves leave clear, 0 for none.
  final double clear;

  /// The share of the way to the player on which there are no leaves in the whole
  /// frame, 0 for none.
  final double clearNear;

  /// The seconds of free room before the camera goes back, and the most metres in a
  /// second by which it comes nearer and goes farther away.
  final double waits, nearer, farther;

  /// The distance of an enemy for the close view, and the one within which the
  /// enemies count for the views of a group.
  final double closeAt, groupIn;
  late final ViewValues usual, close, group, crowd, bow;

  /// The seconds for which another view has to be wanted.
  final double asks;

  /// The share by which a sprint widens the view.
  final double run;

  /// The distance within which each enemy but the first moves the camera back
  /// and up, by these ways at most.
  late final double crowdIn, crowdBack, crowdUp;

  /// The seconds for which somebody covers the goal until the camera goes over to
  /// the other shoulder, and those for which it stays there at least.
  late final double shoulderAfter, shoulderStays;

  /// The view of an enemy that is lower than the player.
  late final LowValues low;

  /// The seconds without a look by the stick after which the camera goes behind a
  /// walking player, its speed, and the distance of an enemy that keeps it.
  late final double behindAfter, behindSpeed, behindFrom;

  /// The way back for a dodge, the seconds by which the camera comes after one to
  /// a side later, and those in which it goes there and comes again.
  late final double dodgeBack, later, dodgeIn, dodgeOut;

  /// The turn to the enemy that the player fights.
  final PullValues pull;

  FollowValues followOf(LookValues look) => FollowValues(
    up: -look.up,
    down: look.down,
    change: change,
    follow: follow,
    back: back,
    near: near,
    clip: clip,
    waits: waits,
    nearer: nearer,
    farther: farther,
    half: Lens.halfOf(lens),
  );
}

/// The values of the scene's blocks around a fight.
final class SpaceValues {
  SpaceValues(ValueMap v)
    : around = v.number('around', 35),
      leave = [for (final n in v.texts('leave')) n.toLowerCase()],
      take = [for (final n in v.texts('take')) n.toLowerCase()],
      thin = [for (final n in v.texts('thin')) n.toLowerCase()] {
    v.check();
  }

  /// The way to each side of the player that is cut in a scene without walk
  /// boxes.
  final double around;

  /// The beginnings of the names of agents that are not in it, and those of
  /// agents that are in it although the scene hides or moves them.
  final List<String> leave, take;

  /// The beginnings of the names of things through which the camera goes, such as
  /// a tree. One before the player gets a veil. Bodies go around them.
  final List<String> thin;
}

/// The rules of one place with a fight.
final class FightValues {
  FightValues(ValueMap v)
    : scene = v.text('scene').toLowerCase(),
      cameraAgent = v.text('camera', 'cam_combat'),
      names = GameNames(v.part('names')),
      place = PlaceValues(v),
      steps = StepValues(v.part('steps')),
      look = LookValues(v.part('look')),
      bodies = BodiesValues(v.part('bodies')),
      space = SpaceValues(v.part('space')),
      others = OthersValues(v.part('others')),
      sword = SwordValues(v.part('sword')),
      stamina = StaminaValues(v.part('stamina')),
      jump = JumpValues(v.part('jump')),
      shield = ShieldValues(v.part('shield')),
      bow = BowValues(v.part('bow')),
      dodge = DodgeValues(v.part('dodge')),
      thrown = ThrownValues(v.part('thrown')),
      parry = ParryValues(v.part('parry')),
      arrows = ArrowValues(v.part('arrows')),
      blocks = BlockValues(v.part('blocks')),
      holds = v.texts('holds'),
      signs = v.number('signs', 1).clamp(0, 2),
      effects = EffectValues(v.part('effects')),
      hints = HintValues(v.part('hints')),
      impact = ImpactValues(v.part('impact')),
      hurt = HurtValues(v.part('hurt')),
      difficulties = {
        for (final d in const ['easy', 'normal', 'hard'])
          d: DifficultyValues(v.part('difficulty').part(d)),
      },
      foes = {
        for (final k in v.part('enemies').keys)
          k: FoeValues(v.part('enemies').partLike(k)),
      },
      beside = [for (final b in v.list('beside')) BesideValues(b)],
      hunted = HuntValues(v.part('hunted')),
      guests = [
        for (final k in v.part('guests').keys)
          GuestValues(k, v.part('guests').part(k)),
      ],
      more = {
        for (final k in v.part('more').keys)
          k: [for (final w in v.part('more').list(k)) WaveValues(w)],
      } {
    camera = CameraValues(
      ValueMap(
        [
          // A place has the name of its camera there, thus it changes the values of
          // the camera by its part `view`.
          ...v.part('view')._maps,
          for (final m in v._maps)
            if (m['camera'] case final Map c) c,
        ],
        'camera.',
        v.notes,
      ),
    );
    friends = FriendsValues(v.part('friends'), steps);
    v.check();
  }

  /// The scene in lower case and without its extension.
  final String scene;

  /// The camera of the fight.
  final String cameraAgent;

  /// The game's names for the properties of the fight.
  final GameNames names;

  /// The start, the limits and the end of the fight in its place.
  final PlaceValues place;
  final StepValues steps;
  final LookValues look;
  final BodiesValues bodies;
  final SpaceValues space;
  final OthersValues others;
  final SwordValues sword;
  final StaminaValues stamina;
  final JumpValues jump;
  final ShieldValues shield;
  final BowValues bow;
  final DodgeValues dodge;

  /// What a blast does to the player.
  final ThrownValues thrown;
  final ParryValues parry;
  final ArrowValues arrows;

  /// What the player builds with.
  final BlockValues blocks;

  /// The strength of the signs of an attack on the screen, 0 for none and at most 2.
  final double signs;
  final EffectValues effects;
  final HintValues hints;
  final ImpactValues impact;

  /// What the player has beside the sword, `shield` and `bow`.
  final List<String> holds;
  final HurtValues hurt;

  /// The steps of the setting by their names in lower case.
  final Map<String, DifficultyValues> difficulties;

  /// The kinds of enemies by the function of the game that starts them, or by a
  /// name of the mod's own for a kind that is like another one.
  final Map<String, FoeValues> foes;

  /// The friends who fight with the player.
  late final FriendsValues friends;

  /// The characters who stay beside the fight.
  final List<BesideValues> beside;

  /// The moment in which an enemy goes for one of them.
  final HuntValues hunted;

  /// The enemies of other kinds that come now and then.
  final List<GuestValues> guests;

  /// The waves of the fights in this place, by the dialog that the game runs as
  /// the player loses one.
  final Map<String, List<WaveValues>> more;
  late final CameraValues camera;

  // alloc-cold: once per session
  /// Reads the fights of [episode], a list of places, over the [rules], of which
  /// a later one counts before an earlier one. All are files in YAML, and
  /// [notes] gets their mistakes. A file that YAML refuses leaves no fight.
  static List<FightValues> read(
    List<FightFile> rules,
    FightFile episode,
    List<String> notes,
  ) {
    var good = true;
    Object? parse(FightFile f) {
      try {
        return loadYaml(f.text);
      } on YamlException catch (e) {
        good = false;
        notes.add('${_mistakeIn(f.name, e)} This episode has no free fight.');
        return null;
      }
    }

    final base = [for (final r in rules) parse(r)], places = parse(episode);
    if (!good) return const [];
    return [
      if (places is List)
        for (final p in places) FightValues(ValueMap.of([...base, p], notes)),
    ];
  }

  /// What [e] says about the file [name]. A part that stands twice is easy to
  /// miss in a long file, thus it has words of its own.
  static String _mistakeIn(String name, YamlException e) {
    final line = (e.span?.start.line ?? 0) + 1;
    return e.message.startsWith('Duplicate mapping key')
        ? '$name has "${e.span?.text}" twice, the second time in line $line. '
              'Put both parts together.'
        : '$name has a mistake in line $line: ${e.message}';
  }
}

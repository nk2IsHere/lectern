// A fight that runs. It moves the player by the input, turns the camera and
// gives the bodies their places in each frame.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'attack.dart';
import 'beside.dart';
import 'blast.dart';
import 'blocks.dart';
import 'bodies.dart';
import 'body.dart';
import 'bomb.dart' show BombValues;
import 'bridge.dart';
import 'controls.dart';
import 'dodge.dart';
import 'effects.dart';
import 'enemies.dart';
import 'feet.dart';
import 'fight_camera.dart';
import 'foe.dart';
import 'friends.dart';
import 'gait.dart';
import 'ground.dart';
import 'hands.dart';
import 'hints.dart';
import 'impact.dart';
import 'jump.dart';
import 'lens.dart';
import 'machine.dart';
import 'names.dart';
import 'options.dart';
import 'others.dart';
import 'parry.dart';
import 'part_chores.dart';
import 'push.dart';
import 'space_ground.dart';
import 'stage.dart';
import 'stamina.dart';
import 'target.dart';
import 'thrown.dart';
import 'values.dart';
import 'values_fight.dart';
import 'veil.dart';

final _health = symbolOfLua('Health - Current');
final _colour = symbolOfLua('Render Diffuse Color');

/// What a fight tells the game's scripts.
abstract interface class FightTells {
  /// The player hit an enemy. The game plays the hit and the death.
  void hit(FoeHit hit);

  /// An enemy begins its attack.
  void attacks(Foe foe);

  /// An enemy begins an attack that it breaks off.
  void feints(Foe foe);

  /// The blow of an enemy got to the player.
  void reached(Foe foe);

  /// An enemy stands open after a parry or a dodge.
  void opened(Foe foe);

  /// Whether the player does [what] for the first time in the game.
  bool isNew(String what);

  /// The armour of an enemy breaks.
  void breaks(Foe foe);

  /// Another enemy of [kind] comes to [x], [y], [z], with [health] or that of
  /// the game for 0.
  void comes(String kind, double x, double y, double z, {double health = 0});

  /// The fuse of a bomb begins to burn.
  void lights(Foe foe);

  /// A bomb goes off, and the blast of one does [harm] in whole swings to an
  /// enemy. One with the values [bomb] can also be a thing at [x], [y], [z].
  void bursts(Foe foe);
  void explodes(BombValues bomb, double x, double y, double z);
  void blasted(Foe foe, double harm);

  /// A friend of the player hits an enemy with [harm] in whole swings. The hit
  /// [stops] its attack. Returns whether the enemy died.
  bool strikes(Foe foe, double harm, {required bool stops});

  /// All the enemies that came beside those of the story are dead, or as many as
  /// the goal of the place asks for.
  void cleared();

  /// A sound event plays, or none for an empty name.
  void sound(String event, double volume);
}

/// The fight of [player] at a place with [values].
final class Fight implements Solid {
  Fight(
    this.values,
    this.player,
    Agent view,
    this.tells, {
    required int seed,
    required this.spaces,
    this.options = const FightOptions(),
    this.name = '',
  }) : _seed = seed,
       signs = options.signs ? values.signs : 0,
       setting =
           values.difficulties[options.difficulty] ??
           values.difficulties['normal']!,
       stage = Stage(
         values.place,
         values.place.goal.dead[options.difficulty] ?? 0,
         sharp: values.camera.sharp,
       ),
       gait = Gait(values.steps),
       stamina = Stamina(values.stamina) {
    camera = FightCamera(this, view);
    body = BodyLayers(
      gait,
      swings: [...values.sword.swings, values.sword.tired.swing],
      stances: [
        Stance(values.sword.tired.idle),
        Stance(values.bow.low),
        Stance(values.bow.aim, turn: values.bow.turn),
      ],
      jumps: true,
      covers: [
        for (final m in values.dodge.moves) (clip: m.clip, legs: m.legs),
        (clip: values.thrown.fall.clip, legs: false),
        (clip: values.thrown.rise.clip, legs: false),
      ],
    );
    controls.taps = options.taps;
    friends = Friends(this, values.friends, _seed ^ 0x3c6ef372);
    for (final b in beside) {
      if (b.hunt case final h?) enemies.targets.add(h);
    }
    blocks = Blocks(this);
  }

  final FightValues values;
  final FightOptions options;
  final int _seed;

  /// The strength of the signs of an attack on the screen.
  final double signs;

  /// The dialog that the game runs as the player loses the fight, by which the
  /// values know it.
  final String name;

  /// The values of the player's setting.
  final DifficultyValues setting;

  /// The enemies, and the fight as they see it.
  late final enemies = Enemies(this, _seed);
  List<Foe> get foes => enemies.all;
  FoeView get eyes => enemies.view;
  final Agent player;

  late final FightCamera camera;
  Agent get view => camera.agent;
  FollowCamera get follow => camera.follow;
  Lens get lens => camera.lens;

  final FightTells tells;

  final Gait gait;
  final Stamina stamina;
  late final attack = Attack(this);
  late final impact = Impact(this, _seed);

  late final blasts = Blasts(this, _seed);

  /// The values of the bombs that can come into the fight.
  BlastValues? get _bombs {
    for (final g in values.guests) {
      final v = values.foes[g.kind];
      if (v != null && v.manner == Manner.blast) return v.bomb.blast;
    }
    return null;
  }

  /// The friends who fight along.
  late final Friends friends;

  /// Those who are with the player and do not fight.
  late final beside = [
    for (final (i, b) in values.beside.indexed) Beside(this, b, _seed + i + 1),
  ];
  late final jump = Jump(values.jump);
  late final hands = Hands(this);
  late final dodge = Dodge(this);
  late final thrown = Thrown(this);

  /// The figures of the scene without a part.
  late final others = Others(this);

  /// The enemy that has a mark, as it hunts somebody who needs help, or null.
  Foe? get marked {
    for (var i = 0; i < beside.length; i++) {
      final h = beside[i].hunt;
      if (h != null && h.isOn) return h.hunter;
    }
    return null;
  }

  /// Whether something else than the keys moves the player, who then makes no
  /// step and no swing.
  bool get isMoved => dodge.moves || thrown.holds;

  /// Whether nothing can harm the player.
  bool get isSafe => dodge.isSafe || thrown.isSafe;
  late final parry = Parry(this);
  late final openings = Openings(this);

  /// The critical hits so far and the place of the last one.
  int criticals = 0;
  double critX = 0, critY = 0, critZ = 0;

  /// The place where the blade last bounced off, and the seconds since then.
  double clankX = 0, clankY = 0, clankZ = 0, sinceClank = 9;
  late final BodyLayers body;
  final controls = FightControls();
  final veils = Veils();
  final Stage stage;
  GameNames get _names => values.names;

  /// What the player has done right at least once, by the names of the hints.
  final did = <String>{};

  /// The hints of the keys. One of a thing that the player lacks is left out.
  late final hints = Hints(
    values.hints,
    name,
    (n) {
      final things = values.holds;
      return switch (n) {
        'guard' => things.contains('shield'),
        'bow' => things.contains('bow'),
        'blocks' => blocks.isOn,
        _ => true,
      };
    },
    suits: (n) => switch (n) {
      'guard' || 'parry' || 'archer' => hands.slot == Hands.sword,
      'build' => hands.blocksOut,
      _ => true,
    },
  );
  late final effects = Effects(values.effects);

  /// The place of the player and the speed over the ground.
  final feet = Feet();
  @override
  double get x => feet.x;
  @override
  double get y => feet.y;
  @override
  double get z => feet.z;
  @override
  double get scale => 1;
  @override
  final shape = BodyShape();
  late final bodies = Bodies(this);

  @override
  void shifts(Ground ground, double dx, double dz) =>
      feet.move(ground, dx, dz, 0);

  @override
  void stands(GameSession s) => _stand();

  double vx = 0, vz = 0;

  /// The speed of the steps, also of the one of a swing.
  double _gx = 0, _gz = 0;

  /// The speed that the input asks for.
  double _wants = 0;

  /// Whether the player runs, until the way forward ends.
  bool sprinting = false;

  /// The time since the last press of the way forward, whose second press runs.
  double _sinceForward = 9;
  bool _forward = false;

  /// The push of the last hit on the player and the seconds since it.
  final push = Push();
  double sinceHurt = 99;

  /// The seconds in which a held key does not run again after a hit in a sprint.
  double _spent = 0;

  /// The game's own factor on the player's speed as the fight began, which an
  /// arrow of a stray lowers for a while.
  double _factor = 1;

  /// The player's hearts and the most that there were in the fight.
  double hearts = 0, most = 0;

  /// The hits of the sword so far.
  int hits = 0;

  /// Whether the fight began at the start of its place. It goes on where a scene
  /// in its middle left everybody else.
  bool starts = true;

  /// The enemy that a swing would hit now, or null.
  Foe? target;

  /// The seconds since a half of a heart came back.
  double _healing = 0;

  /// The chores that play on a part of a body alone.
  final parts = PartChores();

  /// The blocks that the player builds with.
  late final Blocks blocks;

  Ground get ground => eyes.ground;
  bool _placed = false;

  /// The spaces of the session's scenes, what that of this one is cut from and
  /// the frames until the fight has it. It loads for that time, and each
  /// computer has it in the same frame.
  final SceneSpaces spaces;
  SpaceSet? _set;
  int _setIn = 0;
  static const _loads = 45;
  final _at = Float64List(7);

  // alloc-cold: once per fight
  /// Takes the player and the camera over, looking along [look] in radians.
  void begin(GameSession s, double look) {
    player.liveInto(_at, 0);
    feet.place(_at[0], _at[1], _at[2]);
    _place(s);
    _set = SpaceGround.setOf(
      s,
      values.space,
      s.walkBoxesOf(player.live),
      x,
      y,
      z,
      values.place.limits,
    );
    if (_set case final set?) {
      _setIn = _loads;
      _prepare(set);
    }
    gait.stand(look);
    final missing = body.start(
      s.runtime.engine,
      player.name,
      player.scene.name,
      s.animations,
    );
    for (final m in missing) {
      s.log('Free Combat: the game has no clip $m');
    }
    hands.start(s);
    // The chore of the place leaves out all that the fight moves.
    final own = [
      player.name,
      view.name,
      camera.carrier.name,
      for (final b in beside) b.values.agent,
      for (final f in friends.all) f.values.agent,
    ];
    stage.begin(s, view, own);
    others.begin(s, own);
    veils.begin(player, values.space.thin);
    effects.begin(s, player);
    eyes.crowd.begin(player);
    for (final b in beside) {
      b.begin(s);
    }
    friends.begin(s);
    if (friends.inNeed > 0) hints.asks('friends', did);
    _factor = _number(s, _names.speed, 1);
    // A fight begins with all hearts, as the time between two of them is long.
    final had = _number(s, _health, 0);
    most = hearts = math.max(values.hurt.hearts, had);
    // The game's row of hearts answers each write, also while it comes.
    if (hearts != had) s.propsOf(player.live).set(_health, hearts);
    _give(s, _names.most, values.stamina.most);
    _give(s, _names.stamina, stamina.left);
    _give(s, _names.tired, false);
    camera.begin(s, look);
  }

  // alloc-cold: once per fight and restore
  void _place(GameSession s) {
    _placed = true;
    enemies.ground = switch (s.walkBoxesOf(player.live)) {
      final b? when values.place.limits.isEmpty => WalkGround(
        b,
        margin: values.camera.wall,
      ),
      _ => OpenGround(y),
    };
  }

  // alloc-cold: once per fight and restore
  /// Lets the space of [set] load, and those of its parts for the camera.
  void _prepare(SpaceSet set) {
    spaces.prepare(set);
    if (SpaceGround.thinOf(set, values.space.thin) case final parts?) {
      spaces
        ..prepare(parts.thick)
        ..prepare(parts.thin);
    }
  }

  // alloc-cold: once per fight and restore
  /// Takes the blocks of the scene for the ground.
  void _takeSpace(GameSession s, SpaceSet set) {
    final space = spaces.take(set);
    if (space == null) return;
    final parts = SpaceGround.thinOf(set, values.space.thin);
    enemies.ground = SpaceGround(
      set,
      space,
      s.walkBoxesOf(player.live),
      limits: values.place.limits,
      thick: parts == null ? null : spaces.take(parts.thick),
      thin: parts == null ? null : spaces.take(parts.thin),
      put: blocks.takePut(),
    )..isShut = blocks.siege.wasShut;
  }

  void _jump(double dt) {
    if (controls.jump && !thrown.holds) jump.press();
    jump.update(dt, feet, may: !stamina.tired);
    final k = values.jump;
    if (jump.jumped) {
      stamina.use(values.stamina.jump);
      did.add('jump');
      tells.sound(k.sound, 0.7);
    }
    if (feet.landed > 3) {
      tells.sound(k.land, math.min(1, feet.landed / 9));
    }
  }

  /// Gives the game a value of the player, where the game has it.
  void _give(GameSession s, int key, Object value) {
    if (key != 0) s.propsOf(player.live).set(key, value);
  }

  double _number(GameSession s, int key, double otherwise) =>
      switch (s.propsOf(player.live).get(key)?.value) {
        final num n => n.toDouble(),
        _ => otherwise,
      };

  // alloc-cold: once per fight
  /// Gives the player and the camera back to the game.
  void end(GameSession s) {
    body.stop(0.15);
    hands.end(s);
    sinceHurt = 99;
    _redden(s);
    enemies.end();
    blasts.end(s);
    for (final b in beside) {
      b.end(s);
    }
    friends.end(s);
    controls.travel.release(s);
    veils.end(s);
    stage.end(s, view);
    others.end(s);
    effects.end(s, player);
    camera.end(s);
  }

  /// Set after a restore, as a snapshot does not hold the parts of the chores.
  bool _restored = false;

  /// Goes on by the frame of [s]. A paused game stands.
  void step(GameSession s) {
    final dt = s.dt * player.scene.timeScale;
    if (_restored) _again(s);
    if (!(dt > 0) || !player.alive) return;
    if (!_placed) _place(s);
    if (_setIn > 0 && --_setIn == 0) _takeSpace(s, _set!);
    controls.read(s, values.look, dt);
    camera.turn(dt);
    if (controls.trigger) press();
    if (controls.dash) dodge.dash();
    if (controls.dodge) dodge.press();
    dodge.update(dt);
    thrown.update(dt);
    sinceClank = math.min(9, sinceClank + dt);
    openings.update(dt);
    enemies.look(s);
    others.update(s, dt);
    if (stage.update(s, dt) && values.place.goal.runs.isNotEmpty) {
      tells.cleared();
    }
    _heal(s, dt);
    _redden(s);
    _tire(s, dt);
    final a = camera.aim;
    impact.update(dt);
    hints.update(dt, did);
    hands.update(s, dt);
    attack.update(s, dt, a);
    blocks.update(s, dt);
    eyes.crowd.look(y, others.isNoBody);
    _walk(s, dt);
    _jump(dt);
    target = hands.bowOut ? null : attack.choose(a);
    // In a dodge and in a fall the legs have a clip of their own.
    final goes = dodge.moves || thrown.isDown ? 0.0 : 1.0;
    gait.update(
      dt,
      _gx * goes,
      _gz * goes,
      a + attack.help,
      follow.yaw + attack.front,
      wants: _wants * goes,
      steps: feet.inAir ? 0.25 : 1,
    );
    body
      ..tuck = jump.tuck
      ..bend = jump.bend
      ..turned =
          (thrown.share > 0
              ? thrown.turned(body.yaw)
              : dodge.turned(body.yaw)) -
          body.yaw
      ..apply();
    _stand();
    hands.pose(s);
    enemies.update(s, dt);
    blasts.update(s, dt);
    for (var i = 0; i < beside.length; i++) {
      beside[i].update(s, dt);
    }
    friends.update(s, dt);
    bodies.settle(s, dt);
    hands.arrows.update(dt);
    camera.update(s, dt);
    veils.update(s, dt, this);
    effects.update(s, follow.away);
  }

  /// Gives the player's agent its place.
  void _stand() {
    final b = body, to = b.yaw + b.turned, half = to / 2;
    final sn = libm.sin(to), cs = libm.cos(to), sx = b.slideX, sz = b.slideZ;
    player.placeWorld(
      x - sx * cs - sz * sn,
      feet.shown + dodge.height + thrown.height,
      z + sx * sn - sz * cs,
      0,
      libm.sin(half),
      0,
      libm.cos(half),
    );
  }

  /// The bytes of the set and the state of the ways from a snapshot.
  Uint8List? _setBytes;
  List<double> _ways = const [];

  // alloc-cold: once per restore
  void _again(GameSession s) {
    _restored = false;
    _place(s);
    if (_setBytes case final bytes?) {
      _set = spaceSetFromBytes(
        bytes,
        folder: s.runtime.slice.root,
        rules: declaredSpaceRules(gameDeclarations()),
      );
      _setBytes = null;
      if (_setIn > 0) {
        _prepare(_set!);
      } else {
        _takeSpace(s, _set!);
        if (ground case final SpaceGround g when _ways.isNotEmpty) {
          g.restore(_ways);
        }
      }
    }
    body.restored(s.runtime.engine, player.name, s.animations);
    enemies.restored(s);
    for (final b in beside) {
      b.restored(s);
    }
    friends.restored(s);
    hands.restored(s);
    parts.again(s);
    effects.find(player);
  }

  // alloc-cold: once per fight
  /// The names and the meshes of the things that the scripts make for the fight.
  List<(String, String)> get things => [
    if (values.holds.contains('shield') && values.shield.mesh.isNotEmpty)
      ('shield', values.shield.mesh),
    if (values.holds.contains('bow'))
      for (final m in values.bow.meshes) ('bow', m),
    if (values.arrows.mesh case final m when m.isNotEmpty) ...[
      if (values.holds.contains('bow')) ('nock', m),
      for (var i = 0; i < _arrows; i++) ('arrow', m),
    ],
    if (_bombs case final k?) ...Blasts.things(k),
    ...Blocks.things(values.blocks),
    for (final g in values.guests)
      if (values.foes[g.kind]?.armour case final k? when !k.isEmpty)
        ...Blasts.shards(k),
    for (final o in friends.shows.all)
      for (final (name, mesh, _) in o.things) (name, mesh),
  ];

  /// The arrows of a fight, and those that one with a machine has beside them.
  int get _arrows => 14 + (friends.shows.all.any((o) => o is Machine) ? 16 : 0);

  // alloc-cold: once per fight
  /// The textures on the last ones of [things], those of the shows, or empty for
  /// their own.
  List<String> get textures => [
    for (final o in friends.shows.all)
      for (final (_, _, texture) in o.things) texture,
  ];

  /// The player presses the attack. With the bow the held button draws it, and one
  /// with blocks in the hand takes the sword for it.
  void press() {
    if (hands.bowOut) return;
    if (hands.blocksOut) hands.takeSword();
    attack.sword.press();
  }

  /// The factor of the harm to the player. With friends to free the fight is
  /// shorter, and a blow does more.
  double get harm =>
      setting.harm *
      (friends.all.isEmpty ? 1.0 : values.friends.harm) *
      (hearts < setting.low ? setting.lowHarm : 1.0);

  /// Whether an enemy can harm the player now.
  bool get canBeHurt => sinceHurt >= values.hurt.noHarm && !isSafe;

  /// The player is hit by [by]. False in the time without harm.
  bool struck(Agent? by) {
    if (!canBeHurt) return false;
    sinceHurt = 0;
    tells.sound(values.hurt.sound, 0.8);
    sprinting = false;
    enemies.of(by)?.landed();
    if (by != null) {
      by.liveInto(_at, 0);
      final dx = x - _at[0], dz = z - _at[2];
      final d = rootOf(dx * dx + dz * dz);
      if (d > 1e-3) {
        push.start(dx / d, dz / d, values.hurt.push, 0.3, values.hurt.hop);
      }
    }
    return true;
  }

  // alloc-cold: once per swing and per hit
  /// Lets the chore of [c] reach the upper body of the player alone.
  void playOnUpper(GameSession s, Controller c) => parts.play(s, c, player);

  // alloc-cold: once per attack and per hit
  /// The same for the enemy [f], whose legs go on.
  void playOnUpperOf(GameSession s, Controller c, Foe f) =>
      parts.play(s, c, f.agent);

  /// A sprint ends after its hit, and a held key does not begin another at once.
  void endSprint() {
    sprinting = false;
    _spent = 0.35;
  }

  /// How far the ground is under the feet after a step of [dx], [dz], or 0 in the
  /// air.
  double dropsBy(double dx, double dz) {
    if (feet.inAir) return 0;
    ground.step(x, y, z, dx, dz, _there);
    return y - _there[3];
  }

  final _there = Float64List(4);

  /// How far the keys go along the way [dx], [dz], from -1 to 1.
  double goesTo(double dx, double dz) {
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw), c = controls;
    return (c.forward * sn - c.right * cs) * dx +
        (c.forward * cs + c.right * sn) * dz;
  }

  /// Goes on with the stamina and gives it to the game's own values.
  void _tire(GameSession s, double dt) {
    final k = stamina, had = k.left, was = k.tired;
    k.update(dt, runs: sprinting && _isNear(k.values.free));
    if (k.tired) sprinting = false;
    final slump = body.stances.first;
    slump.share += ((k.tired ? 1 : 0) - slump.share) * easeShare(dt, 0.15);
    if (slump.share < 0.001) slump.share = 0;
    // alloc: a changed value only
    if (k.left != had) _give(s, _names.stamina, k.left);
    if (k.tired != was) _give(s, _names.tired, k.tired);
  }

  /// Whether an enemy is within [reach], or true for 0.
  bool _isNear(double reach) {
    if (reach <= 0) return true;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive && foes[i].fromPlayer < reach) return true;
    }
    return false;
  }

  /// Colours the player red for a moment after a hit.
  void _redden(GameSession s) {
    const time = 0.45, most = 0.5;
    final red = sinceHurt < time;
    if (!red && !_isRed) return;
    final p = s.runtime.agentTransientSet(player.name, entry: player.data);
    _isRed = red;
    if (!red) {
      p.remove(_colour);
      return;
    }
    final left = 1 - most * libm.sin(math.pi * sinceHurt / time);
    // alloc: some frames after a hit
    p.setLocal(_colour, 'Color', [1.0, left, left, 1.0]);
  }

  bool _isRed = false;

  /// Gives a half of a heart back at a time after some time without a hit, as
  /// the game plays each change.
  void _heal(GameSession s, double dt) {
    sinceHurt = math.min(99, sinceHurt + dt);
    hearts = _number(s, _health, 0);
    final k = values.hurt;
    if (sinceHurt < k.wait || hearts <= 0 || hearts >= most) {
      _healing = 0;
      return;
    }
    _healing += dt * k.heal;
    if (_healing < 0.5) return;
    _healing -= 0.5;
    hearts = math.min(most, hearts + 0.5);
    // alloc: every half of a heart that comes back
    s.propsOf(player.live).set(_health, hearts);
  }

  void _walk(GameSession s, double dt) {
    final k = values.steps, c = controls;
    _sprint(dt);
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw);
    final can = s.propsOf(player.live).get(_names.moves)?.value != false;
    var top = 0.0;
    if (can && !isMoved) {
      // The way against the trunk decides the speed, as it decides the steps.
      final away = c.forward < 0 && c.forward.abs() * 2.2 > c.right.abs();
      top = sprinting ? k.sprint : (away ? k.back : k.walk);
      if (sprinting && feet.inAir) top *= values.jump.sprint;
      top *= hands.steps;
      final snow = _number(s, _names.speed, _factor) / _factor;
      final hurt = clampDouble((sinceHurt - 0.1) / 0.5, 0, 1);
      top *= snow * (values.hurt.steps + (1 - values.hurt.steps) * hurt);
    }
    _at
      ..[0] = (c.forward * sn - c.right * cs) * top
      ..[1] = (c.forward * cs + c.right * sn) * top;
    values.place.limits.slow(x, z, _at);
    final wx = _at[0], wz = _at[1];
    _wants = rootOf(wx * wx + wz * wz);
    final slow = wx == 0 && wz == 0 ? k.stop : k.start;
    final share = easeShare(dt, feet.inAir ? values.jump.steer : slow);
    vx += (wx - vx) * share;
    vz += (wz - vz) * share;
    if (isMoved) vx = vz = 0;
    if (dodge.ends) {
      vx = wx;
      vz = wz;
    }
    if (vx * vx + vz * vz < 1e-4) vx = vz = 0;
    if (push.on) push.update(dt);
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    final sx = attack.stepX + dodge.stepX + thrown.stepX;
    final sz = attack.stepZ + dodge.stepZ + thrown.stepZ;
    var nx = x + vx * dt + px + sx, nz = z + vz * dt + pz + sz;
    if (eyes.crowd.clear(nx, nz, 0.7)) {
      nx = eyes.crowd.x;
      nz = eyes.crowd.z;
    }
    // The enemies in the way go aside, and that takes a part of the speed.
    bodies.slows(nx - x, nz - z, _wants * dt);
    final fromX = x, fromZ = z;
    feet.move(ground, bodies.stepX, bodies.stepZ, dt);
    // The steps follow the way that a wall leaves, without the push of a hit.
    _gx = (x - fromX - px) / dt;
    _gz = (z - fromZ - pz) / dt;
    vx = _gx - sx / dt;
    vz = _gz - sz / dt;
  }

  void _sprint(double dt) {
    final c = controls, ahead = c.forward > 0.5;
    _sinceForward = math.min(9, _sinceForward + dt);
    if (ahead && !_forward) {
      if (_sinceForward < 0.3 && !stamina.tired) sprinting = true;
      _sinceForward = 0;
    }
    _forward = ahead;
    if (!ahead) sprinting = false;
    _spent = math.max(0.0, _spent - dt);
    if (ahead && c.sprint && _spent == 0 && !stamina.tired) sprinting = true;
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles([vx, vz, _sinceForward])
      ..doubles([sinceHurt, _spent, _factor, most, _healing])
      ..int_(hits)
      ..int_(criticals)
      ..doubles([critX, critY, critZ])
      ..doubles([clankX, clankY, clankZ, sinceClank])
      ..strs([...did])
      ..boolean(starts)
      ..boolean(sprinting)
      ..boolean(_forward)
      ..boolean(_isRed);
    shape.snapWrite(w);
    bodies.snapWrite(w);
    enemies.snapWrite(w);
    blasts.snapWrite(w);
    for (final b in beside) {
      b.snapWrite(w);
    }
    friends.snapWrite(w);
    parts.snapWrite(w);
    push.snapWrite(w);
    stamina.snapWrite(w);
    attack.snapWrite(w);
    impact.snapWrite(w);
    hints.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
    camera.snapWrite(w);
    controls.snapWrite(w);
    veils.snapWrite(w);
    feet.snapWrite(w);
    jump.snapWrite(w);
    hands.snapWrite(w);
    dodge.snapWrite(w);
    thrown.snapWrite(w);
    parry.snapWrite(w);
    openings.snapWrite(w);
    stage.snapWrite(w);
    others.snapWrite(w);
    blocks.snapWrite(w);
    final set = _set;
    w
      ..boolean(set != null)
      ..uint(_setIn);
    if (set != null) w.bytes(spaceSetToBytes(set));
    w.doubles(switch (ground) {
      final SpaceGround g => g.state,
      _ => const [],
    });
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    vx = d[0];
    vz = d[1];
    _sinceForward = d[2];
    final e = r.doubles();
    sinceHurt = e[0];
    _spent = e[1];
    _factor = e[2];
    most = e[3];
    _healing = e[4];
    hits = r.int_();
    criticals = r.int_();
    final c = r.doubles();
    critX = c[0];
    critY = c[1];
    critZ = c[2];
    final b = r.doubles();
    clankX = b[0];
    clankY = b[1];
    clankZ = b[2];
    sinceClank = b[3];
    did
      ..clear()
      ..addAll(r.strs());
    starts = r.boolean();
    sprinting = r.boolean();
    _forward = r.boolean();
    _isRed = r.boolean();
    shape.snapRead(r);
    bodies.snapRead(r);
    enemies.snapRead(r);
    blasts.snapRead(r);
    for (final b in beside) {
      b.snapRead(r);
    }
    friends.snapRead(r);
    parts.snapRead(r);
    push.snapRead(r);
    stamina.snapRead(r);
    attack.snapRead(r);
    impact.snapRead(r);
    hints.snapRead(r);
    _restored = true;
    gait.snapRead(r);
    body.snapRead(r);
    camera.snapRead(r);
    controls.snapRead(r);
    veils.snapRead(r);
    feet.snapRead(r);
    jump.snapRead(r);
    hands.snapRead(r);
    dodge.snapRead(r);
    thrown.snapRead(r);
    parry.snapRead(r);
    openings.snapRead(r);
    stage.snapRead(r);
    others.snapRead(r);
    blocks.snapRead(r);
    final had = r.boolean();
    _setIn = r.uint();
    if (had) _setBytes = r.bytes();
    _ways = r.doubles();
  }
}

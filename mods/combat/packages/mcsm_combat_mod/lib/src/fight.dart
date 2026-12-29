// A fight that runs. It moves the player by the input, turns the camera and
// gives the bodies their places in each frame.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'attack.dart';
import 'body.dart';
import 'controls.dart';
import 'dice.dart';
import 'effects.dart';
import 'feet.dart';
import 'foe.dart';
import 'gait.dart';
import 'ground.dart';
import 'hands.dart';
import 'hints.dart';
import 'impact.dart';
import 'jump.dart';
import 'lens.dart';
import 'names.dart';
import 'part_chores.dart';
import 'push.dart';
import 'space_ground.dart';
import 'stage.dart';
import 'stamina.dart';
import 'values.dart';
import 'values_fight.dart';
import 'veil.dart';
import 'waves.dart';

final _health = symbolOfLua('Health - Current');
final _colour = symbolOfLua('Render Diffuse Color');

/// What a fight tells the game's scripts.
abstract interface class FightTells {
  /// The player hit an enemy. The game plays the hit and the death.
  void hit(FoeHit hit);

  /// An enemy begins its attack.
  void attacks(Foe foe);

  /// The blow of an enemy got to the player.
  void reached(Foe foe);

  /// Another enemy of [kind] comes to [x], [y], [z].
  void comes(String kind, double x, double y, double z);

  /// All the enemies that came beside those of the story are dead, or as many as
  /// the goal of the place asks for.
  void cleared();

  /// A sound event plays, or none for an empty name.
  void sound(String event, double volume);
}

/// The fight of [player] at a place with [values].
final class Fight {
  Fight(
    this.values,
    this.player,
    this.view,
    this.tells, {
    required int seed,
    required this.spaces,
    String difficulty = 'normal',
    this.name = '',
    bool signs = true,
  }) : _seed = seed,
       signs = signs ? values.signs : 0,
       setting =
           values.difficulties[difficulty] ?? values.difficulties['normal']!,
       stage = Stage(
         values.place,
         values.place.goal.dead[difficulty] ?? 0,
         sharp: values.camera.sharp,
       ),
       eyes = FoeView(OpenGround(), Dice(seed)),
       gait = Gait(values.steps),
       stamina = Stamina(values.stamina),
       follow = FollowCamera(values.camera.followOf(values.look)) {
    body = BodyLayers(
      gait,
      swings: [...values.sword.swings, values.sword.tired.swing],
      stances: [
        Stance(values.sword.tired.idle),
        Stance(values.bow.low),
        Stance(values.bow.aim, turn: values.bow.turn),
      ],
      jumps: true,
    );
    eyes
      ..foes = foes
      ..pause = setting.pause;
  }

  final FightValues values;
  final int _seed;

  /// The strength of the signs of an attack on the screen.
  final double signs;

  /// The dialog that the game runs as the player loses the fight, by which the
  /// values know it.
  final String name;
  late final waves = Waves(
    values.more[name] ?? const [],
    setting.more,
    most: values.place.most,
  );

  /// The values of the player's setting.
  final DifficultyValues setting;

  /// The fight as the enemies see it.
  final FoeView eyes;
  final GameAgent player;

  /// The camera of the fight, which the story shows and takes away.
  final GameAgent view;

  /// The agent that gets the place of the camera. The game's shake of a hit
  /// sets the camera itself back to its place on its carrier.
  GameAgent get _carrier => switch (view.parent) {
    final p? when p.alive && !identical(p, player) => p,
    _ => view,
  };

  final FightTells tells;

  final Gait gait;
  final Stamina stamina;
  late final attack = Attack(this);
  late final impact = Impact(this, _seed);
  late final jump = Jump(values.jump);
  late final hands = Hands(this);

  /// The critical hits so far and the place of the last one.
  int criticals = 0;
  double critX = 0, critY = 0, critZ = 0;
  final foes = <Foe>[];
  final FollowCamera follow;
  late final BodyLayers body;
  final controls = FightControls();
  final veils = Veils();
  final Stage stage;
  GameNames get _names => values.names;

  /// The hints of the keys. One of a thing that the player lacks is left out.
  late final hints = Hints(values.hints, name, (n) {
    final things = values.holds;
    return switch (n) {
      'guard' => things.contains('shield'),
      'bow' => things.contains('bow'),
      _ => true,
    };
  });
  late final lens = Lens(values.camera.lens);
  late final effects = Effects(values.effects);

  /// The place of the player and the speed over the ground.
  final feet = Feet();
  double get x => feet.x;
  double get y => feet.y;
  double get z => feet.z;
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

  /// The local places of the carrier and of the camera before the fight.
  final _viewWas = Float64List(14);

  // alloc-cold: once per fight
  /// Takes the player and the camera over, looking along [look] in radians.
  void begin(GameSession s, double look) {
    player.worldInto(_at, 0);
    feet.place(_at[0], _at[1], _at[2]);
    _viewWas
      ..setAll(0, _carrier.localTransform)
      ..setAll(7, view.localTransform);
    _place(s);
    _set = SpaceGround.setOf(
      s,
      values.space,
      s.walkBoxesOf(player),
      x,
      y,
      z,
      values.place.limits,
    );
    if (_set case final set?) {
      _setIn = _loads;
      spaces.prepare(set);
    }
    gait.stand(look);
    final missing = body.start(
      s.runtime.engine,
      player.name,
      player.scene.name,
    );
    for (final m in missing) {
      s.log('Free Combat: the game has no clip $m');
    }
    hands.start(s);
    stage.begin(s, player, view, _carrier);
    veils.begin(player);
    effects.begin(s, player);
    lens.begin(s, view);
    eyes.crowd.begin(player);
    follow.yaw = look;
    _factor = _number(s, _names.speed, 1);
    // A fight begins with all hearts, as the time between two of them is long.
    final had = _number(s, _health, 0);
    most = hearts = math.max(values.hurt.hearts, had);
    // The game's row of hearts answers each write, also while it comes.
    if (hearts != had) s.propsOf(player).set(_health, hearts);
    _give(s, _names.most, values.stamina.most);
    _give(s, _names.stamina, stamina.left);
    _give(s, _names.tired, false);
    final v = values.camera.usual;
    follow.cut(
      x,
      y,
      z,
      distance: v.distance,
      height: v.height,
      aside: v.aside,
      room: ground,
    );
    _show();
  }

  // alloc-cold: once per fight and restore
  void _place(GameSession s) {
    _placed = true;
    eyes.ground = switch (s.walkBoxesOf(player)) {
      final b? when values.place.limits.isEmpty => WalkGround(
        b,
        margin: values.camera.wall,
      ),
      _ => OpenGround(y),
    };
  }

  // alloc-cold: once per fight and restore
  /// Takes the blocks of the scene for the ground.
  void _takeSpace(GameSession s, SpaceSet set) {
    final space = spaces.take(set);
    if (space == null) return;
    eyes.ground = SpaceGround(
      set,
      space,
      s.walkBoxesOf(player),
      values.place.limits,
    );
  }

  void _jump(double dt) {
    if (controls.jump) jump.press();
    jump.update(dt, feet, may: !stamina.tired);
    final k = values.jump;
    if (jump.jumped) {
      stamina.use(values.stamina.jump);
      tells.sound(k.sound, 0.7);
    }
    if (feet.landed > 3) {
      tells.sound(k.land, math.min(1, feet.landed / 9));
    }
  }

  /// Gives the game a value of the player, where the game has it.
  void _give(GameSession s, int key, Object value) {
    if (key != 0) s.propsOf(player).set(key, value);
  }

  double _number(GameSession s, int key, double otherwise) =>
      switch (s.propsOf(player).get(key)?.value) {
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
    for (final f in foes) {
      f.end();
    }
    foes.clear();
    controls.travel.release(s);
    veils.end(s);
    stage.end(s, view);
    effects.end(s, player);
    final v = _viewWas;
    if (view.alive) {
      lens.end(s, view);
      view.setLocal(v[7], v[8], v[9], v[10], v[11], v[12], v[13]);
      _carrier.setLocal(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
    }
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
    follow.turn(-controls.lookRight, controls.lookDown);
    if (controls.trigger) press();
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      f.look(s, _names);
      if (f.died) stage.dead++;
    }
    if (stage.update(s, dt) && values.place.goal.runs.isNotEmpty) {
      tells.cleared();
    }
    _heal(s, dt);
    _redden(s);
    _tire(s, dt);
    final a = aim;
    impact.update(dt);
    hints.update(dt);
    hands.update(s, dt);
    attack.update(s, dt, a);
    eyes.crowd.look(y, _fights);
    _walk(s, dt);
    _jump(dt);
    target = hands.bowOut ? null : attack.find(a);
    gait.update(
      dt,
      _gx,
      _gz,
      a + attack.help,
      follow.yaw,
      wants: _wants,
      steps: feet.inAir ? 0.25 : 1,
    );
    body
      ..tuck = jump.tuck
      ..bend = jump.bend
      ..apply();
    final half = gait.hips / 2;
    player.placeWorld(x, feet.shown, z, 0, libm.sin(half), 0, libm.cos(half));
    hands.pose(s);
    _enemies(s, dt);
    hands.arrows.update(dt);
    final v = _choose();
    // The camera goes up with a jump in part.
    final over = feet.height * 0.55, eye = y - over;
    follow.update(
      dt,
      x,
      eye,
      z,
      v.distance,
      v.height,
      v.aside,
      ground,
      over: over,
    );
    _show();
    // A third of the player is enough where the head would cover the aim.
    veils
      ..update(s, dt, follow.x, follow.z, x, z, _fights)
      ..fade(s, dt, follow.lift > 0.15 ? 0.33 : 1);
    effects.update(s, follow.away);
    lens.update(s, view, dt, values.bow.closer * hands.power);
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
        spaces.prepare(_set!);
      } else {
        _takeSpace(s, _set!);
        if (ground case final SpaceGround g when _ways.isNotEmpty) {
          g.restore(_ways);
        }
      }
    }
    body.restored(s.runtime.engine, player.name);
    hands.restored(s);
    parts.again(s);
    effects.find(player);
  }

  // alloc-cold: once per enemy and fight
  /// Adds the enemy [a] of the kind [kind], whose attacks a hit can stop with
  /// [canStop]. False for a kind without values.
  bool join(
    GameSession s,
    GameAgent a,
    String kind, {
    bool canStop = true,
    bool added = false,
  }) {
    final v = values.foes[kind];
    if (v == null) return false;
    foes.removeWhere((f) => identical(f.agent, a));
    final own = starts && !added ? values.place.at[a.name.toLowerCase()] : null;
    if (own case [final px, final pz]) {
      final half = libm.atan2(x - px, z - pz) / 2;
      a.placeWorld(px, y, pz, 0, libm.sin(half), 0, libm.cos(half));
    }
    final f = Foe(a, v, canStop: canStop, added: added);
    foes.add(f..begin(s.runtime.engine, eyes));
    veils.take(a);
    return true;
  }

  // alloc-cold: once per enemy and fight
  /// Takes the enemy [a] out. A dead one still falls to the ground.
  void leave(GameSession s, GameAgent a) {
    for (final f in foes) {
      if (!identical(f.agent, a)) continue;
      f.look(s, _names);
      if (f.died) stage.dead++;
      if (f.dying < 0) f.end();
    }
    _forget();
  }

  // alloc-cold: once per enemy and fight
  void _forget() => foes.removeWhere((f) => !f.alive && f.dying < 0);

  /// The enemy [a], or null.
  Foe? foeOf(GameAgent? a) {
    for (var i = 0; i < foes.length; i++) {
      if (identical(foes[i].agent, a)) return foes[i];
    }
    return null;
  }

  /// Whether the agent [name] is an enemy of the fight.
  bool hasFoe(String name) {
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].agent.name == name) return true;
    }
    return false;
  }

  late final bool Function(GameAgent a) _fights = _isFoe;
  bool _isFoe(GameAgent a) => foeOf(a) != null;

  void _enemies(GameSession s, double dt) {
    eyes
      ..x = x
      ..y = y
      ..z = z
      ..look = gait.trunk
      ..busyWith = attack.busyWith
      ..sinceAttack += dt
      ..sinceShot += dt;
    ground.lead(x, y, z);
    eyes.arc.update(dt, foes, x, z);
    _wave(dt);
    _turns();
    var fell = false;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) {
        if (f.dying < 0) continue;
        f.fall(dt, eyes, s);
        if (f.dying < 0) fell = true;
        continue;
      }
      f
        ..update(dt, eyes)
        ..write();
      if (f.begins) tells.attacks(f);
      if (f.reaches) _reached(f);
    }
    if (fell) _forget();
  }

  /// The blow of [f] got to the player or to the shield.
  void _reached(Foe f) => hands.stops(f.x - x, f.z - z)
      ? hands.block(f, x - f.x, z - f.z)
      : tells.reached(f);

  /// An enemy lets an arrow fly from its bow.
  void shoots(Foe f) {
    final k = values.arrows, to = f.gait.trunk;
    final ax = f.x + libm.sin(to) * 0.5, az = f.z + libm.cos(to) * 0.5;
    final ay = f.y + 1.35, dx = x - ax, dz = z - az;
    final flat = math.max(0.1, math.sqrt(dx * dx + dz * dz));
    final off = eyes.dice.between(-k.spread, k.spread);
    final sn = libm.sin(off), cs = libm.cos(off), v = k.speed / flat;
    hands.arrows.shoot(
      ax,
      ay,
      az,
      (dx * cs + dz * sn) * v,
      hands.arrows.risesTo(flat, y + 1.15 - ay, k.speed),
      (dz * cs - dx * sn) * v,
      from: f,
    );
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
  ];
  static const _arrows = 14;

  /// The player presses the attack. With the bow the held button draws it.
  void press() {
    if (!hands.bowOut) attack.sword.press();
  }

  /// The seconds since the last enemy died, while the story waits for it.
  double _clear = -1;

  /// Whether the story has to wait with the death of [f], its last enemy, for
  /// those who came beside its own.
  bool holds(Foe f) {
    if (f.added) return false;
    var others = waves.open;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i];
      if (identical(o, f) || o.health <= 0) continue;
      if (!o.added) return false;
      others = true;
    }
    if (others) _clear = 0;
    return others;
  }

  /// Lets the enemies of the next wave come.
  void _wave(double dt) {
    if (stage.isOver) return;
    var alive = 0;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive) alive++;
    }
    final kind = waves.update(dt, alive);
    stage.counts(dt, some: alive > 0 || waves.open);
    if (kind != null && _findPlace()) {
      waves.came(eyes.dice.between(0.3, 0.8));
      tells.comes(kind, _at[0], _at[1], _at[2]);
      return;
    }
    if (_clear < 0) return;
    _clear = alive > 0 || waves.open ? 0 : _clear + dt;
    if (_clear < 1.2) return;
    _clear = -1;
    tells.cleared();
  }

  /// Looks for a place on the ground that the player does not see, into [_at].
  /// After some seconds without one, as at the end of a street, it takes one
  /// far away in the view, and then any.
  bool _findPlace() {
    final dice = eyes.dice, late = waves.waited, c = follow;
    final come = values.place.come;
    for (var i = 0; i < 6; i++) {
      final double px, pz;
      if (come.isEmpty) {
        final a = dice.between(-math.pi, math.pi);
        final r = dice.between(9, late > 1.5 ? 24 : 17);
        px = x + libm.sin(a) * r;
        pz = z + libm.cos(a) * r;
      } else {
        final p = come[(dice.roll() * come.length).floor()];
        px = p[0];
        pz = p[1];
      }
      if (!ground.nearest(px, y, pz, _at).isFinite) continue;
      final tx = _at[0], ty = _at[1] + 1.2, tz = _at[2];
      final dx = tx - x, dz = tz - z, away = math.sqrt(dx * dx + dz * dz);
      if (away < 8.5 || eyes.crowd.clear(tx, tz, 1.5)) continue;
      if (late > 4 || late > 1.5 && away > 15) return true;
      final off = wrapAngle(libm.atan2(tx - c.x, tz - c.z) - c.yaw).abs();
      if (off > 0.9 || ground.flight(c.x, c.y, c.z, tx, ty, tz) < 1) {
        return true;
      }
    }
    return false;
  }

  /// Gives a free turn. The first one goes to the one that waited the longest,
  /// and more of them go to those whom the player does not see or watch.
  void _turns() {
    if (stage.isOver) return;
    var taken = 0;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive && foes[i].turn) taken++;
    }
    if (taken >= setting.turns) return;
    if (taken > 0 && eyes.sinceAttack < setting.gap) return;
    Foe? next;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.ready || f.row > 0 || !f.mayBegin(eyes)) continue;
      if (taken > 0 && !f.eager) continue;
      if (next == null ||
          f.eager && !next.eager ||
          f.eager == next.eager && f.waited > next.waited) {
        next = f;
      }
    }
    next?.takeTurn(eyes);
  }

  bool _near = false;

  /// The view for the enemies around the player.
  ViewValues _choose() {
    final k = values.camera;
    if (hands.aims > 0.4) return k.bow;
    var close = false, around = 0;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      if (f.away < (_near ? k.closeAt + 0.8 : k.closeAt)) close = true;
      if (f.away < k.groupIn) around++;
    }
    _near = close;
    if (around >= 5) return k.crowd;
    if (around >= 3) return k.group;
    return close ? k.close : k.usual;
  }

  /// The way from the player to the place that the middle of the frame shows
  /// some metres in front.
  double get aim {
    const reach = 8.0;
    final s = libm.sin(follow.yaw), c = libm.cos(follow.yaw);
    final ax = follow.x + s * (follow.away + reach) - x;
    final az = follow.z + c * (follow.away + reach) - z;
    return libm.atan2(ax, az);
  }

  /// Whether an enemy can harm the player now.
  bool get canBeHurt => sinceHurt >= values.hurt.noHarm;

  /// The player is hit by [by]. False in the time without harm.
  bool struck(GameAgent? by) {
    if (!canBeHurt) return false;
    sinceHurt = 0;
    tells.sound(values.hurt.sound, 0.8);
    sprinting = false;
    foeOf(by)?.landed();
    if (by != null) {
      by.worldInto(_at, 0);
      final dx = x - _at[0], dz = z - _at[2];
      final d = math.sqrt(dx * dx + dz * dz);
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

  /// How far the keys go along the way [dx], [dz], from -1 to 1.
  double goesTo(double dx, double dz) {
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw), c = controls;
    return (c.forward * sn - c.right * cs) * dx +
        (c.forward * cs + c.right * sn) * dz;
  }

  /// Goes on with the stamina and gives it to the game's own values.
  void _tire(GameSession s, double dt) {
    final k = stamina, had = k.left, was = k.tired;
    if (sprinting) k.use(k.values.sprint * dt);
    k.update(dt);
    if (k.tired) sprinting = false;
    final slump = body.stances.first;
    slump.share += ((k.tired ? 1 : 0) - slump.share) * easeShare(dt, 0.15);
    if (slump.share < 0.001) slump.share = 0;
    // alloc: a changed value only
    if (k.left != had) _give(s, _names.stamina, k.left);
    if (k.tired != was) _give(s, _names.tired, k.tired);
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
    s.propsOf(player).set(_health, hearts);
  }

  void _walk(GameSession s, double dt) {
    final k = values.steps, c = controls;
    _sprint(dt);
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw);
    final can = s.propsOf(player).get(_names.moves)?.value != false;
    var top = 0.0;
    if (can) {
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
    _wants = math.sqrt(wx * wx + wz * wz);
    final slow = wx == 0 && wz == 0 ? k.stop : k.start;
    final share = easeShare(dt, feet.inAir ? values.jump.steer : slow);
    vx += (wx - vx) * share;
    vz += (wz - vz) * share;
    if (vx * vx + vz * vz < 1e-4) vx = vz = 0;
    if (push.on) push.update(dt);
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    final sx = attack.stepX, sz = attack.stepZ;
    var nx = x + vx * dt + px + sx, nz = z + vz * dt + pz + sz;
    if (eyes.crowd.clear(nx, nz, 0.7)) {
      nx = eyes.crowd.x;
      nz = eyes.crowd.z;
    }
    // An enemy stands in the way, and the player slides along it.
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      final dx = nx - f.x, dz = nz - f.z, d = math.sqrt(dx * dx + dz * dz);
      if (d >= _body || d < 1e-3) continue;
      nx = f.x + dx / d * _body;
      nz = f.z + dz / d * _body;
    }
    final fromX = x, fromZ = z;
    feet.move(ground, nx - x, nz - z, dt);
    // The steps follow the way that a wall leaves, without the push of a hit.
    _gx = (x - fromX - px) / dt;
    _gz = (z - fromZ - pz) / dt;
    vx = _gx - sx / dt;
    vz = _gz - sz / dt;
  }

  /// The least distance between the middles of two bodies.
  static const _body = 0.75;

  void _sprint(double dt) {
    final c = controls, ahead = c.forward > 0.5;
    _sinceForward = math.min(9, _sinceForward + dt);
    if (ahead && !_forward) {
      if (_sinceForward < 0.3 && !stamina.tired) sprinting = true;
      _sinceForward = 0;
    }
    _forward = ahead;
    if (!ahead) sprinting = false;
    _spent = math.max(0, _spent - dt);
    if (ahead && c.sprint && _spent == 0 && !stamina.tired) sprinting = true;
  }

  /// Puts the camera of the game where the follow camera is.
  void _show() {
    final f = follow, p = f.tilt / 2, w = f.yaw / 2;
    final sp = libm.sin(p), cp = libm.cos(p);
    final sy = libm.sin(w), cy = libm.cos(w);
    // A shake would else leave its last place on the camera.
    view.placeLocal(0, 0, 0, 0, 0, 0, 1);
    final on = impact.push, flat = on * libm.cos(f.tilt);
    _carrier.placeWorld(
      f.x + libm.sin(f.yaw) * flat,
      f.y - libm.sin(f.tilt) * on,
      f.z + libm.cos(f.yaw) * flat,
      sp * cy,
      cp * sy,
      -sp * sy,
      cp * cy,
    );
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles([vx, vz, _sinceForward])
      ..doubles([eyes.sinceAttack, eyes.sinceShot])
      ..doubles([sinceHurt, _spent, _factor, most, _healing])
      ..int_(hits)
      ..f64(_clear)
      ..int_(criticals)
      ..doubles([critX, critY, critZ])
      ..boolean(starts)
      ..doubles(_viewWas)
      ..boolean(sprinting)
      ..boolean(_forward)
      ..boolean(_near)
      ..boolean(_isRed)
      ..list(foes, (f) {
        w.str(values.foes.keys.firstWhere((k) => values.foes[k] == f.values));
        f.snapWrite(w);
      });
    parts.snapWrite(w);
    push.snapWrite(w);
    stamina.snapWrite(w);
    attack.snapWrite(w);
    impact.snapWrite(w);
    lens.snapWrite(w);
    hints.snapWrite(w);
    eyes.crowd.snapWrite(w);
    eyes.arc.snapWrite(w);
    eyes.dice.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
    follow.snapWrite(w);
    controls.snapWrite(w);
    veils.snapWrite(w);
    waves.snapWrite(w);
    feet.snapWrite(w);
    jump.snapWrite(w);
    hands.snapWrite(w);
    stage.snapWrite(w);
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
    final n = r.doubles();
    eyes
      ..sinceAttack = n[0]
      ..sinceShot = n[1];
    final e = r.doubles();
    sinceHurt = e[0];
    _spent = e[1];
    _factor = e[2];
    most = e[3];
    _healing = e[4];
    hits = r.int_();
    _clear = r.f64();
    criticals = r.int_();
    final c = r.doubles();
    critX = c[0];
    critY = c[1];
    critZ = c[2];
    starts = r.boolean();
    _viewWas.setAll(0, r.doubles());
    sprinting = r.boolean();
    _forward = r.boolean();
    _near = r.boolean();
    _isRed = r.boolean();
    r.listInto(foes, () => Foe.snapMake(r, values.foes[r.str()]!));
    parts.snapRead(r);
    push.snapRead(r);
    stamina.snapRead(r);
    attack.snapRead(r);
    impact.snapRead(r);
    lens.snapRead(r);
    hints.snapRead(r);
    eyes.crowd.snapRead(r);
    eyes.arc.snapRead(r);
    eyes.dice.snapRead(r);
    _restored = true;
    gait.snapRead(r);
    body.snapRead(r);
    follow.snapRead(r);
    controls.snapRead(r);
    veils.snapRead(r);
    waves.snapRead(r);
    feet.snapRead(r);
    jump.snapRead(r);
    hands.snapRead(r);
    stage.snapRead(r);
    final had = r.boolean();
    _setIn = r.uint();
    if (had) _setBytes = r.bytes();
    _ways = r.doubles();
  }
}

// An enemy of a fight. It has its place, its steps and the times of its attacks
// from here, and its clips, its hits and its death from the game's scripts.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart'
    show Agent, Chore, Game, Property, Watched;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'archer.dart';
import 'armour.dart';
import 'bodies.dart';
import 'bomb.dart' show Fuse;
import 'climb.dart';
import 'crawler.dart';
import 'feet.dart';
import 'flank.dart';
import 'foe_arm.dart';
import 'foe_body.dart';
import 'gait.dart';
import 'ground.dart';
import 'hat.dart';
import 'leap.dart';
import 'names.dart';
import 'pretend.dart';
import 'prowl.dart';
import 'push.dart';
import 'shooter.dart';
import 'target.dart';
import 'values_fight.dart';

const _health = Property('Health - Current');

/// An enemy.
final class Foe implements Solid {
  Foe(this.agent, this.values, {this.canStop = true, this.added = false});

  final Agent agent;
  final FoeValues values;

  /// Whether a hit can stop its attacks at all, and whether it came beside those
  /// of the story.
  final bool canStop, added;

  /// The body that shows its steps, and the way in which it looks and strikes.
  late final FoeBody body = values.crawl.isEmpty
      ? WalkingBody(this)
      : CrawlingBody(this);
  double get faces => body.faces;

  final feet = Feet();
  @override
  double get x => feet.x;
  @override
  double get y => feet.y;
  @override
  double get z => feet.z;
  @override
  double get scale => values.size;
  @override
  final shape = BodyShape();

  /// The way out of the body at which it stands, or 0, and the seconds for which
  /// it does not press on.
  double stopX = 0, stopZ = 0, stopLeft = 0;

  /// Whether its blow lands now or is about to.
  bool get isInBlow =>
      striking >= values.strike - 0.12 && striking <= values.strikeEnd + 0.05;

  /// Whether it is in the air of a leap.
  bool get isLeaping => !push.on && (leap?.flies ?? false);

  @override
  void shifts(Ground ground, double dx, double dz) {
    feet.move(ground, dx, dz, 0);
    // It does not press on.
    final d = _way(dx, dz), into = d < 1e-6 ? 0.0 : (vx * dx + vz * dz) / d;
    if (into >= 0) return;
    vx -= into * dx / d;
    vz -= into * dz / d;
  }

  @override
  void stands(Game game) {
    if (alive) {
      write();
      hat?.place(game, this);
      return;
    }
    // A dying one has the height of its clip.
    final a = shown;
    _place(x, a[1], z, a[3], a[4], a[5], a[6]);
  }

  /// The place that the agent has by now.
  @override
  final shown = Float64List(7);

  /// Takes the place that the agent has by its facts. On another one it is a
  /// rounded one.
  void readsBack() {
    agent.worldInto(shown);
    if (alive) _wrote.setAll(0, shown);
  }

  /// The same at the beginning of a frame, unless the game moved it far.
  void _readsLast() {
    final a = _now, b = shown;
    agent.worldInto(a);
    for (var i = 0; i < 7; i++) {
      if ((a[i] - b[i]).abs() > 1e-4) return;
    }
    readsBack();
  }

  void _place(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    agent.place(x, y, z, qx, qy, qz, qw);
    shown
      ..[0] = x
      ..[1] = y
      ..[2] = z
      ..[3] = qx
      ..[4] = qy
      ..[5] = qz
      ..[6] = qw;
  }

  double vx = 0, vz = 0;

  /// Whom it fights, null for the player, and its distance to that one in this
  /// frame. The other one is always to the player.
  Target? target;
  double away = 0, fromPlayer = 0;

  /// The speed that it wants in this frame. Dart boxes the numbers of an object
  /// after its first 64 words, thus the ones of each frame stand up here.
  double _wx = 0, _wz = 0;

  /// The way of its look.
  double _yaw = 0;

  /// The push of the last hit.
  final push = Push();

  /// The seconds that are left without harm and without a step, and those since
  /// a hit stopped it.
  double noHarm = 0, stagger = 0, sinceStop = 9;

  /// The seconds for which a hit still holds it, with the chore of the hit.
  double held = 0;

  /// The place as the fight wrote it last.
  final _wrote = Float64List(7);
  Float64List get wrote => _wrote;
  final _now = Float64List(7);

  /// Whether it takes part and lives.
  bool alive = true;
  double health = 0;

  /// The seconds since its death, or -1, and whether the last hit lets it fly
  /// as high as the game's clip does.
  double dying = -1;
  bool _flies = false;

  /// Whether a blast throws it. Its clip then lifts it as far as it goes, and it
  /// looks to the blast along [_blownFrom].
  bool _blown = false;
  double _blownFrom = 0;

  /// Set in the frame in which the fight sees its death.
  bool died = false;

  /// Whether it has the turn to attack, and the seconds since it got it.
  bool turn = false;
  double turnTime = 0;

  /// The seconds that it has waited for a turn, and those before it asks for
  /// the next one.
  double waited = 0, pause = 0;

  /// The seconds for which the player has not looked, and whether it wants to
  /// use that.
  double _unseen = 0;
  bool get eager => _unseen > 0.18;

  /// The seconds in the attack that plays, or -1.
  double striking = -1;
  Chore? _attack;

  /// Whether the blow of the attack that plays got to the player, and whether it
  /// did harm.
  bool _reached = false, _landed = false;
  late final _arm = FoeArm(this);

  /// Set in the frame in which it begins an attack and in the one in which its
  /// arm reaches the player. The fight tells the game's scripts.
  bool begins = false, reaches = false;

  /// The seconds for which it is open after a parry, and whether that threw it
  /// back.
  double opened = 0;
  bool isThrown = false;

  /// The fuse of one that is a bomb.
  late final Fuse? fuse = values.manner == Manner.blast
      ? Fuse(values.bomb)
      : null;

  /// The armour of one that wears it.
  late final armour = values.armour.isEmpty ? null : Armour(values.armour);

  /// The bow that the fight moves for it.
  late final archer = values.archer.isEmpty ? null : Archer(values.archer);

  /// The leaps of one that has no blow, and the thing on its head.
  late final leap = values.leap.isEmpty ? null : Leap(values.leap);
  late final hat = values.hat.isEmpty ? null : Hat(values.hat);

  /// The climbs of one that goes up walls.
  late final climb = values.climbs <= 0 ? null : Climb(this, values.climbs);

  /// The way around the player of one that prowls.
  late final prowl = values.prowl.isEmpty ? null : Prowl(this);

  /// Whether it gets turns to attack.
  bool get attacks => values.manner != Manner.blast;

  /// What it does while another one attacks.
  late final pretence = Pretence(values.pretend);

  /// The chore of a hit that plays, and the seconds until it fades.
  Chore? _flinch;
  double _flinches = 0;

  /// The side to which it goes around the player, and the seconds until it
  /// thinks of another.
  double side = 1, think = 0;

  /// The places from which one with a bow shoots.
  late final shooter = values.manner == Manner.shoot ? Shooter(this) : null;

  /// The distance that it keeps while it waits, and its row in a crowd around
  /// the player, 0 for the first one.
  double ring = 3;
  int row = 0;

  /// The angle of its place in the row against the middle of the arc.
  double aside = 0;

  /// Its own share of the speed, and how far it stands from its place in the
  /// row, to the player and to the side.
  double _pace = 1, _off = 0, _offAside = 0;

  // alloc-cold: once per fight
  /// It comes into the fight with the [names] of the game's values.
  void begin(Game game, FoeView view, GameNames names) {
    _adopt(first: true);
    _hearts = agent.watchValue(_health);
    if (names.on case final n?) _on = agent.watchValue(n);
    _dress(game);
    body.stand(_yaw);
    pause = view.dice.between(0, 0.5);
    pretence.begin(view.dice);
    ring = view.dice.between(values.from, values.to);
    side = view.dice.roll() < 0.5 ? -1 : 1;
    if (!values.rows) return;
    _pace = view.dice.between(1 - values.paces, 1 + values.paces);
    _off = view.dice.between(-0.3, 0.3);
    _offAside = view.dice.between(-0.25, 0.25);
  }

  // alloc-cold: once per fight
  /// Puts the clips of its steps on it.
  void _dress(Game game) => body.start(game);

  // alloc-cold: once per restore
  void restored(Game game) => body.restored(game);

  // alloc-cold: once per fight
  void end() {
    if (body.isOn) body.stop(0.15);
    if (dying >= 0 && agent.exists) {
      final h = _yaw / 2;
      agent.place(x, y, z, 0, libm.sin(h), 0, libm.cos(h));
    }
    alive = turn = false;
    dying = -1;
  }

  /// Its health in the game and whether the game lets it fight.
  Watched? _hearts, _on;

  /// Whether the game has taken all of its health.
  bool get hasNoHealth => switch (_hearts?.number) {
    final n? => n <= 0,
    null => false,
  };

  /// Reads whether the enemy still fights.
  void look(Game game) {
    died = false;
    if (!agent.exists) {
      alive = false;
      dying = -1;
      return;
    }
    if (alive) _readsLast();
    // No `?.or`, which would box the number.
    final hearts = _hearts;
    health = hearts == null ? 0 : hearts.or(0);
    final lives = (_on?.flag ?? false) && health > 0 && !agent.isHidden;
    if (alive && !lives) {
      died = health <= 0;
      dying = died && !agent.isHidden ? 0 : -1;
      turn = begins = reaches = false;
      if (body.isOn && !(body.isOwn && dying >= 0)) body.stop(0.1);
      fuse?.stop();
    } else if (lives && !body.isOn) {
      // The end of the scene before can hide one in the first frame.
      _dress(game);
    }
    alive = lives;
    if (_attack case final a? when striking >= 0 && values.arm.isNotEmpty) {
      _arm.read(game, a.time);
    }
  }

  /// The speed of a turn in radians per second, a quarter of a circle in a
  /// quarter of a second.
  static const _turns = 6.5;

  /// Takes the place that the game gave the agent. Its look turns by as much as
  /// the game turned it.
  void _adopt({bool first = false}) {
    final a = _now, b = _wrote;
    agent.worldInto(a);
    shown.setAll(0, a);
    feet.place(a[0], a[1], a[2]);
    final to = 2 * libm.atan2(a[4], a[6]);
    _yaw = first ? to : wrapAngle(_yaw + to - 2 * libm.atan2(b[4], b[6]));
    _wrote.setAll(0, a);
  }

  /// Whether something else than the fight moved the agent since [write].
  bool get _moved {
    final a = _now, b = _wrote;
    agent.worldInto(a);
    final dx = a[0] - b[0], dz = a[2] - b[2];
    return dx * dx + dz * dz > 1e-6;
  }

  /// Whether it waits for a turn.
  bool get ready =>
      alive &&
      attacks &&
      !turn &&
      pause <= 0 &&
      stagger <= 0 &&
      striking < 0 &&
      (values.manner == Manner.press || away < 20 && shooter!.stands);

  /// Whether it can have the turn now, after the last one of its manner.
  bool mayBegin(FoeView v) {
    final since = values.isFar ? v.sinceShot : v.sinceAttack;
    return since >= values.gap * v.pause * (eager ? 0.5 : 1.0) &&
        (!values.isFar || v.isOpen(this));
  }

  /// The seconds until a blow of it can land when it comes on straight.
  double get comesIn {
    final k = values, way = math.max(0.0, away - k.begin);
    return way / (k.steps.walk * _pace) + k.strike;
  }

  void takeTurn(FoeView v) {
    pretence.stop();
    turn = true;
    turnTime = waited = 0;
    if (values.isFar) v.sinceShot = 0;
  }

  void _loseTurn(double seconds, FoeView v) {
    turn = false;
    pause = seconds * v.pause * v.dice.between(0.85, 1.15);
  }

  /// It is before the player and waits no longer than [most] seconds.
  void hurry(double most) => pause = math.min(pause, most);

  /// It leaves its turn to another one.
  void yields(FoeView v) => _loseTurn(0.4, v);

  /// The speed of the attack until its blow, by which the player can read it.
  double _windRate = 1;

  /// The seconds until the blow of the attack that plays can land, 0 while it can
  /// and -1 without one. An arrow starts then.
  double get landsIn {
    final k = values;
    if (striking < 0 || _reached || striking > k.strikeEnd) return -1;
    return math.max(0.0, (k.strike - striking) / _windRate);
  }

  /// The player parried its blow. It staggers back along [dx], [dz] over [way]
  /// and is open for [seconds], without a guard and without an attack.
  void open(double seconds, double dx, double dz, double way) {
    _attack?.fadeOut(0.08);
    _attack = null;
    striking = -1;
    turn = begins = false;
    pretence.stop();
    opened = stagger = seconds;
    isThrown = false;
    pause = 0.2;
    push.start(dx, dz, way, 0.35, 0);
  }

  /// It lets the arms down again in the wind-up of its blow.
  void breaksOff(FoeView v) {
    _attack?.fadeOut(0.15);
    _attack = null;
    striking = -1;
    begins = false;
    _loseTurn(0.6, v);
  }

  bool get isOpen => opened > 0;

  /// A blast throws it along [dx], [dz] over [way], up by [hop].
  void blast(double dx, double dz, double way, double hop) {
    pretence.stop();
    _attack?.fadeOut(0.1);
    _attack = null;
    striking = -1;
    turn = begins = false;
    stagger = 0.9;
    _flies = _blown = true;
    _blownFrom = libm.atan2(-dx, -dz);
    push.start(dx, dz, way, 0.6, hop, flies: true);
  }

  /// One who was thrown back along [dx], [dz] ran into it.
  void bumped(double dx, double dz) {
    pretence.stop();
    if (striking < 0) stagger = math.max(stagger, 0.25);
    push.start(dx, dz, 0.4, 0.25, 0);
  }

  /// The game's script began the attack, which [c] plays.
  void attackBegan(Chore? c, FoeView view) {
    striking = 0;
    _asked = _reached = _landed = _swept = false;
    handGap = 0;
    _arm.forget();
    final k = values;
    _windRate = leap != null
        ? k.strike / leap!.begins()
        : view.windup > 0
        ? math.min(k.rate, k.strike / view.windup)
        : k.rate;
    _attack = c?..speed = _windRate;
  }

  /// The blow did harm to the player.
  void landed() {
    _landed = true;
    final way = leap?.values.back ?? 0;
    if (way == 0) return;
    push.start(-libm.sin(_yaw), -libm.cos(_yaw), way, 0.4, 0.2);
  }

  /// A chore [c] of a hit plays for [seconds].
  void flinch(Chore c, double seconds) {
    _flinch?.fadeOut(0.05);
    _flinch = c;
    _flinches = seconds;
  }

  /// A hit of the player pushes it along [dx], [dz] over [way]. A hit that
  /// [stops] ends its attack, unless one did so shortly before. Returns whether
  /// it did. A death by a hit that [flies] goes as high as in the game.
  bool hit(
    double dx,
    double dz,
    double way,
    SwordValues k, {
    required bool stops,
    required bool flies,
  }) {
    noHarm = k.noHarm;
    _flies = flies;
    _blown = false;
    pretence.stop();
    if (fuse case final u?) {
      u.light(byHit: true);
      push.start(dx, dz, way * values.bomb.thrown, 0.5, 0.15);
      return false;
    }
    final stopped = stops && canStop && sinceStop >= k.stopAgain;
    if (stopped) {
      sinceStop = 0;
      stagger = k.stop;
      if (turn) pause = 0.2;
      turn = begins = false;
      striking = -1;
      _attack = null;
      shooter?.moves = false;
      think = 0;
    }
    push.start(dx, dz, stopped ? way : way * k.pushOn, 0.4, k.hop);
    body.struck(dx, dz, stopped ? 1 : 0.5);
    return stopped;
  }

  /// A shield throws it back along [dx], [dz] over [way] and stops it for [stop]
  /// seconds. It needs as long again to come back, which is the time to strike.
  void repel(double dx, double dz, double way, double stop) {
    if (canStop) stagger = stop;
    _attack?.fadeOut(0.12);
    _attack = null;
    striking = -1;
    if (turn) pause = 2 * stop;
    turn = begins = false;
    push.start(dx, dz, way, 0.35, 0.1);
  }

  /// Goes on by [dt] seconds.
  void update(double dt, FoeView v) {
    begins = reaches = false;
    opened = math.max(0.0, opened - dt);
    if (held > 0) {
      held -= dt;
      _flinch?.speed = held > 0 ? 0 : 1;
      if (held > 0) return;
      held = 0;
    }
    if (_flinch case final c?) {
      _flinches -= dt;
      if (_flinches <= 0) {
        c.fadeOut(0.12);
        _flinch = null;
      }
    }
    if (_moved) _adopt();
    final dx = v.x - x, dz = v.z - z;
    away = rootOf(dx * dx + dz * dz);
    noHarm = math.max(0.0, noHarm - dt);
    stagger = math.max(0.0, stagger - dt);
    sinceStop = math.min(9, sinceStop + dt);
    pause = math.max(0.0, pause - dt);
    _notice(dt, v);
    if (turn) turnTime += dt;
    if (ready) waited += dt;
    _wx = _wz = 0;
    climbs = false;
    // It looks at the player in every state, so its steps go to all sides.
    var look = libm.atan2(dx, dz);
    fuse?.update(dt, away, quiet: v.quiet);
    leap?.update(dt, v, busy: turn || striking >= 0);
    if (striking >= 0) {
      look = _strike(dt, look, v);
    } else if (stagger <= 0 && !(climb?.isOn ?? false)) {
      switch (values.manner) {
        case Manner.press:
          _press(dt, v);
        case Manner.shoot:
          shooter!.update(dt, v);
        case Manner.blast:
          final burns = fuse!.burns, slow = burns ? values.bomb.creeps : 1.0;
          final near = v.quiet && !burns ? values.bomb.stops : 1.0;
          if (away > near) follow(v, values.steps.walk * slow);
      }
      _keepApart(v);
    }
    _go(dt, v, look);
  }

  /// Sees that the player looks away or is busy with another one.
  void _notice(double dt, FoeView v) {
    final near = values.manner == Manner.shoot || away < values.to + 1.5;
    final from = sizeOf(wrapAngle(libm.atan2(x - v.x, z - v.z) - v.look));
    final busy = v.busyWith != null && !identical(v.busyWith, this);
    _unseen = near && (from > 1.75 || busy) ? _unseen + dt : 0;
    if (eager && busy && pause < 1) pause = 0;
  }

  double _strike(double dt, double look, FoeView v) {
    final k = values;
    striking += dt * (striking < k.strike ? _windRate : k.rate);
    if (striking >= k.strike) _attack?.speed = k.rate;
    if (leap case final l?) {
      reaches = l.strikes(this, v, landed: _landed) && !_reached;
      if (reaches) _reached = true;
      if (!l.flies && l.phase != LeapPhase.crouches) look = _yaw;
    } else if (striking < k.strikeEnd && k.manner == Manner.press) {
      // It comes on with the blow, straight ahead from the time on at which it
      // turns no more. Thus a step aside or back is enough.
      final on = striking < k.follow;
      final sx = on ? (v.x - x) / away : libm.sin(_yaw);
      final sz = on ? (v.z - z) / away : libm.cos(_yaw);
      if (away > k.near && striking >= k.waits) {
        toward(sx, sz, k.steps.walk * (on ? k.lunge : k.lunge * 0.7));
      }
      if (!_reached && !_swept) _swept = _arm.reaches(v);
      if (_swept && !_reached && _touches(v)) reaches = _reached = true;
    }
    if (striking >= k.length || (_attack?.isFinished ?? false)) {
      _attack?.fadeOut(0.12);
      _attack = null;
      striking = -1;
      final since = math.max(0.0, k.length - k.strikeEnd) / k.rate;
      _loseTurn(math.max(0.0, (_landed ? k.goesOn : k.again) - since), v);
      shooter?.moves = false;
      think = 0;
    }
    // The blow itself keeps its way.
    return striking < k.follow || striking > k.strikeEnd ? look : _yaw;
  }

  static const playerBody = 0.3;

  /// The gap between its hands and the head or the trunk of the one whom it
  /// fights, along the way between them. It is 0 for a block or for somebody
  /// without a shape, whom the arm alone finds, and infinite for somebody who
  /// stands too high.
  double handGap = 0;

  /// Whether the arm swept over the place of that one in this blow.
  bool _swept = false;

  /// Whether the blow gets there now: as the hand touches the body, at once on a
  /// shield, and at the end of the blow with a hand that is as good as there.
  bool _touches(FoeView v) {
    if (v.isCovered && handGap.isFinite || handGap < 0.05) return true;
    final k = values;
    return handGap < 0.2 && striking > k.strikeEnd - 0.03;
  }

  void _press(double dt, FoeView v) {
    final k = values;
    if (turn) {
      if (leap case final l?) {
        final there = l.runs(this, v, k.steps.walk);
        toward(l.vx, l.vz, 1);
        if (there) asks(v);
        if (l.givesUp) _loseTurn(1, v);
      } else if (away <= k.begin && v.isOpen(this)) {
        asks(v);
      } else {
        follow(v, k.steps.walk * _pace * (away > 5 ? 1.25 : 1.0));
        if (turnTime > 6) _loseTurn(0.5, v);
      }
      return;
    }
    if (prowl case final p?) return p.update(dt, v);
    if (away > k.to + 2 + (row + 0.0) * k.apart) {
      follow(v, k.steps.walk * _pace);
      return;
    }
    k.rows ? _stand(dt, v) : flank(dt, v);
  }

  /// Goes to its place in the row, which moves a little all the time. It goes
  /// around the player to the other side.
  void _stand(double dt, FoeView v) {
    final p = pretence..update(dt, v.dice);
    final d = math.max(away, 0.1), nx = (v.x - x) / d, nz = (v.z - z) / d;
    final at =
        (values.from + values.to) / 2 + (row + 0.0) * values.apart + _off;
    final ring = math.max(at - p.near, math.max(p.keeps, values.from - 0.3));
    final to = v.arc.middle + aside + (_offAside + p.side) / ring;
    final left = v.arc.way(libm.atan2(-nx, -nz), to) * d;
    double share(double way) => clampDouble(way / 0.9, -1, 1);
    final near = share(d - ring), around = share(left);
    final speed = values.steps.walk * 0.85 * _pace * p.haste;
    _wx = (nx * near - nz * around) * speed;
    _wz = (nz * near + nx * around) * speed;
    final all = _way(_wx, _wz);
    if (all > speed) {
      _wx *= speed / all;
      _wz *= speed / all;
    }
  }

  /// Asks the game's script for the attack.
  void asks(FoeView v) {
    if (_asked) {
      // The script had none, as for one without its weapon.
      _asked = false;
      _loseTurn(1, v);
      return;
    }
    begins = _asked = true;
    v.sinceAttack = 0;
  }

  /// Whether it asked for an attack that has not begun yet.
  bool _asked = false;

  static double _way(double x, double z) => rootOf(x * x + z * z);

  /// Goes the way of the ground to the player.
  void follow(FoeView v, double speed) {
    final way = v.ground.way(x, y, z, v.at);
    climbs = v.at[2] > 0;
    if (climb != null && v.built && way > 1.2 * away) {
      // Straight over the walls is shorter.
      climbs = true;
      return toward((v.x - x) / away, (v.z - z) / away, speed);
    }
    toward(v.at[0], v.at[1], speed);
  }

  /// Whether a block to jump on is ahead.
  bool climbs = false;

  /// Wants to go along [dx], [dz] in this frame.
  void toward(double dx, double dz, double speed) {
    _wx = dx * speed;
    _wz = dz * speed;
  }

  /// Leaves the others and the player some room.
  void _keepApart(FoeView v) {
    if (v.lane.clears(this, v)) {
      return toward(v.lane.x, v.lane.z, values.steps.walk);
    }
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final dx = x - o.x, dz = z - o.z, d = _way(dx, dz);
      if (d > 1.6 || d < 1e-3) continue;
      final k = (1.6 - d) / 1.6 * 2.6 / d;
      _wx += dx * k;
      _wz += dz * k;
    }
    final least = values.manner == Manner.press
        ? v.apart * (1 + scale) / 2
        : 1.2;
    if (away < least && away > 1e-3) {
      final k = (least - away) * 4 / away;
      _wx += (x - v.x) * k;
      _wz += (z - v.z) * k;
    }
  }

  void _go(double dt, FoeView v, double look) {
    // It does not press on into a body.
    stopLeft -= dt;
    final into = stopLeft > 0 ? _wx * stopX + _wz * stopZ : 0.0;
    if (into < 0) {
      _wx -= into * stopX;
      _wz -= into * stopZ;
    }
    final k = values.steps, stands = _wx == 0 && _wz == 0;
    final share = easeShare(dt, stands ? k.stop : k.start);
    final flies = leap?.flies ?? false;
    vx = flies ? leap!.vx : vx + (_wx - vx) * share;
    vz = flies ? leap!.vz : vz + (_wz - vz) * share;
    if (vx * vx + vz * vz < 1e-3) vx = vz = 0;
    _move(dt, v);
    // It turns with some weight.
    final turned = wrapAngle(look - _yaw);
    _yaw = wrapAngle(_yaw + clampDouble(turned, -_turns * dt, _turns * dt));
    body.update(dt, _yaw, _way(_wx, _wz), v);
  }

  void _move(double dt, FoeView v) {
    if (push.on) push.update(dt);
    if (climb case final c?) {
      if (c.isOn && push.on) c.ends();
      if (c.update(dt, v)) {
        vx = vz = 0;
        return;
      }
    }
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    final still = vx == 0 && vz == 0 && px == 0 && pz == 0;
    if (still && !feet.inAir && values.room <= 0) return;
    // Nobody is pushed or goes into those who only stand there.
    final flies = leap?.flies ?? false;
    v.crowd.clear(x + vx * dt + px, z + vz * dt + pz, flies ? 0 : 1);
    if (!push.on && !flies && values.room > 0) _clear(v, _gives * dt);
    final fromX = x, fromZ = z;
    feet.move(v.ground, v.crowd.x - x, v.crowd.z - z, dt);
    if (!feet.free) {
      // The edge of the ground turns the way around the player.
      if (!(shooter?.moves ?? false)) side = -side;
      final climber = push.on || flies ? null : climb;
      if (climber != null) {
        climber.begins(v, _wx, _wz);
      } else if (climbs && !push.on) {
        feet.jump(1.15);
      }
    }
    // The way out of the room of others takes no speed along.
    final most = math.max(_steps, _way(vx, vz));
    vx = (x - fromX - px) / dt;
    vz = (z - fromZ - pz) / dt;
    final went = _way(vx, vz);
    if (went <= most) return;
    vx *= most / went;
    vz *= most / went;
  }

  /// The speed with which it goes out of the room of the others.
  static const _gives = 5.0;

  /// The speed that its legs show in such a step when it stood.
  static const _steps = 1.5;

  /// Moves the next place out of the room of the others, [most] metres at most.
  /// One whom others come upon does not jump out from between them.
  void _clear(FoeView v, double most) {
    final c = v.crowd, room = values.room, fromX = c.x, fromZ = c.z;
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final dx = c.x - o.x, dz = c.z - o.z, d = _way(dx, dz);
      if (d >= room || d < 1e-3) continue;
      c
        ..x = o.x + dx / d * room
        ..z = o.z + dz / d * room;
    }
    final dx = c.x - fromX, dz = c.z - fromZ, d = _way(dx, dz);
    if (d <= most) return;
    c
      ..x = fromX + dx / d * most
      ..z = fromZ + dz / d * most;
  }

  /// Gives the agent its place, with the hop of a push.
  void write() {
    body.pose();
    final h = body.yaw / 2;
    _place(
      x + body.offX,
      feet.shown + push.height + body.offY,
      z + body.offZ,
      0,
      libm.sin(h),
      0,
      libm.cos(h),
    );
    _wrote.setAll(0, shown);
  }

  /// Goes on with a dying enemy. The push of the last hit ends, and it flies
  /// half as high as in the game's clip and not over the values' limit.
  void fall(double dt, FoeView v, Game game) {
    dying += dt;
    if (dying > 1.6 || !agent.exists || agent.isHidden) {
      dying = -1;
      if (body.isOn) body.stop(0);
      return;
    }
    vx = vz = 0;
    _move(dt, v);
    if (body.isOwn) {
      body.update(dt, _yaw, 0, v);
      return write();
    }
    var low = 0.0;
    if (_arm.lift(game) case final up when up >= 0 && !_blown) {
      final over = up + push.height;
      low = math.max(_flies ? 0 : up / 2, over - values.highest);
    }
    if (_blown) {
      final to = wrapAngle(_blownFrom - _yaw), most = 14 * dt;
      _yaw = wrapAngle(_yaw + clampDouble(to, -most, most));
    }
    final h = _yaw / 2;
    _place(
      x,
      feet.shown + push.height - low,
      z,
      0,
      libm.sin(h),
      0,
      libm.cos(h),
    );
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(agent)
      ..boolean(canStop)
      ..boolean(added)
      ..doubles([vx, vz, away, noHarm, stagger, sinceStop, health, held])
      ..doubles([turnTime, waited, pause, _unseen, striking, _flinches, dying])
      ..doubles([side, think, ring, _yaw])
      ..uint(row)
      ..doubles([aside, _pace, _off, _offAside, opened, _windRate, handGap])
      ..doubles([stopX, stopZ, stopLeft])
      ..boolean(_swept)
      ..boolean(isThrown)
      ..boolean(_blown)
      ..doubles([..._wrote, _blownFrom])
      ..doubles(shown)
      ..ref(_hearts)
      ..ref(_on)
      ..boolean(alive)
      ..boolean(turn)
      ..boolean(_reached)
      ..boolean(_landed)
      ..boolean(_flies)
      ..boolean(_asked)
      ..ref(_attack)
      ..ref(_flinch);
    feet.snapWrite(w);
    push.snapWrite(w);
    _arm.snapWrite(w);
    pretence.snapWrite(w);
    shooter?.snapWrite(w);
    fuse?.snapWrite(w);
    armour?.snapWrite(w);
    archer?.snapWrite(w);
    leap?.snapWrite(w);
    hat?.snapWrite(w);
    prowl?.snapWrite(w);
    climb?.snapWrite(w);
    body.snapWrite(w);
    shape.snapWrite(w);
  }

  // alloc-cold: once per restore
  /// An enemy of the values [v] from a snapshot.
  static Foe snapMake(SnapReader r, FoeValues v) {
    final a = r.ref<Agent>();
    return Foe(a, v, canStop: r.boolean(), added: r.boolean())..snapRead(r);
  }

  void snapRead(SnapReader r) {
    final a = r.doubles(), b = r.doubles(), c = r.doubles();
    vx = a[0];
    vz = a[1];
    away = a[2];
    noHarm = a[3];
    stagger = a[4];
    sinceStop = a[5];
    held = a[7];
    health = a[6];
    turnTime = b[0];
    waited = b[1];
    pause = b[2];
    _unseen = b[3];
    striking = b[4];
    _flinches = b[5];
    dying = b[6];
    side = c[0];
    think = c[1];
    ring = c[2];
    _yaw = c[3];
    row = r.uint();
    final own = r.doubles();
    aside = own[0];
    _pace = own[1];
    _off = own[2];
    _offAside = own[3];
    opened = own[4];
    _windRate = own[5];
    handGap = own[6];
    final stops = r.doubles();
    stopX = stops[0];
    stopZ = stops[1];
    stopLeft = stops[2];
    _swept = r.boolean();
    isThrown = r.boolean();
    _blown = r.boolean();
    final to = r.doubles();
    _wrote.setRange(0, 7, to);
    _blownFrom = to[7];
    shown.setAll(0, r.doubles());
    _hearts = r.ref<Watched?>();
    _on = r.ref<Watched?>();
    alive = r.boolean();
    turn = r.boolean();
    _reached = r.boolean();
    _landed = r.boolean();
    _flies = r.boolean();
    _asked = r.boolean();
    _attack = r.ref<Chore?>();
    _flinch = r.ref<Chore?>();
    feet.snapRead(r);
    push.snapRead(r);
    _arm.snapRead(r);
    pretence.snapRead(r);
    shooter?.snapRead(r);
    fuse?.snapRead(r);
    armour?.snapRead(r);
    archer?.snapRead(r);
    leap?.snapRead(r);
    hat?.snapRead(r);
    prowl?.snapRead(r);
    climb?.snapRead(r);
    body.snapRead(r);
    shape.snapRead(r);
  }

  /// The attack that plays, for the parts of its chore after a restore.
  Chore? get attack => _attack;
}

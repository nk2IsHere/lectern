// An enemy of a fight. It has its place, its steps and the times of its attacks
// from here, and its clips, its hits and its death from the game's scripts.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'archer.dart';
import 'armour.dart';
import 'body.dart';
import 'bomb.dart' show Fuse;
import 'feet.dart';
import 'gait.dart';
import 'hat.dart';
import 'leap.dart';
import 'names.dart';
import 'pretend.dart';
import 'push.dart';
import 'reach.dart';
import 'target.dart';
import 'values_fight.dart';

final _health = symbolOfLua('Health - Current');

/// An enemy.
final class Foe {
  Foe(this.agent, this.values, {this.canStop = true, this.added = false})
    : gait = Gait(values.steps) {
    body = BodyLayers(gait, stances: [?leap?.low]);
    _adopt(first: true);
  }

  final GameAgent agent;
  final FoeValues values;

  /// Whether a hit can stop its attacks at all, and whether it came beside those
  /// of the story.
  final bool canStop, added;
  final Gait gait;
  late final BodyLayers body;

  final feet = Feet();
  double get x => feet.x;
  double get y => feet.y;
  double get z => feet.z;
  double vx = 0, vz = 0;

  /// Whom it fights, null for the player, and its distance to that one in this
  /// frame. The other one is always to the player.
  Target? target;
  double away = 0, fromPlayer = 0;

  /// The speed that it wants in this frame. Dart boxes the numbers of an object
  /// after its first 64 words, thus the ones of each frame stand up here.
  double _wx = 0, _wz = 0;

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
  Controller? _attack;

  /// Whether the blow of the attack that plays got to the player, and whether it
  /// did harm.
  bool _reached = false, _landed = false;
  final _arm = MovingEdge();

  /// Set in the frame in which it begins an attack and in the one in which its
  /// arm reaches the player. The fight tells the game's scripts.
  bool begins = false, reaches = false;

  /// The seconds for which it is open after a parry.
  double opened = 0;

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

  /// Whether it gets turns to attack.
  bool get attacks => values.manner != Manner.blast;

  /// What it does while another one attacks.
  late final pretence = Pretence(values.pretend);

  /// The chore of a hit that plays, and the seconds until it fades.
  Controller? _flinch;
  double _flinches = 0;

  /// The side to which it goes around the player, and the seconds until it
  /// thinks of another.
  double _side = 1, _think = 0;

  /// The distance that it keeps while it waits, and its row in a crowd around
  /// the player, 0 for the first one.
  double _ring = 3;
  int row = 0;

  /// The angle of its place in the row against the middle of the arc.
  double aside = 0;

  /// Its own share of the speed, and how far it stands from its place in the
  /// row, to the player and to the side.
  double _pace = 1, _off = 0, _offAside = 0;

  /// The place to which a shooter goes, while it goes.
  bool _moves = false;
  double _gx = 0, _gz = 0, _goes = 0;

  /// The seconds in which a shooter does not go away from the player again.
  double _stands = 0;

  // alloc-cold: once per fight
  void begin(GameSession s, FoeView view) {
    _dress(s);
    gait.stand(_yaw);
    pause = view.dice.between(0, 0.5);
    pretence.begin(view.dice);
    _ring = view.dice.between(values.from, values.to);
    _side = view.dice.roll() < 0.5 ? -1 : 1;
    if (!values.rows) return;
    _pace = view.dice.between(1 - values.paces, 1 + values.paces);
    _off = view.dice.between(-0.3, 0.3);
    _offAside = view.dice.between(-0.25, 0.25);
  }

  // alloc-cold: once per fight
  /// Puts the clips of its steps on it.
  void _dress(GameSession s) =>
      body.start(s.runtime.engine, agent.name, agent.scene.name, s.animations);

  // alloc-cold: once per restore
  void restored(GameSession s) =>
      body.restored(s.runtime.engine, agent.name, s.animations);

  // alloc-cold: once per fight
  void end() {
    if (body.isOn) body.stop(0.15);
    if (dying >= 0 && agent.alive) {
      final h = _yaw / 2;
      agent.placeWorld(x, y, z, 0, libm.sin(h), 0, libm.cos(h));
    }
    alive = turn = false;
    dying = -1;
  }

  /// Reads whether the enemy still fights, by the [names] of the game.
  void look(GameSession s, GameNames names) {
    died = false;
    if (!agent.alive) {
      alive = false;
      dying = -1;
      return;
    }
    final p = s.propsOf(agent);
    health = switch (p.get(_health)?.value) {
      final num n => n.toDouble(),
      _ => 0,
    };
    final lives = p.get(names.on)?.value == true && health > 0 && !agent.hidden;
    if (alive && !lives) {
      died = health <= 0;
      dying = died && !agent.hidden ? 0 : -1;
      turn = begins = reaches = false;
      if (body.isOn) body.stop(0.1);
      fuse?.stop();
    } else if (lives && !body.isOn) {
      // The end of the scene before can hide one in the first frame.
      _dress(s);
    }
    alive = lives;
    if (striking >= 0 && values.arm.isNotEmpty) _readArm(s);
  }

  /// The way of its look.
  double _yaw = 0;

  /// The speed of a turn in radians per second, a quarter of a circle in a
  /// quarter of a second.
  static const _turns = 6.5;

  /// Takes the place that the game gave the agent. Its look turns by as much as
  /// the game turned it.
  void _adopt({bool first = false}) {
    final a = _now, b = _wrote;
    agent.worldInto(a, 0);
    feet.place(a[0], a[1], a[2]);
    final to = 2 * libm.atan2(a[4], a[6]);
    _yaw = first ? to : wrapAngle(_yaw + to - 2 * libm.atan2(b[4], b[6]));
    _wrote.setAll(0, a);
  }

  /// Whether something else than the fight moved the agent since [write].
  bool get _moved {
    final a = _now, b = _wrote;
    agent.worldInto(a, 0);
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
      (values.manner == Manner.press || away < 20 && (!_moves || _goes > 0.9));

  /// Whether it can have the turn now, after the last one of its manner.
  bool mayBegin(FoeView v) {
    final since = values.isFar ? v.sinceShot : v.sinceAttack;
    return since >= values.gap * v.pause * (eager ? 0.5 : 1.0);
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
    pause = 0.2;
    push.start(dx, dz, way, 0.35, 0);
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
  void attackBegan(Controller? c, FoeView view) {
    striking = 0;
    _asked = _reached = _landed = false;
    _arm.forget();
    final k = values;
    _windRate = leap != null
        ? k.strike / leap!.begins()
        : view.windup > 0
        ? math.min(k.rate, k.strike / view.windup)
        : k.rate;
    _attack = c?..timeScale = _windRate;
  }

  /// The blow did harm to the player.
  void landed() {
    _landed = true;
    final way = leap?.values.back ?? 0;
    if (way == 0) return;
    push.start(-libm.sin(_yaw), -libm.cos(_yaw), way, 0.4, 0.2);
  }

  /// A chore [c] of a hit plays for [seconds].
  void flinch(Controller c, double seconds) {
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
      _moves = false;
      _think = 0;
    }
    push.start(dx, dz, stopped ? way : way * k.pushOn, 0.4, k.hop);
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
      _flinch?.timeScale = held > 0 ? 0 : 1;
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
    away = math.sqrt(dx * dx + dz * dz);
    noHarm = math.max(0.0, noHarm - dt);
    stagger = math.max(0.0, stagger - dt);
    sinceStop = math.min(9, sinceStop + dt);
    pause = math.max(0.0, pause - dt);
    _notice(dt, v);
    if (turn) turnTime += dt;
    if (ready) waited += dt;
    _wx = _wz = 0;
    _climbs = false;
    // It looks at the player in every state, so its steps go to all sides.
    var look = libm.atan2(dx, dz);
    fuse?.update(dt, away);
    leap?.update(dt, v, busy: turn || striking >= 0);
    if (striking >= 0) {
      look = _strike(dt, look, v);
    } else if (stagger <= 0) {
      switch (values.manner) {
        case Manner.press:
          _press(dt, v);
        case Manner.shoot:
          _shoot(dt, v);
        case Manner.blast:
          final slow = fuse!.burns ? values.bomb.creeps : 1.0;
          if (away > 1) _follow(v, values.steps.walk * slow);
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
    if (striking >= k.strike) _attack?.timeScale = k.rate;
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
        _toward(sx, sz, k.steps.walk * (on ? k.lunge : k.lunge * 0.7));
      }
      if (!_reached && _reaches(v)) reaches = _reached = true;
    }
    if (striking >= k.length || (_attack?.finished ?? false)) {
      _attack?.fadeOut(0.12);
      _attack = null;
      striking = -1;
      final since = math.max(0.0, k.length - k.strikeEnd) / k.rate;
      _loseTurn(math.max(0.0, (_landed ? k.goesOn : k.again) - since), v);
      _moves = false;
      _think = 0;
    }
    // The blow itself keeps its way.
    return striking < k.follow || striking > k.strikeEnd ? look : _yaw;
  }

  final _joint = Matrix4.zero();

  /// The joints of the arm as the skeleton names them, and the hips.
  List<String>? _joints;

  // alloc-cold: once per enemy
  List<String> _findJoints(GameSession s) {
    final file = agent.data.skeleton;
    final sk = file == null ? null : s.slice.skeleton(file);
    if (sk == null) return const [];
    _rest = sk.joints.first.rest.translation.y;
    return armJoints(sk, values.arm);
  }

  /// The height of the hips at rest.
  double _rest = 0;

  /// Reads where the arm that strikes is.
  void _readArm(GameSession s) {
    final c = _attack, names = _joints ??= _findJoints(s);
    if (c == null || names.length < 3) return;
    final w = s.runtime.world, m = _joint.storage, a = _wrote;
    double px = 0, py = 0, pz = 0;
    for (var i = 0; i < 2; i++) {
      if (w.jointLocal(agent.name, names[i + 1], into: _joint) == null) return;
      // The agent stands upright, thus only its turn counts.
      final sn = 2 * a[4] * a[6], cs = 1 - 2 * a[4] * a[4];
      final size = values.size, jx = m[12] * size, jz = m[14] * size;
      final gx = a[0] + jx * cs + jz * sn, gz = a[2] - jx * sn + jz * cs;
      final gy = a[1] + m[13] * size;
      if (i == 0) {
        px = gx;
        py = gy;
        pz = gz;
        continue;
      }
      final dx = gx - px, dy = gy - py, dz = gz - pz;
      final d = math.sqrt(dx * dx + dy * dy + dz * dz);
      final k = d < 1e-3 ? 0.0 : values.armLonger / d;
      final ex = gx + dx * k, ey = gy + dy * k, ez = gz + dz * k;
      _arm.move(c.time, a[0], a[2], px, py, pz, ex, ey, ez);
    }
  }

  /// Whether the arm got to the player since the last frame. The player's body
  /// is as wide as [playerBody].
  bool _reaches(FoeView v) {
    if (!_arm.begin(values.strike, values.strikeEnd)) return false;
    final r = playerBody + values.wide;
    while (_arm.next()) {
      if (_arm.touches(v.x, v.y, v.z, r, 1.85)) return true;
    }
    return false;
  }

  static const playerBody = 0.3;

  void _press(double dt, FoeView v) {
    final k = values;
    if (turn) {
      if (leap case final l?) {
        final there = l.runs(this, v, k.steps.walk);
        _toward(l.vx, l.vz, 1);
        if (there) _begin(v);
        if (l.givesUp) _loseTurn(1, v);
      } else if (away <= k.begin) {
        _begin(v);
      } else {
        _follow(v, k.steps.walk * _pace * (away > 5 ? 1.25 : 1.0));
        if (turnTime > 6) _loseTurn(0.5, v);
      }
      return;
    }
    if (away > k.to + 2 + (row + 0.0) * k.apart) {
      _follow(v, k.steps.walk * _pace);
      return;
    }
    k.rows ? _stand(dt, v) : _flank(dt, v);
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
    final left = wrapAngle(to - libm.atan2(-nx, -nz)) * d;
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
  void _begin(FoeView v) {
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

  /// Goes around the player to the side or the back.
  void _flank(double dt, FoeView v) {
    _think -= dt;
    if (_think <= 0) {
      _think = v.dice.between(1.6, 3.4);
      _ring = v.dice.between(values.from, values.to);
      _side = _freeSide(v);
    }
    final d = math.max(away, 0.1), nx = (v.x - x) / d, nz = (v.z - z) / d;
    final from = wrapAngle(libm.atan2(-nx, -nz) - v.look);
    // One who leaps waits where the player sees it.
    final left = wrapAngle(_side * (leap == null ? 2.2 : 0.6) - from);
    // Around the player it goes the way that does not cross the front.
    final around = left.abs() < 0.2
        ? 0.0
        : (left.abs() > 2.6 ? _side : left.sign);
    final near = clampDouble((away - _ring) / 0.8, -1, 1);
    final speed = values.steps.walk * 0.85;
    _wx = (nx * near - nz * around) * speed;
    _wz = (nz * near + nx * around) * speed;
    final all = _way(_wx, _wz);
    if (all > speed) {
      _wx *= speed / all;
      _wz *= speed / all;
    }
  }

  /// The side of the player with fewer others, 1 for the left one.
  double _freeSide(FoeView v) {
    var left = 0.0;
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final a = wrapAngle(libm.atan2(o.x - v.x, o.z - v.z) - v.look);
      if (a.abs() > 0.4) left += a.sign;
    }
    if (left == 0) {
      final a = wrapAngle(libm.atan2(x - v.x, z - v.z) - v.look);
      if (a.abs() > 0.3) return a.sign;
      return v.dice.roll() < 0.5 ? -1 : 1;
    }
    return left > 0 ? -1 : 1;
  }

  void _shoot(double dt, FoeView v) {
    _goes += dt;
    _stands -= dt;
    if (turn) {
      _moves = false;
      if (turnTime > 0.1) _begin(v);
      return;
    }
    final k = values;
    if (_moves) {
      final gx = _gx - x, gz = _gz - z, d = math.sqrt(gx * gx + gz * gz);
      if (d < 0.4 || _goes > 2.5 || away < k.flee * 0.6 && _goes > 0.7) {
        _moves = false;
        _think = v.dice.between(0.2, 0.8);
      } else {
        final fast = away < k.flee + 1.5 ? 1.25 : 1.0;
        _toward(gx / d, gz / d, k.steps.walk * fast);
        return;
      }
    }
    _think -= dt;
    final far = away > k.to + 1;
    if (away < k.flee && _stands <= 0) {
      // It goes away once, and then it stands for some time.
      _stands = 2.5 + 2;
      _choose(v);
      return;
    }
    if (_think <= 0 && away >= k.flee || far) {
      _choose(v);
      return;
    }
    // Small steps to the side while it waits.
    pretence.update(dt, v.dice);
    final d = math.max(away, 0.1);
    _wx = -(v.z - z) / d * _side * k.steps.walk * 0.5;
    _wz = (v.x - x) / d * _side * k.steps.walk * 0.5;
  }

  /// Chooses the next place, the best of a few around the player.
  void _choose(FoeView v) {
    final from = libm.atan2(x - v.x, z - v.z), k = values;
    var best = double.infinity;
    for (var i = 0; i < 9; i++) {
      final a = from + v.dice.between(-1.2, 1.2);
      final r = v.dice.between(k.from, k.to);
      final off = v.ground.nearest(
        v.x + libm.sin(a) * r,
        y,
        v.z + libm.cos(a) * r,
        v.at,
      );
      if (!off.isFinite) continue;
      final px = v.at[0], pz = v.at[2];
      final ux = px - v.x, uz = pz - v.z, far = _way(px - x, pz - z);
      // A place off the edge, too near to the player or beside another enemy.
      var bad = off + math.max(0.0, k.from - _way(ux, uz)) * 2;
      bad += (far - 3.5).abs() * 0.3;
      if (v.crowd.clear(px, pz, 1.4)) bad += 2;
      final bearing = libm.atan2(ux, uz);
      for (var n = 0; n < v.foes.length; n++) {
        final o = v.foes[n];
        if (identical(o, this) || !o.alive) continue;
        final ox = o._moves ? o._gx : o.x, oz = o._moves ? o._gz : o.z;
        bad += math.max(0.0, 3 - _way(px - ox, pz - oz)) * 1.5;
        if (o.values.manner != Manner.shoot) continue;
        // Two of them shoot from two sides.
        final apart = wrapAngle(libm.atan2(ox - v.x, oz - v.z) - bearing).abs();
        bad += math.max(0.0, 1.1 - apart) * 2.5;
      }
      if (bad >= best) continue;
      best = bad;
      _gx = px;
      _gz = pz;
    }
    _moves = best.isFinite;
    _goes = 0;
    _think = v.dice.between(0.6, 1.4);
    if (v.dice.roll() < 0.5) _side = -_side;
  }

  static double _way(double x, double z) => math.sqrt(x * x + z * z);

  /// Goes the way of the ground to the player.
  void _follow(FoeView v, double speed) {
    v.ground.way(x, y, z, v.at);
    _climbs = v.at[2] > 0;
    _toward(v.at[0], v.at[1], speed);
  }

  /// Whether a block to jump on is ahead.
  bool _climbs = false;

  void _toward(double dx, double dz, double speed) {
    _wx = dx * speed;
    _wz = dz * speed;
  }

  /// Leaves the others and the player some room.
  void _keepApart(FoeView v) {
    if (v.lane.clears(this, v)) {
      return _toward(v.lane.x, v.lane.z, values.steps.walk);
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
    final least = values.manner == Manner.press ? values.near - 0.2 : 1.2;
    if (away < least && away > 1e-3) {
      final k = (least - away) * 4 / away;
      _wx += (x - v.x) * k;
      _wz += (z - v.z) * k;
    }
  }

  void _go(double dt, FoeView v, double look) {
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
    gait.update(dt, vx, vz, _yaw, _yaw, wants: _way(_wx, _wz));
    body.apply();
  }

  void _move(double dt, FoeView v) {
    if (push.on) push.update(dt);
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    final still = vx == 0 && vz == 0 && px == 0 && pz == 0;
    if (still && !feet.inAir && values.room <= 0) return;
    // Nobody is pushed or goes into those who only stand there.
    final flies = leap?.flies ?? false;
    v.crowd.clear(x + vx * dt + px, z + vz * dt + pz, flies ? 0 : 1);
    if (!push.on && !flies && values.room > 0) _clear(v);
    final fromX = x, fromZ = z;
    feet.move(v.ground, v.crowd.x - x, v.crowd.z - z, dt);
    if (!feet.free) {
      // The edge of the ground turns the way around the player.
      if (!_moves) _side = -_side;
      if (_climbs && !push.on) feet.jump(1.15);
    }
    vx = (x - fromX - px) / dt;
    vz = (z - fromZ - pz) / dt;
  }

  /// Moves the next place out of the room of the others.
  void _clear(FoeView v) {
    final c = v.crowd, room = values.room;
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final dx = c.x - o.x, dz = c.z - o.z, d = _way(dx, dz);
      if (d >= room || d < 1e-3) continue;
      c
        ..x = o.x + dx / d * room
        ..z = o.z + dz / d * room;
    }
  }

  /// Gives the agent its place, with the hop of a push.
  void write() {
    final h = body.yaw / 2;
    agent
      ..placeWorld(
        x,
        feet.shown + push.height,
        z,
        0,
        libm.sin(h),
        0,
        libm.cos(h),
      )
      ..worldInto(_wrote, 0);
  }

  /// The height of the hips over the rest in the last frame.
  double _rise = 0;

  /// Goes on with a dying enemy. The push of the last hit ends, and it flies
  /// half as high as in the game's clip and not over the values' limit.
  void fall(double dt, FoeView v, GameSession s) {
    dying += dt;
    if (dying > 1.6 || !agent.alive || agent.hidden) {
      dying = -1;
      return;
    }
    vx = vz = 0;
    _move(dt, v);
    var low = 0.0;
    final names = _joints ??= _findJoints(s);
    if (names.isNotEmpty) {
      final w = s.runtime.world;
      if (w.jointLocal(agent.name, names.first, into: _joint) != null) {
        // The pose of this frame comes later and goes on from the last one.
        final now = (_joint.storage[13] - _rest) * values.size;
        final next = 2 * now - _rise;
        _rise = now;
        final up = math.max(0.0, next), over = up + push.height;
        if (!_blown) {
          low = math.max(_flies ? 0 : up / 2, over - values.highest);
        }
      }
    }
    if (_blown) {
      final to = wrapAngle(_blownFrom - _yaw), most = 14 * dt;
      _yaw = wrapAngle(_yaw + clampDouble(to, -most, most));
    }
    final h = _yaw / 2;
    agent.placeWorld(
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
      ..doubles([_side, _think, _ring, _gx, _gz, _goes, _yaw, _stands])
      ..uint(row)
      ..doubles([aside, _pace, _off, _offAside, _rise, opened, _windRate])
      ..boolean(_blown)
      ..doubles([..._wrote, _blownFrom])
      ..boolean(alive)
      ..boolean(turn)
      ..boolean(_moves)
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
    fuse?.snapWrite(w);
    armour?.snapWrite(w);
    archer?.snapWrite(w);
    leap?.snapWrite(w);
    hat?.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
  }

  // alloc-cold: once per restore
  /// An enemy of the values [v] from a snapshot.
  static Foe snapMake(SnapReader r, FoeValues v) {
    final a = r.ref<GameAgent>();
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
    _side = c[0];
    _think = c[1];
    _ring = c[2];
    _gx = c[3];
    _gz = c[4];
    _goes = c[5];
    _yaw = c[6];
    _stands = c[7];
    row = r.uint();
    final own = r.doubles();
    aside = own[0];
    _pace = own[1];
    _off = own[2];
    _offAside = own[3];
    _rise = own[4];
    opened = own[5];
    _windRate = own[6];
    _blown = r.boolean();
    final to = r.doubles();
    _wrote.setRange(0, 7, to);
    _blownFrom = to[7];
    alive = r.boolean();
    turn = r.boolean();
    _moves = r.boolean();
    _reached = r.boolean();
    _landed = r.boolean();
    _flies = r.boolean();
    _asked = r.boolean();
    _attack = r.ref<Controller?>();
    _flinch = r.ref<Controller?>();
    feet.snapRead(r);
    push.snapRead(r);
    _arm.snapRead(r);
    pretence.snapRead(r);
    fuse?.snapRead(r);
    armour?.snapRead(r);
    archer?.snapRead(r);
    leap?.snapRead(r);
    hat?.snapRead(r);
    gait.snapRead(r);
    body.snapRead(r);
  }

  /// The attack that plays, for the parts of its chore after a restore.
  Controller? get attack => _attack;
}

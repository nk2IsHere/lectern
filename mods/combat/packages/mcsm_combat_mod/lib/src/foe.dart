// An enemy of a fight. It has its place and its steps from here, and its
// attacks, its hits and its death from the game's scripts.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreEngine, Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart';
import 'dice.dart';
import 'gait.dart';
import 'ground.dart';
import 'push.dart';
import 'values.dart';

final _enabled = symbolOfLua('Combat Character - Enabled');
final _health = symbolOfLua('Health - Current');

/// The facts of the fight that an enemy decides by.
final class FoeView {
  FoeView(this.ground, this.dice);
  Ground ground;
  final Dice dice;

  /// The place of the player.
  double x = 0, y = 0, z = 0;

  /// The factor of the setting on the pauses.
  double pause = 1;

  List<Foe> foes = const [];

  /// Kept room for the questions to the ground.
  final at = Float64List(7);
}

/// An enemy.
final class Foe {
  Foe(this.agent, this.values) : gait = Gait(values.steps) {
    body = BodyLayers(gait);
    _adopt();
  }

  final GameAgent agent;
  final FoeValues values;
  final Gait gait;
  late final BodyLayers body;

  double x = 0, y = 0, z = 0, vx = 0, vz = 0;

  /// The distance to the player in this frame.
  double away = 0;

  /// The push of the last hit.
  final push = Push();

  /// The seconds that are left without harm and without a step.
  double noHarm = 0, stagger = 0;

  /// The place as the fight wrote it last.
  final _wrote = Float64List(7);
  final _now = Float64List(7);

  /// Whether it takes part and lives.
  bool alive = true;
  double health = 0;

  /// Whether it has the turn to attack, and the seconds since it got it.
  bool turn = false;
  double turnTime = 0;

  /// The seconds that it has waited for a turn, and those before it asks for
  /// the next one.
  double waited = 0, pause = 0;

  /// The seconds in the attack that plays, or -1.
  double striking = -1;
  Controller? _attack;

  /// Whether the game's script may begin the attack now.
  bool wantsAttack = false;

  /// The side to which it goes around the player, and the seconds until it
  /// thinks of another.
  double _side = 1, _think = 0;

  /// The distance that it keeps while it waits.
  double _ring = 4;

  /// The place to which a shooter goes, while it goes.
  bool _moves = false;
  double _gx = 0, _gz = 0, _goes = 0;

  // alloc-cold: once per fight
  void begin(ChoreEngine engine, FoeView view) {
    body.start(engine, agent.name, agent.scene.name);
    gait.stand(_yaw);
    pause = view.dice.between(0.4, 1.2);
    _ring = view.dice.between(values.from, values.to);
    _side = view.dice.roll() < 0.5 ? -1 : 1;
  }

  // alloc-cold: once per fight
  void end() {
    if (body.isOn) body.stop(0.15);
    alive = turn = false;
  }

  /// Reads whether the enemy still fights.
  void look(GameSession s) {
    if (!agent.alive) {
      alive = false;
      return;
    }
    final p = s.propsOf(agent);
    health = switch (p.get(_health)?.value) {
      final num n => n.toDouble(),
      _ => 0,
    };
    alive = p.get(_enabled)?.value == true && health > 0 && !agent.hidden;
  }

  double _yaw = 0;

  /// Takes the place that the game gave the agent.
  void _adopt() {
    final a = _now;
    agent.worldInto(a, 0);
    x = a[0];
    y = a[1];
    z = a[2];
    _yaw = 2 * libm.atan2(a[4], a[6]);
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
      !turn &&
      pause <= 0 &&
      stagger <= 0 &&
      striking < 0 &&
      !_moves &&
      (values.manner == Manner.press || away > values.flee && away < 18);

  void takeTurn() {
    turn = true;
    turnTime = waited = 0;
  }

  void _loseTurn(double seconds, FoeView v) {
    turn = wantsAttack = false;
    pause = seconds * v.pause * v.dice.between(0.8, 1.25);
  }

  /// The game's script began the attack, which [c] plays.
  void attackBegan(Controller? c) {
    wantsAttack = false;
    striking = 0;
    _attack = c?..timeScale = values.rate;
  }

  /// A hit of the player pushes it along [dx], [dz] over [way].
  void hit(double dx, double dz, double way, SwordValues k, FoeView v) {
    noHarm = k.noHarm;
    stagger = k.stagger;
    push.start(dx, dz, way, 0.4, k.hop);
    if (striking >= 0) striking = -1;
    _attack = null;
    if (turn) _loseTurn(0.6, v);
    _moves = false;
    // A shooter leaves after a hit.
    if (values.manner == Manner.shoot) _think = 0;
  }

  /// Goes on by [dt] seconds.
  void update(double dt, FoeView v) {
    if (_moved) _adopt();
    final dx = v.x - x, dz = v.z - z;
    away = math.sqrt(dx * dx + dz * dz);
    noHarm = math.max(0, noHarm - dt);
    stagger = math.max(0, stagger - dt);
    pause = math.max(0, pause - dt);
    if (turn) turnTime += dt;
    if (ready) waited += dt;
    _wx = _wz = 0;
    var look = libm.atan2(dx, dz);
    if (striking >= 0) {
      look = _strike(dt, look, v);
    } else if (stagger <= 0 && !push.on) {
      values.manner == Manner.press ? _press(dt, v) : _shoot(dt, v);
      _keepApart(v);
      if (_moves && away > values.flee + 1) look = libm.atan2(_wx, _wz);
    }
    _go(dt, v, look);
  }

  /// The speed that it wants in this frame.
  double _wx = 0, _wz = 0;

  double _strike(double dt, double look, FoeView v) {
    striking += dt * values.rate;
    if (striking >= values.length || (_attack?.finished ?? false)) {
      _attack?.fadeOut(0.12);
      _attack = null;
      striking = -1;
      _loseTurn(values.pause, v);
    }
    // After a while the attack stays on its way, and a step aside is enough.
    return striking > values.follow ? gait.trunk : look;
  }

  void _press(double dt, FoeView v) {
    if (turn) {
      wantsAttack = away <= values.near + 0.1;
      if (away > values.near) {
        v.ground.way(x, y, z, v.at);
        _toward(v.at[0], v.at[1], values.steps.walk);
      }
      if (turnTime > 6) _loseTurn(0.5, v);
      return;
    }
    if (away > values.to + 2) {
      v.ground.way(x, y, z, v.at);
      _toward(v.at[0], v.at[1], values.steps.walk);
      return;
    }
    _circle(dt, v, 0.75);
  }

  /// Goes around the player at the distance of its ring.
  void _circle(double dt, FoeView v, double share) {
    _think -= dt;
    if (_think <= 0) {
      _think = v.dice.between(1.6, 3.4);
      if (v.dice.roll() < 0.45) _side = -_side;
      _ring = v.dice.between(values.from, values.to);
    }
    final d = math.max(away, 0.1), nx = (v.x - x) / d, nz = (v.z - z) / d;
    final near = clampDouble((away - _ring) / 0.8, -1, 1);
    final speed = values.steps.walk * share;
    _wx = (nx * near - nz * _side * 0.6) * speed;
    _wz = (nz * near + nx * _side * 0.6) * speed;
  }

  void _shoot(double dt, FoeView v) {
    _goes += dt;
    if (_moves) {
      final gx = _gx - x, gz = _gz - z, d = math.sqrt(gx * gx + gz * gz);
      if (d < 0.4 || _goes > 4 || away < values.flee * 0.6 && _goes > 1) {
        _moves = false;
        _think = v.dice.between(1.5, 3);
      } else {
        final fast = away < values.flee + 1 ? 1.35 : 1.0;
        _toward(gx / d, gz / d, values.steps.walk * fast);
        return;
      }
    }
    _think -= dt;
    final close = away < values.flee && _goes > 0.8, far = away > values.to + 1;
    if (!turn && (_think <= 0 || close || far)) {
      _choose(v);
      return;
    }
    if (turn) {
      wantsAttack = turnTime > 0.1;
      if (turnTime > 3) _loseTurn(0.4, v);
      return;
    }
    // Small steps to the side while it waits.
    final d = math.max(away, 0.1);
    _wx = -(v.z - z) / d * _side * values.steps.walk * 0.4;
    _wz = (v.x - x) / d * _side * values.steps.walk * 0.4;
  }

  /// Chooses the next place, the best of a few around the player.
  void _choose(FoeView v) {
    final from = libm.atan2(x - v.x, z - v.z);
    var best = double.infinity;
    for (var i = 0; i < 7; i++) {
      final a = from + v.dice.between(-1.1, 1.1);
      final r = v.dice.between(values.from, values.to);
      final off = v.ground.nearest(
        v.x + libm.sin(a) * r,
        y,
        v.z + libm.cos(a) * r,
        v.at,
      );
      if (!off.isFinite) continue;
      final px = v.at[0], pz = v.at[2];
      final toPlayer = _way(px - v.x, pz - v.z);
      final far = _way(px - x, pz - z);
      // A place off the edge, too near to the player or beside another enemy.
      var bad = off + math.max(0, values.from - toPlayer) * 2;
      bad += (far - 3.5).abs() * 0.3;
      for (var k = 0; k < v.foes.length; k++) {
        final o = v.foes[k];
        if (identical(o, this) || !o.alive) continue;
        final ox = o._moves ? o._gx : o.x, oz = o._moves ? o._gz : o.z;
        bad += math.max(0, 3 - _way(px - ox, pz - oz)) * 1.5;
      }
      if (bad >= best) continue;
      best = bad;
      _gx = px;
      _gz = pz;
    }
    _moves = best.isFinite;
    _goes = 0;
    _think = v.dice.between(1.5, 3);
    if (v.dice.roll() < 0.5) _side = -_side;
  }

  static double _way(double x, double z) => math.sqrt(x * x + z * z);

  void _toward(double dx, double dz, double speed) {
    _wx = dx * speed;
    _wz = dz * speed;
  }

  /// Leaves the others and the player some room.
  void _keepApart(FoeView v) {
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (identical(o, this) || !o.alive) continue;
      final dx = x - o.x, dz = z - o.z, d = _way(dx, dz);
      if (d > 1.6 || d < 1e-3) continue;
      final k = (1.6 - d) / 1.6 * 2.2 / d;
      _wx += dx * k;
      _wz += dz * k;
    }
    final least = values.manner == Manner.press ? values.near - 0.25 : 1.2;
    if (away < least && away > 1e-3) {
      final k = (least - away) * 4 / away;
      _wx += (x - v.x) * k;
      _wz += (z - v.z) * k;
    }
  }

  void _go(double dt, FoeView v, double look) {
    final k = values.steps, stands = _wx == 0 && _wz == 0;
    final share = easeShare(dt, stands ? k.stop : k.start);
    vx += (_wx - vx) * share;
    vz += (_wz - vz) * share;
    if (vx * vx + vz * vz < 1e-3) vx = vz = 0;
    if (push.on) push.update(dt);
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    if (vx != 0 || vz != 0 || px != 0 || pz != 0) {
      final at = v.at;
      final off = v.ground.nearest(x + vx * dt + px, y, z + vz * dt + pz, at);
      if (off.isFinite) {
        // The edge of the ground turns the way around the player.
        if (off > 0 && !_moves) _side = -_side;
        vx = (at[0] - x - px) / dt;
        vz = (at[2] - z - pz) / dt;
        x = at[0];
        y = at[1];
        z = at[2];
      }
    }
    // It turns with some weight.
    final turned = wrapAngle(look - _yaw);
    _yaw = wrapAngle(_yaw + clampDouble(turned, -8 * dt, 8 * dt));
    gait.update(dt, vx, vz, _yaw, _yaw);
    body.apply();
  }

  /// Gives the agent its place, with the hop of a push.
  void write() {
    final h = gait.hips / 2;
    agent
      ..placeWorld(x, y + push.height, z, 0, libm.sin(h), 0, libm.cos(h))
      ..worldInto(_wrote, 0);
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(agent)
      ..doubles([x, y, z, vx, vz, away, noHarm, stagger, health])
      ..doubles([turnTime, waited, pause, striking, _side, _think, _ring])
      ..doubles([_gx, _gz, _goes, _yaw])
      ..doubles([..._wrote])
      ..boolean(alive)
      ..boolean(turn)
      ..boolean(wantsAttack)
      ..boolean(_moves)
      ..ref(_attack);
    push.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    final a = r.doubles(), b = r.doubles(), c = r.doubles();
    x = a[0];
    y = a[1];
    z = a[2];
    vx = a[3];
    vz = a[4];
    away = a[5];
    noHarm = a[6];
    stagger = a[7];
    health = a[8];
    turnTime = b[0];
    waited = b[1];
    pause = b[2];
    striking = b[3];
    _side = b[4];
    _think = b[5];
    _ring = b[6];
    _gx = c[0];
    _gz = c[1];
    _goes = c[2];
    _yaw = c[3];
    _wrote.setAll(0, r.doubles());
    alive = r.boolean();
    turn = r.boolean();
    wantsAttack = r.boolean();
    _moves = r.boolean();
    _attack = r.ref<Controller?>();
    push.snapRead(r);
    gait.snapRead(r);
    body.snapRead(r);
  }
}

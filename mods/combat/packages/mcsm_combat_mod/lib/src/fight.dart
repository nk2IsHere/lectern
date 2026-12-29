// A fight that runs. It moves the player by the input, swings the sword, turns
// the camera and gives the bodies their places in each frame.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show BodyPart, Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart';
import 'controls.dart';
import 'dice.dart';
import 'foe.dart';
import 'gait.dart';
import 'ground.dart';
import 'push.dart';
import 'sword.dart';
import 'values.dart';

final _movement = symbolOfLua('Combat Character - Movement Enabled');
final _speed = symbolOfLua('Combat Character - Speed Multiplier');
final _health = symbolOfLua('Health - Current');
final _weapons = symbolOfLua('Combat Character - Weapon Agents');

/// The fight of [player] at a place with [values].
final class Fight {
  Fight(
    this.values,
    this.player,
    this.view,
    this.onHit, {
    required int seed,
    String difficulty = 'normal',
  }) : setting =
           values.difficulties[difficulty] ?? values.difficulties['normal']!,
       eyes = FoeView(OpenGround(), Dice(seed)),
       gait = Gait(values.steps),
       sword = Sword(values.sword),
       follow = FollowCamera(values.camera.followOf(values.look)) {
    body = BodyLayers(gait);
    eyes
      ..foes = foes
      ..pause = setting.pause;
  }

  final FightValues values;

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

  /// Gives the harm of a hit to an enemy, with the number of the swing. The
  /// game then plays the hit and the death.
  final void Function(Foe foe, double harm, int swing) onHit;

  final Gait gait;
  final Sword sword;
  final foes = <Foe>[];
  final FollowCamera follow;
  late final BodyLayers body;
  final controls = FightControls();

  /// The place of the player and the speed over the ground.
  double x = 0, y = 0, z = 0, vx = 0, vz = 0;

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

  /// The most health that the player had in the fight.
  double _most = 0;

  /// The chores that play on the upper body alone, for a snapshot.
  final _upper = <Controller>[];

  Ground get ground => eyes.ground;
  bool _placed = false;
  final _at = Float64List(7);

  /// The local places of the carrier and of the camera before the fight.
  final _viewWas = Float64List(14);

  // alloc-cold: once per fight
  /// Takes the player and the camera over, looking along [look] in radians.
  void begin(GameSession s, double look) {
    player.worldInto(_at, 0);
    x = _at[0];
    y = _at[1];
    z = _at[2];
    _viewWas
      ..setAll(0, _carrier.localTransform)
      ..setAll(7, view.localTransform);
    _place(s);
    gait.stand(look);
    final missing = body.start(
      s.runtime.engine,
      player.name,
      player.scene.name,
    );
    for (final m in missing) {
      s.log('Free Combat: the game has no clip $m');
    }
    follow.yaw = look;
    _factor = _number(s, _speed, 1);
    _most = _number(s, _health, 0);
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
    if (s.walkBoxesOf(player) case final b?) {
      eyes.ground = WalkGround(b, margin: values.camera.wall);
    }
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
    for (final f in foes) {
      f.end();
    }
    foes.clear();
    controls.travel.release(s);
    final v = _viewWas;
    if (view.alive) {
      view.setLocal(v[7], v[8], v[9], v[10], v[11], v[12], v[13]);
      _carrier.setLocal(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
    }
  }

  /// Set after a restore, as a snapshot does not hold the parts of the chores.
  bool _restored = false;

  /// Goes on by the frame of [s]. A paused game stands.
  void step(GameSession s) {
    final dt = s.dt * player.scene.timeScale;
    if (_restored) {
      _restored = false;
      for (final c in [..._upper]) {
        playOnUpper(s, c);
      }
    }
    if (!(dt > 0) || !player.alive) return;
    if (!_placed) _place(s);
    controls.read(s, values.look, dt);
    follow.turn(-controls.lookRight, controls.lookDown);
    for (var i = 0; i < foes.length; i++) {
      foes[i].look(s);
    }
    _heal(s, dt);
    final a = aim;
    _swing(s, dt, a);
    _walk(s, dt);
    gait.update(dt, vx, vz, a, follow.yaw);
    body.apply();
    final half = gait.hips / 2;
    player.placeWorld(x, y, z, 0, libm.sin(half), 0, libm.cos(half));
    _enemies(dt);
    final v = _choose();
    follow.update(dt, x, y, z, v.distance, v.height, v.aside, ground);
    _show();
  }

  // alloc-cold: once per enemy and fight
  /// Adds the enemy [a] of the kind [kind]. False for a kind without values.
  bool join(GameSession s, GameAgent a, String kind) {
    final v = values.foes[kind];
    if (v == null) return false;
    foes.add(Foe(a, v)..begin(s.runtime.engine, eyes));
    return true;
  }

  // alloc-cold: once per enemy and fight
  void leave(GameAgent a) {
    for (final f in foes) {
      if (identical(f.agent, a)) f.end();
    }
    foes.removeWhere((f) => identical(f.agent, a));
  }

  /// The enemy [a], or null.
  Foe? foeOf(GameAgent? a) {
    for (var i = 0; i < foes.length; i++) {
      if (identical(foes[i].agent, a)) return foes[i];
    }
    return null;
  }

  void _enemies(double dt) {
    eyes
      ..x = x
      ..y = y
      ..z = z;
    ground.lead(x, y, z);
    _turns();
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      f
        ..update(dt, eyes)
        ..write();
    }
  }

  /// Gives the free turns to those who waited the longest.
  void _turns() {
    var free = setting.turns;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive && foes[i].turn) free--;
    }
    while (free > 0) {
      Foe? next;
      for (var i = 0; i < foes.length; i++) {
        final f = foes[i];
        if (f.ready && (next == null || f.waited > next.waited)) next = f;
      }
      if (next == null) return;
      next.takeTurn();
      free--;
    }
  }

  bool _near = false;

  /// The view for the enemies around the player.
  ViewValues _choose() {
    final k = values.camera;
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
    sprinting = false;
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
  void playOnUpper(GameSession s, Controller c) {
    for (final i in s.runtime.engine.playing) {
      if (!identical(i.controller, c)) continue;
      i
        ..part = BodyPart(player.name, trunkGroups)
        ..dropsMovers = true;
    }
    _upper
      ..removeWhere((u) => u.finished)
      ..add(c);
  }

  Controller? _swinging;

  void _swing(GameSession s, double dt, double a) {
    final what = sword.update(dt);
    if (what & Sword.strikes != 0) _strike(a);
    if (what & Sword.begins != 0) _begin(s);
  }

  // alloc-cold: once per swing
  void _begin(GameSession s) {
    final clip = values.sword.swings[sword.swing];
    _swinging?.fadeOut(0.08);
    final weapon = _weapon(s);
    final c = s.playChore(
      clip.chore,
      priority: 9800,
      remap: {
        'default': player.name,
        'defaultCamera': view.name,
        'defaultWeapon': ?weapon?.name,
      },
    );
    if (c == null) return;
    c.timeScale = clip.rate;
    playOnUpper(s, c);
    _swinging = c;
  }

  // alloc-cold: once per swing
  /// The sword in the player's hand.
  GameAgent? _weapon(GameSession s) {
    final names = s.propsOf(player).get(_weapons)?.value;
    if (names is! List || names.isEmpty) return null;
    return s.scenes.findAgent('${names.first}');
  }

  /// Hits the nearest enemy in the reach along [a], and with a whole swing
  /// those beside it.
  void _strike(double a) {
    final k = values.sword;
    Foe? best;
    var least = double.infinity;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive || f.noHarm > 0) continue;
      final dx = f.x - x, dz = f.z - z, d = math.sqrt(dx * dx + dz * dz);
      if (d > k.reach) continue;
      final off = wrapAngle(libm.atan2(dx, dz) - a).abs();
      if (off > k.cone && d > 0.8) continue;
      // One near the middle of the frame counts before one that is nearer.
      final score = d + off * 1.5;
      if (score >= least) continue;
      least = score;
      best = f;
    }
    if (best == null) return;
    final whole = sword.charge > 0.9, run = sprinting && whole;
    _hit(best, sword.harm, run ? k.sprintPush : k.push);
    if (run) {
      sprinting = false;
      _spent = 0.35;
    }
    if (!whole || run) return;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (identical(f, best) || !f.alive || f.noHarm > 0) continue;
      final bx = f.x - best.x, bz = f.z - best.z;
      if (bx * bx + bz * bz > k.sweepAround * k.sweepAround) continue;
      final dx = f.x - x, dz = f.z - z;
      if (dx * dx + dz * dz > k.reach * k.reach) continue;
      _hit(f, k.sweep, k.push * 0.6);
    }
  }

  void _hit(Foe f, double harm, double way) {
    final k = values.sword, dx = f.x - x, dz = f.z - z;
    final d = math.max(1e-3, math.sqrt(dx * dx + dz * dz));
    f
      ..noHarm = k.noHarm
      ..stagger = k.stagger
      ..push.start(
        dx / d,
        dz / d,
        way * (0.4 + 0.6 * sword.charge),
        0.4,
        k.hop,
      );
    onHit(f, harm, sword.swing);
  }

  /// Gives hearts back after some time without a hit.
  void _heal(GameSession s, double dt) {
    sinceHurt = math.min(99, sinceHurt + dt);
    final k = values.hurt;
    if (sinceHurt < k.wait) return;
    final now = _number(s, _health, 0);
    if (now <= 0 || now >= _most) return;
    s.propsOf(player).set(_health, math.min(_most, now + k.heal * dt));
  }

  void _walk(GameSession s, double dt) {
    final k = values.steps, c = controls;
    _sprint(dt);
    final sn = libm.sin(follow.yaw), cs = libm.cos(follow.yaw);
    final can = s.propsOf(player).get(_movement)?.value != false;
    var top = 0.0;
    if (can) {
      // The way against the trunk decides the speed, as it decides the steps.
      final away = c.forward < 0 && c.forward.abs() * 2.2 > c.right.abs();
      top = sprinting ? k.sprint : (away ? k.back : k.walk);
      final slow = _number(s, _speed, _factor) / _factor;
      final hurt = clampDouble((sinceHurt - 0.1) / 0.5, 0, 1);
      top *= slow * (values.hurt.steps + (1 - values.hurt.steps) * hurt);
    }
    final wx = (c.forward * sn - c.right * cs) * top;
    final wz = (c.forward * cs + c.right * sn) * top;
    final share = easeShare(dt, wx == 0 && wz == 0 ? k.stop : k.start);
    vx += (wx - vx) * share;
    vz += (wz - vz) * share;
    if (vx * vx + vz * vz < 1e-4) vx = vz = 0;
    if (push.on) push.update(dt);
    final px = push.on ? push.stepX : 0.0, pz = push.on ? push.stepZ : 0.0;
    var nx = x + vx * dt + px, nz = z + vz * dt + pz;
    // An enemy stands in the way, and the player slides along it.
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      final dx = nx - f.x, dz = nz - f.z, d = math.sqrt(dx * dx + dz * dz);
      if (d >= _body || d < 1e-3) continue;
      nx = f.x + dx / d * _body;
      nz = f.z + dz / d * _body;
    }
    if (ground.nearest(nx, y, nz, _at).isFinite) {
      nx = _at[0];
      nz = _at[2];
      y = _at[1];
    }
    // The steps follow the way that a wall leaves, without the push of a hit.
    vx = (nx - x - px) / dt;
    vz = (nz - z - pz) / dt;
    x = nx;
    z = nz;
  }

  /// The least distance between the middles of two bodies.
  static const _body = 0.75;

  void _sprint(double dt) {
    final c = controls, ahead = c.forward > 0.5;
    _sinceForward = math.min(9, _sinceForward + dt);
    if (ahead && !_forward) {
      if (_sinceForward < 0.3) sprinting = true;
      _sinceForward = 0;
    }
    _forward = ahead;
    if (!ahead) sprinting = false;
    _spent = math.max(0, _spent - dt);
    if (ahead && c.sprint && _spent == 0) sprinting = true;
  }

  /// Puts the camera of the game where the follow camera is.
  void _show() {
    final f = follow, p = f.tilt / 2, w = f.yaw / 2;
    final sp = libm.sin(p), cp = libm.cos(p);
    final sy = libm.sin(w), cy = libm.cos(w);
    // A shake would else leave its last place on the camera.
    view.placeLocal(0, 0, 0, 0, 0, 0, 1);
    _carrier.placeWorld(f.x, f.y, f.z, sp * cy, cp * sy, -sp * sy, cp * cy);
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles([x, y, z, vx, vz, _sinceForward])
      ..doubles([sinceHurt, _spent, _factor, _most])
      ..doubles(_viewWas)
      ..boolean(sprinting)
      ..boolean(_forward)
      ..boolean(_near)
      ..list(foes, (f) {
        w.str(values.foes.keys.firstWhere((k) => values.foes[k] == f.values));
        f.snapWrite(w);
      })
      ..list(_upper, w.ref)
      ..ref(_swinging);
    push.snapWrite(w);
    sword.snapWrite(w);
    eyes.dice.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
    follow.snapWrite(w);
    controls.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    x = d[0];
    y = d[1];
    z = d[2];
    vx = d[3];
    vz = d[4];
    _sinceForward = d[5];
    final e = r.doubles();
    sinceHurt = e[0];
    _spent = e[1];
    _factor = e[2];
    _most = e[3];
    _viewWas.setAll(0, r.doubles());
    sprinting = r.boolean();
    _forward = r.boolean();
    _near = r.boolean();
    r.listInto(foes, () {
      final v = values.foes[r.str()]!;
      return Foe(r.ref<GameAgent>(), v)..snapRead(r);
    });
    r.listInto(_upper, r.ref<Controller>);
    _swinging = r.ref<Controller?>();
    push.snapRead(r);
    sword.snapRead(r);
    eyes.dice.snapRead(r);
    _restored = true;
    gait.snapRead(r);
    body.snapRead(r);
    follow.snapRead(r);
    controls.snapRead(r);
  }
}

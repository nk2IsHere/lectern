// The characters who are with the player in a fight and have no part in it. Each
// of them stays at a place of its own, looks at the nearest enemy and goes out of
// its way. No enemy fights them, and nobody can hit them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart';
import 'bridge.dart';
import 'dice.dart';
import 'feet.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart';
import 'hunt.dart';
import 'impact.dart' show SoundPick;
import 'shown.dart';
import 'values.dart';

/// The values of one who stays beside a fight.
final class BesideValues {
  BesideValues(ValueMap v)
    : agent = v.text('agent'),
      at = v.numbers('at', const [0, 0]),
      keeps = v.number('keeps', 3),
      runs = v.number('runs', 2),
      room = v.number('room', 1.6),
      fear = v.text('fear'),
      afraid = v.number('afraid', 6),
      from = v.number('from', 5),
      to = v.number('to', 10),
      voices = SoundPick.list(v, 'voices'),
      scared = SoundPick.list(v, 'scared'),
      steps = StepValues(v.part('steps')) {
    v.check();
  }

  /// Its name and the x and the z of its place.
  final String agent;
  final List<double> at;

  /// The distance to an enemy under which it goes away, the one under which it
  /// runs, and the one that it keeps to the player.
  final double keeps, runs, room;

  /// The clip in which it stands with an enemy nearer than [afraid].
  final String fear;
  final double afraid;

  /// The seconds between two sounds of it, its usual sounds and those with an
  /// enemy near.
  final double from, to;
  final List<SoundPick> voices, scared;

  /// Its steps, for which `walk` is the speed of a run.
  final StepValues steps;
}

/// One who stays beside [fight].
final class Beside {
  Beside(this.fight, this.values, int seed)
    : gait = Gait(values.steps),
      _dice = Dice(seed) {
    body = BodyLayers(gait, stances: [_fear]);
  }
  final Fight fight;
  final BesideValues values;
  final Gait gait;
  final Dice _dice;
  late final BodyLayers body;
  late final _fear = Stance(values.fear);

  /// The hunt of an enemy for it, where the place has one.
  late final hunt = switch (fight.values.hunted) {
    final k when k.who.isNotEmpty && k.who == values.agent => Hunt(this, k),
    _ => null,
  };

  /// The agent, or null while it is not in the scene.
  Agent? agent;

  /// Whether the game hides it, and the place where the game had it.
  bool _hidden = false;
  final _was = Float64List(7);

  final feet = Feet();
  double get x => feet.x;
  double get z => feet.z;

  /// The distance to the nearest enemy in this frame.
  double near = double.infinity;

  double _vx = 0, _vz = 0, _yaw = 0;

  /// The way that it goes now and the seconds until it thinks of another one.
  double _dx = 0, _dz = 0, _think = 0;

  /// The seconds until its next sound and those since the last one.
  double _voice = 2, _since = 9;

  // alloc-cold: once per fight
  void begin(GameSession s) {
    final name = values.agent.toLowerCase();
    for (final a in fight.player.scene.handles) {
      if (a.nameLower == name) agent = a;
    }
    final a = agent;
    if (a == null) return;
    a.liveInto(_was, 0);
    _hidden = !isShown(s, a);
    final [hx, hz] = values.at;
    fight.ground.nearest(hx, fight.y, hz, _at);
    feet.place(hx, _at[1].isFinite ? _at[1] : fight.y, hz);
    _homeX = hx;
    _homeZ = hz;
    _yaw = libm.atan2(fight.x - hx, fight.z - hz);
    gait.stand(_yaw);
    _voice = _dice.between(1.5, values.to);
    _dress(s, a);
    _show(s, a);
    _write(a);
  }

  final _at = Float64List(7);

  // alloc-cold: once per fight
  void _dress(GameSession s, Agent a) {
    final e = s.runtime.engine;
    for (final m in body.start(e, a.name, a.scene.name, s.animations)) {
      s.log('Free Combat: the game has no clip $m');
    }
  }

  void _show(GameSession s, Agent a) {
    if (isShown(s, a)) return;
    _hidden = true;
    show(s, a, true);
  }

  // alloc-cold: once per fight
  /// Gives it back to the game, where the game had it.
  void end(GameSession s) {
    body.stop();
    final a = agent, p = _was;
    agent = null;
    // The next scene can have it already, on a thing of its own.
    if (a == null || !a.alive || a.liveParent != null) return;
    a.placeWorld(p[0], p[1], p[2], p[3], p[4], p[5], p[6]);
    if (_hidden) show(s, a, false);
  }

  // alloc-cold: once per restore
  void restored(GameSession s) {
    if (agent case final a?) {
      body.restored(s.runtime.engine, a.name, s.animations);
    }
  }

  /// Goes on by [dt] seconds, after the enemies.
  void update(GameSession s, double dt) {
    final a = agent;
    if (a == null || !a.alive) return;
    _show(s, a);
    hunt?.update(s, dt);
    final was = near;
    var tx = fight.x, tz = fight.z;
    near = double.infinity;
    final foes = fight.foes;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i];
      if (!o.alive) continue;
      final d = _way(o.x - x, o.z - z);
      if (d >= near) continue;
      near = d;
      tx = o.x;
      tz = o.z;
    }
    _speak(dt, startled: was >= values.keeps && near < values.keeps);
    _think -= dt;
    if (_think <= 0) {
      _think = 0.2;
      _choose();
    }
    final k = values.steps, goes = _dx != 0 || _dz != 0;
    final runs = near < values.runs || _far > 1.2 && (hunt?.hurries ?? false);
    final speed = !goes ? 0.0 : (runs ? k.walk : k.back);
    final share = easeShare(dt, goes ? k.start : k.stop);
    _vx += (_dx * speed - _vx) * share;
    _vz += (_dz * speed - _vz) * share;
    if (_vx * _vx + _vz * _vz < 1e-3) _vx = _vz = 0;
    final fromX = x, fromZ = z;
    final hx = _hopX * _hop, hz = _hopZ * _hop;
    feet.move(fight.ground, (_vx + hx) * dt, (_vz + hz) * dt, dt);
    final movedX = (x - fromX) / dt, movedZ = (z - fromZ) / dt;
    _hop *= math.max<double>(0.0, 1 - 5 * dt);
    if (!feet.free) {
      _think = _hop = 0;
      _vx = movedX;
      _vz = movedZ;
    }
    // It looks at the enemy but for a run and on the way home.
    final ahead = goes && (runs || near > values.keeps + 2);
    final look = ahead ? libm.atan2(_dx, _dz) : libm.atan2(tx - x, tz - z);
    final turned = wrapAngle(look - _yaw);
    _yaw = wrapAngle(_yaw + clampDouble(turned, -_turns * dt, _turns * dt));
    gait.update(dt, movedX, movedZ, _yaw, _yaw, wants: goes ? speed : 0);
    final fears = !goes && near < values.afraid ? 1.0 : 0.0;
    _fear
      ..share += (fears - _fear.share) * easeShare(dt, 0.2)
      ..time += dt;
    if (_fear.share < 0.001) _fear.share = 0;
    body.apply();
    _write(a);
  }

  static const _turns = 5.0;

  static double _way(double x, double z) => rootOf(x * x + z * z);

  void _write(Agent a) {
    final h = body.yaw / 2;
    a.placeWorld(x, feet.shown, z, 0, libm.sin(h), 0, libm.cos(h));
  }

  /// The speed of a hop to the side and its direction.
  double _hop = 0, _hopX = 0, _hopZ = 0;

  /// It hops to the side of the blow of [o].
  void hops(Foe o) {
    final dx = x - o.x, dz = z - o.z, d = math.max(0.1, _way(dx, dz));
    final side = _dice.roll() < 0.5 ? -1 : 1;
    feet.jump(0.4);
    _hop = 4.5;
    _hopX = (dx * 0.4 - dz * side) / d;
    _hopZ = (dz * 0.4 + dx * side) / d;
  }

  /// It jumps once with joy.
  void jumps() => feet.jump(0.7);

  /// The place where it wants to be.
  double _homeX = 0, _homeZ = 0;

  /// How far it is from there.
  double get _far => _way(_homeX - x, _homeZ - z);

  /// Chooses the best of some ways, one of which is to stay.
  void _choose() {
    const step = 0.9;
    final h = hunt, wants = h != null && h.wants();
    _homeX = wants ? h.goalX : values.at[0];
    _homeZ = wants ? h.goalZ : values.at[1];
    var best = _bad(x, z) - 0.15;
    final hadX = _dx, hadZ = _dz;
    _dx = _dz = 0;
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6, dx = libm.sin(a), dz = libm.cos(a);
      if (!fight.ground.step(x, feet.y, z, dx * step, dz * step, _at)) continue;
      // It does not turn back without a reason.
      final bad =
          _bad(x + dx * step, z + dz * step) - (dx * hadX + dz * hadZ) * 0.1;
      if (bad >= best) continue;
      best = bad;
      _dx = dx;
      _dz = dz;
    }
  }

  /// How bad the place [px], [pz] is for it.
  double _bad(double px, double pz) {
    final k = values, f = fight, limits = f.values.place.limits;
    var bad = 0.0;
    final foes = f.foes;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i];
      // The one that hunts it has it at the tree.
      if (!o.alive || identical(o, hunt?.hunter)) continue;
      final near = k.keeps + 0.4 - _way(o.x - px, o.z - pz);
      if (near > 0) bad += near * near;
    }
    bad += 2 * math.max<double>(0.0, k.room - _way(f.x - px, f.z - pz));
    final home = _way(_homeX - px, _homeZ - pz);
    // Some way from its place is as good as the place.
    bad +=
        (hunt?.isOn ?? false ? 1.2 : 0.3) * math.max<double>(0.0, home - 0.4);
    if (!limits.isEmpty && !limits.holds(px, pz)) bad += 6;
    return bad;
  }

  /// Lets one hear it now and then, and as an enemy comes near.
  void _speak(double dt, {required bool startled}) {
    if (hunt?.isOn ?? false) return;
    _voice -= dt;
    _since += dt;
    final now = startled && _since > 2.5;
    if (_voice > 0 && !now) return;
    _voice = _dice.between(values.from, values.to);
    _since = 0;
    final afraid = near < values.afraid;
    final away = _way(fight.x - x, fight.z - z);
    fight.impact.says(
      afraid ? values.scared : values.voices,
      math.max(0.3, 1 - away / 16),
    );
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(agent)
      ..boolean(_hidden)
      ..doubles(_was)
      ..doubles([near, _vx, _vz, _yaw, _dx, _dz, _think, _voice, _since])
      ..f64(_fear.time)
      ..doubles([_hop, _hopX, _hopZ, _homeX, _homeZ]);
    _dice.snapWrite(w);
    feet.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
    hunt?.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    agent = r.ref<Agent?>();
    _hidden = r.boolean();
    _was.setAll(0, r.doubles());
    final d = r.doubles();
    near = d[0];
    _vx = d[1];
    _vz = d[2];
    _yaw = d[3];
    _dx = d[4];
    _dz = d[5];
    _think = d[6];
    _voice = d[7];
    _since = d[8];
    _fear.time = r.f64();
    final h = r.doubles();
    _hop = h[0];
    _hopX = h[1];
    _hopZ = h[2];
    _homeX = h[3];
    _homeZ = h[4];
    _dice.snapRead(r);
    feet.snapRead(r);
    gait.snapRead(r);
    body.snapRead(r);
    hunt?.snapRead(r);
  }
}

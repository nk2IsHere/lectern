// The creeper, which is no fighter but a bomb. It goes to the player, a hit or
// the player's nearness lights its fuse, and its blast hits everybody.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blast.dart';
import 'fight.dart';
import 'foe.dart';
import 'impact.dart' show SoundPick;
import 'values.dart';

/// The values of a bomb.
final class BombValues {
  BombValues(ValueMap v)
    : time = v.number('time', 1.5),
      lights = v.number('lights', 2.6),
      stops = v.number('stops', 5),
      creeps = v.number('creeps', 0.3),
      thrown = v.number('thrown', 1.6),
      radius = v.number('radius', 3),
      whole = v.number('whole', 2),
      points = v.number('points', 3),
      takes = v.number('takes', 3),
      staggers = v.number('staggers', 5),
      push = v.number('push', 2.8),
      throws = v.number('throws', 4.2),
      hop = v.number('hop', 0.5),
      swells = v.number('swells', 0.25),
      flash = v.text('flash'),
      effect = v.text('effect'),
      at = v.text('at'),
      hiss = SoundPick.list(v, 'hiss'),
      sounds = SoundPick.list(v, 'sounds'),
      blast = BlastValues(v.part('blast')) {
    v.check();
  }

  /// The seconds of the fuse.
  final double time;

  /// The distance to the player at which it lights itself, and the one at which
  /// it goes out again. A fuse that a hit lit burns on.
  final double lights, stops;

  /// Its speed with a burning fuse against the usual one, and the factor of the
  /// way by which a hit throws it.
  final double creeps, thrown;

  /// The distance within which the blast hits the player, and the one up to which
  /// it does so with its whole power.
  final double radius, whole;

  /// The harm to an enemy in whole swings of the player, the distance within
  /// which one takes it and the one up to which it staggers.
  final double points, takes, staggers;

  /// The way by which the blast pushes the player, the one by which it throws an
  /// enemy beside it and the height of that.
  final double push, throws, hop;

  /// The share by which it swells.
  final double swells;

  /// The chore of its light, which loops, that of the blast and the agent that
  /// has to be at the place of it.
  final String flash, effect, at;
  final List<SoundPick> hiss, sounds;

  /// Its light and what flies out of the ground.
  final BlastValues blast;
}

/// The fuse of one bomb.
final class Fuse {
  Fuse(this.values);
  final BombValues values;

  /// The seconds for which it burns, or -1.
  double since = -1;
  bool _byHit = false;
  bool get burns => since >= 0;

  /// Whether the fight has to show that it burns, and set in the frame of the
  /// blast.
  bool lit = false, bursts = false;

  /// Whether it is over. Such a bomb is gone.
  bool isOver = false;
  Controller? _flash;

  /// The part of the blast's power that gets to the player.
  double part = 0;

  void light({required bool byHit}) {
    if (isOver) return;
    _byHit |= byHit;
    if (burns) return;
    since = 0;
    lit = true;
  }

  /// Another blast lights it, and it follows a moment later.
  void chain() {
    light(byHit: true);
    since = math.max(since, values.time - 0.35);
  }

  // alloc-cold: once per fuse
  /// The chore [c] of the light plays.
  void plays(Controller? c) => _flash = c?..looping = true;

  // alloc-cold: once per fuse
  void stop() {
    _flash?.fadeOut(0.1);
    _flash = null;
    since = -1;
    _byHit = lit = false;
  }

  /// Goes on by [dt] seconds at the distance [away] from the player.
  void update(double dt, double away) {
    bursts = false;
    if (!burns) {
      if (away < values.lights) light(byHit: false);
      return;
    }
    since += dt;
    if (!_byHit && away > values.stops) return stop();
    _flash?.timeScale = 1 + 3 * _late;
    if (since < values.time) return;
    stop();
    bursts = isOver = true;
  }

  /// The share of the last half of a second that is over.
  double get _late => math.max(0, 1 - (values.time - since) / 0.5);

  /// The size of the body. It beats a little, and at the end it swells.
  double get size {
    if (!burns) return 1;
    final t = since / values.time, late = _late;
    final beat = 0.5 + 0.5 * math.sin(t * t * 26);
    return 1 + values.swells * (0.25 * t * beat * (1 - late) + late);
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([since, part])
    ..boolean(_byHit)
    ..boolean(lit)
    ..boolean(isOver)
    ..ref(_flash);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    part = d[1];
    _byHit = r.boolean();
    lit = r.boolean();
    isOver = r.boolean();
    _flash = r.ref<Controller?>();
  }
}

// alloc-cold: once per blast
/// The bomb [o] of the fight [f] goes off. It throws everybody near it.
void burst(Fight f, Foe o) {
  final k = o.values.bomb;
  double power(double d) => d <= k.whole
      ? 1
      : math.max(0, 1 - (d - k.whole) / (k.radius - k.whole + 0.01)) * 0.7;
  // The scripts take the dead out of the list.
  for (final e in [...f.foes]) {
    if (identical(e, o) || !e.alive) continue;
    final dx = e.x - o.x, dz = e.z - o.z, d = math.sqrt(dx * dx + dz * dz);
    if (d > k.staggers) continue;
    final way = math.max(d, 0.1), ex = dx / way, ez = dz / way;
    if (d > k.takes) {
      if (e.fuse != null) continue;
      e.open(0.7, ex, ez, 0.4 + 0.9 * (1 - d / k.staggers));
      f.tells.opened(e);
      continue;
    }
    // One beside it flies farther.
    final near = 1 - 0.4 * d / k.takes;
    e.blast(ex, ez, k.throws * near, k.hop * near);
    e.fuse != null ? e.fuse!.chain() : f.tells.blasted(e, k.points);
  }
  final fuse = o.fuse!..part = power(o.away);
  final dx = f.x - o.x, dz = f.z - o.z;
  final cx = f.follow.x - o.x, cz = f.follow.z - o.z;
  final far = math.max(0.1, math.sqrt(cx * cx + cz * cz)), see = k.blast;
  final push = see.camera * math.max(0, 1 - o.away / see.far);
  f.impact.away(cx / far, cz / far, push);
  if (fuse.part > 0 && f.canBeHurt) {
    // A shield before it takes the most of it.
    if (f.hands.stops(-dx, -dz)) {
      f.hands.block(null, dx, dz);
    } else {
      final way = math.max(o.away, 0.1);
      f.push.start(dx / way, dz / way, k.push * fuse.part, 0.45, 0.3);
      f.tells.reached(o);
    }
  }
  f.impact.says(k.sounds, 1);
  f.tells.bursts(o);
}

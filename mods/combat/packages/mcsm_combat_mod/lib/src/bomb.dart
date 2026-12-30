// The creeper, which is no fighter but a bomb. It goes to the player, a hit or
// the player's nearness lights its fuse, and its blast hits everybody.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blast.dart';
import 'fight.dart';
import 'foe.dart';
import 'friend.dart';
import 'gait.dart' show rootOf;
import 'impact.dart' show SoundPick;
import 'thrown.dart' show Blow;
import 'values.dart';

/// The values of a bomb.
final class BombValues {
  BombValues(ValueMap v)
    : time = v.number('time', 1.5),
      lights = v.number('lights', 2.6),
      stops = v.number('stops', 5),
      creeps = v.number('creeps', 0.3),
      thrown = v.number('thrown', 1.6),
      points = v.number('points', 3),
      takes = v.number('takes', 3),
      staggers = v.number('staggers', 5),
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

  /// The harm to an enemy in whole swings of the player, the distance within
  /// which one takes it and the one up to which it staggers.
  final double points, takes, staggers;

  /// The way by which the blast throws an enemy beside it, and the height.
  final double throws, hop;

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

  /// The part of the blast's harm that gets to the player.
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

  /// Goes on by [dt] seconds at the distance [away] from the player. It does not
  /// light itself while it is [quiet].
  void update(double dt, double away, {required bool quiet}) {
    bursts = false;
    if (!burns) {
      if (!quiet && away < values.lights) light(byHit: false);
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
  double get _late => math.max(0.0, 1 - (values.time - since) / 0.5);

  /// The size of the body. It beats a little, and at the end it swells.
  double get size {
    if (!burns) return 1;
    final t = since / values.time, late = _late;
    final beat = 0.5 + 0.5 * libm.sin(t * t * 26);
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
  explode(
    f,
    k,
    o.x,
    o.z,
    (k.takes, k.staggers, k.throws),
    of: o,
    harms: (blow) {
      o.fuse!.part = switch (blow) {
        Blow.fall => 1,
        Blow.stagger => 0.5,
        _ => 0,
      };
      if (o.fuse!.part > 0 && f.canBeHurt) f.tells.reached(o);
    },
  );
  f.tells.bursts(o);
}

/// The distances within which a blast takes and staggers one, and the way by
/// which it throws one beside it.
typedef BlastSize = (double, double, double);

// alloc-cold: once per blast
/// A blast with the values [k] and the [size] at [x], [z]. It throws everybody
/// near it but for the bomb [of]. A dead one is one of [by] or of the player.
/// It [harms] the player by what it does to him, and only throws him without that.
void explode(
  Fight f,
  BombValues k,
  double x,
  double z,
  BlastSize size, {
  Foe? of,
  Friend? by,
  void Function(Blow blow)? harms,
}) {
  final (takes, staggers, throws) = size;
  // The scripts take the dead out of the list.
  for (final e in [...f.foes]) {
    if (identical(e, of) || !e.alive) continue;
    final dx = e.x - x, dz = e.z - z, d = rootOf(dx * dx + dz * dz);
    if (d > staggers) continue;
    final way = math.max(d, 0.1), ex = dx / way, ez = dz / way;
    if (d > takes) {
      if (e.fuse != null) continue;
      e.open(0.7, ex, ez, 0.4 + 0.9 * (1 - d / staggers));
      f.tells.opened(e);
      continue;
    }
    if (e.armour?.isWhole ?? false) f.tells.breaks(e);
    // One beside it flies farther.
    final near = 1 - 0.4 * d / takes;
    e.blast(ex, ez, throws * near, k.hop * near);
    if (e.fuse case final u?) {
      u.chain();
    } else if (by == null || by.friends.takes(e, k.points)) {
      f.tells.blasted(e, k.points);
    }
  }
  final dx = f.x - x, dz = f.z - z;
  var away = rootOf(dx * dx + dz * dz), covered = false;
  if (f.blocks.all.isNotEmpty) {
    // One on a pillar is farther away, and a block between them is as good as a
    // shield.
    final y = of?.y ?? f.feet.ground, high = f.y - y;
    away = rootOf(away * away + high * high);
    covered = f.blocks.between(x, y + 0.8, z, f.x, f.y + 1.1, f.z) != null;
  }
  final cx = f.follow.x - x, cz = f.follow.z - z;
  final far = math.max(0.1, rootOf(cx * cx + cz * cz)), see = k.blast;
  final push = see.camera * math.max(0.0, 1 - away / see.far);
  f.impact.away(cx / far, cz / far, push);
  // Who dodges it feels the shake alone.
  final blow = f.dodge.isSafe
      ? Blow.none
      : f.thrown.blowAt(away, guarded: covered || f.hands.stops(-dx, -dz));
  harms?.call(blow);
  final way = math.max(away, 0.1);
  f.thrown.meets(blow, dx / way, dz / way, away);
  f.impact.says(k.sounds, 1);
}

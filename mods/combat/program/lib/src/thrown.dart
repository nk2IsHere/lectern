// What a blast does to the player. Near it the player flies back, lands on the
// back and gets up. Farther away the blast makes the player stagger or flinch, and
// a raised shield takes it.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'values.dart';

/// What a blast does to the player, by the distance.
enum Blow { none, flinch, slide, stagger, fall }

/// A clip of the whole body from one time of it to another one.
final class ThrownClip {
  ThrownClip(ValueMap v, String clip, double from, double to)
    : clip = v.text('clip', clip),
      from = v.number('from', from),
      to = v.number('to', to) {
    v.check();
  }
  final String clip;
  final double from, to;

  /// The time of the clip for the share [u] of its part.
  double at(double u) => from + (to - from) * clampDouble(u, 0, 1);
}

/// The values of a player whom a blast meets.
final class ThrownValues {
  ThrownValues(ValueMap v)
    : falls = v.number('falls', 2.5),
      staggers = v.number('staggers', 5),
      flinches = v.number('flinches', 9),
      way = v.number('way', 2.8),
      hop = v.number('hop', 0.7),
      flies = v.number('flies', 0.45),
      lies = v.number('lies', 0.1),
      rises = v.number('rises', 0.55),
      after = v.number('after', 0.5),
      fall = ThrownClip(
        v.part('fall'),
        'skM1_minecraftGMStandActionHitBack_toLayOnBack',
        0.36,
        0.78,
      ),
      rise = ThrownClip(
        v.part('rise'),
        'skM1_minecraftGMLayOnBack_toStandAction',
        0.36,
        1.2,
      ),
      back = v.number('back', 1.2),
      holds = v.number('holds', 0.5),
      sways = v.angle('sways', 26),
      flinch = v.angle('flinch', 13),
      slides = v.number('slides', 1),
      shake = v.number('shake', 0.4),
      turn = v.angle('turn', 1.5),
      up = v.number('up', 0.12),
      far = v.number('far', 14),
      dull = v.number('dull', 0.5),
      dulls = v.number('dulls', 1) {
    v.check();
  }

  /// The distances up to which the player falls, staggers and flinches.
  final double falls, staggers, flinches;

  /// The way of a fall and its height, and the seconds in the air, on the ground
  /// and until the player stands.
  final double way, hop, flies, lies, rises;

  /// The seconds after a fall in which nothing harms the player.
  final double after;

  /// The clips of a fall and of getting up. The second one goes on where the
  /// first one ends.
  final ThrownClip fall, rise;

  /// The way of a stagger, the seconds of it without a swing, and how far the
  /// trunk leans back in it and in a flinch.
  final double back, holds, sways, flinch;

  /// The way over which the feet slide behind a raised shield.
  final double slides;

  /// The seconds of a shake of the camera beside a blast, its most turn and its
  /// most way up, and the distance at which there is none.
  final double shake, turn, up, far;

  /// The share of the loudness of all sounds after a near blast, and the seconds
  /// for which it holds.
  final double dull, dulls;
}

/// The player of [fight] and the last blast.
final class Thrown {
  Thrown(this.fight);
  final Fight fight;
  ThrownValues get values => fight.values.thrown;

  Blow blow = Blow.none;

  /// The seconds since it.
  double since = 9;

  /// The falls so far.
  int falls = 0;

  /// The direction away from the blast.
  double _dx = 0, _dz = 0;

  /// The share of the shake, 0 to 1, and the seconds since the blast that shook,
  /// and whether the ears ring from it.
  double _shakes = 0, _sinceShake = 9;
  bool _rings = false;

  /// The seconds in which nothing harms the player after a fall.
  double _safe = 0;

  /// The step of this frame and the height of the body over the ground.
  double stepX = 0, stepZ = 0, height = 0;

  double get _down => values.flies + values.lies + values.rises;

  /// Whether the player lies or flies, with a clip on the whole body.
  bool get isDown => blow == Blow.fall && since < _down;

  /// Whether the player has no steps and no swing.
  bool get holds => isDown || blow == Blow.stagger && since < values.holds;

  /// Whether the player can leave the ground by a dodge.
  bool get mayDodge => !isDown || since >= values.flies + 0.04;

  bool get isSafe => isDown || _safe > 0;

  /// The share of the fall's clips in the pose, 0 to 1.
  double get share {
    if (blow != Blow.fall) return 0;
    final left = (_down + _fades - since) / _fades;
    final k = clampDouble(math.min(since / 0.06, left), 0, 1);
    return k * k * (3 - 2 * k);
  }

  static const _fades = 0.16;

  /// The first of the clips among those that cover the player's body.
  int get _clips => fight.values.dodge.moves.length;

  /// The turn of a body that stands along [hips]. It flies with its front to the
  /// blast.
  double turned(double hips) {
    final to = wrapAngle(libm.atan2(-_dx, -_dz) - hips);
    return hips + to * share * clampDouble(since / 0.16, 0, 1);
  }

  /// What a blast at the distance [away] does. A raised shield stops it with
  /// [guarded].
  Blow blowAt(double away, {required bool guarded}) {
    final k = values;
    if (away > k.flinches) return Blow.none;
    if (away > k.staggers) return Blow.flinch;
    if (guarded) return Blow.slide;
    return away > k.falls ? Blow.stagger : Blow.fall;
  }

  // alloc-cold: once per blast
  /// A blast goes off at the distance [away] in the direction against [dx], [dz]
  /// and does [now] to the player.
  void meets(Blow now, double dx, double dz, double away) {
    final k = values, f = fight;
    final part = (k.far - away) / math.max(0.1, k.far - k.falls);
    if (part <= 0) return;
    _shakes = math.min(1, part * part);
    _sinceShake = 0;
    _rings = away <= k.staggers;
    // One who lies already stays there.
    if (isSafe || now == Blow.none) return;
    blow = now;
    since = 0;
    _dx = dx;
    _dz = dz;
    switch (now) {
      case Blow.slide:
        f.hands.block(null, dx, dz);
        f.push.start(dx, dz, k.slides, 0.4, 0, flies: true);
      case Blow.fall || Blow.stagger:
        f
          ..sprinting = false
          ..attack.cancel()
          ..hands.cancel()
          ..push.stop();
        if (now == Blow.fall) falls++;
      case Blow.flinch || Blow.none:
    }
  }

  // alloc-cold: once per dodge
  /// A dodge ends it.
  void stop() {
    if (isDown) _safe = values.after;
    if (blow == Blow.fall || blow == Blow.stagger) blow = Blow.none;
    stepX = stepZ = height = 0;
  }

  /// Goes on by [dt] seconds, before the player's step.
  void update(double dt) {
    final k = values, was = isDown, from = since;
    since = math.min(9, since + dt);
    _sinceShake = math.min(9, _sinceShake + dt);
    _safe = math.max(0.0, _safe - dt);
    if (was && !isDown) _safe = k.after;
    stepX = stepZ = height = 0;
    _shake(k);
    fight.body.sway = 0;
    switch (blow) {
      case Blow.fall:
        _fly(k, from);
      case Blow.stagger:
        // The feet step back below it.
        final way = k.back * (_part(since / 0.42) - _part(from / 0.42));
        stepX = _dx * way;
        stepZ = _dz * way;
        _lean(k.sways, 0.09, 0.5);
      case Blow.flinch:
        _lean(k.flinch, 0.06, 0.32);
      case Blow.none || Blow.slide:
    }
  }

  /// The share of a way after the share [u] of its time, fast at first.
  static double _part(double u) {
    final left = 1 - clampDouble(u, 0, 1);
    return 1 - left * rootOf(left);
  }

  /// Leans the trunk away from the blast by [angle], in [there] seconds, and
  /// back until [ends].
  void _lean(double angle, double there, double ends) {
    if (since >= ends) return;
    final u = since < there ? since / there : (ends - since) / (ends - there);
    fight.body
      ..sway = angle * u * u * (3 - 2 * u)
      ..swayTo = libm.atan2(_dx, _dz);
  }

  void _fly(ThrownValues k, double from) {
    final f = fight, part = share;
    if (part == 0 && !isDown) {
      f.body.cover(_clips + 1, k.rise.to, 0, 0);
      blow = Blow.none;
      return;
    }
    final way = k.way * (_part(since / k.flies) - _part(from / k.flies));
    stepX = _dx * way;
    stepZ = _dz * way;
    final u = since / k.flies;
    if (u < 1) {
      height = 4 * k.hop * u * (1 - u);
    } else if (from < k.flies) {
      f.tells.sound(f.values.jump.land, 1);
    }
    final lain = k.flies + k.lies;
    if (since < lain) {
      f.body.cover(_clips, k.fall.at(u), part, 0);
    } else {
      f.body.cover(_clips + 1, k.rise.at((since - lain) / k.rises), part, 0);
    }
  }

  /// Shakes the camera, less and less.
  void _shake(ThrownValues k) {
    final t = _sinceShake;
    if (_shakes <= 0 || t >= k.shake) return;
    final left = 1 - t / k.shake, all = _shakes * left * left;
    fight.camera
      ..shakeTurn = k.turn * all * libm.sin(t * 68)
      ..shakeTilt = k.turn * all * libm.cos(t * 57)
      ..shakeUp = k.up * all * libm.sin(t * 61);
  }

  /// The share of their loudness that all sounds have now. The blast itself is
  /// heard whole.
  double get loudness {
    if (!_rings) return 1;
    final k = values, t = _sinceShake - 0.22;
    if (t < 0) return 1;
    final u = t < k.dulls ? t / 0.08 : 1 - (t - k.dulls) / 0.5;
    return 1 - (1 - k.dull) * clampDouble(u, 0, 1);
  }

  void snapWrite(SnapWriter w) => w
    ..uint(blow.index)
    ..doubles([since, _dx, _dz, _shakes, _sinceShake, _safe, height])
    ..int_(falls)
    ..boolean(_rings);

  void snapRead(SnapReader r) {
    blow = Blow.values[r.uint()];
    final d = r.doubles();
    since = d[0];
    _dx = d[1];
    _dz = d[2];
    _shakes = d[3];
    _sinceShake = d[4];
    _safe = d[5];
    height = d[6];
    falls = r.int_();
    _rings = r.boolean();
  }
}

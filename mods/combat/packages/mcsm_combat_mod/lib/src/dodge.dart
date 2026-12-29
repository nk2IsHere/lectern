// The dodge of the player, a quick roll or step in the direction that is held.
import 'dart:math' as math;

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show wrapAngle;
import 'impact.dart' show SoundPick;
import 'values.dart';
import 'values_fight.dart' show Manner;

/// A clip of the whole body for a dodge to one side of it.
final class DodgeClip {
  DodgeClip(ValueMap v)
    : clip = v.text('clip'),
      goes = v.angle('goes', 90),
      from = v.number('from', 0),
      to = v.number('to', 0.5),
      ends = v.number('ends', 0.8) {
    v.check();
  }
  final String clip;

  /// The way of the clip as the body sees it, to the left of its front.
  final double goes;

  /// The part of the clip, in its seconds, that plays while the player moves,
  /// and the end of that in which the body leaves it.
  final double from, to, ends;
}

/// The values of a dodge.
final class DodgeValues {
  DodgeValues(ValueMap v)
    : way = v.number('way', 2.2),
      time = v.number('time', 0.28),
      safe = v.number('safe', 0.2),
      again = v.number('again', 0.5),
      early = v.number('early', 0.15),
      late = v.number('late', 0.15),
      opens = v.number('opens', 0.6),
      begins = v.number('begins', 0.05),
      fades = v.number('fades', 0.22),
      left = DodgeClip(v.part('left')),
      right = DodgeClip(v.part('right')),
      sounds = SoundPick.list(v, 'sounds') {
    v.check();
  }

  /// The way, the seconds that it takes, those of them without harm and those
  /// from one dodge to the next.
  final double way, time, safe, again;

  /// The seconds for which a press waits until the player can dodge.
  final double early;

  /// A dodge at most this many seconds before a blow opens the enemy, for
  /// [opens] seconds.
  final double late, opens;

  /// The seconds until the body has the pose of the clip, and those after the
  /// way in which it leaves it.
  final double begins, fades;

  /// The clips of a dodge to the left and to the right of the body.
  final DodgeClip left, right;
  final List<SoundPick> sounds;

  /// Whether the body has clips for it.
  bool get hasClips => left.clip.isNotEmpty && right.clip.isNotEmpty;

  // alloc-cold: once per fight
  /// The names of the clips.
  List<String> get clips => hasClips ? [left.clip, right.clip] : const [];
}

/// The dodge of a fight's player.
final class Dodge {
  Dodge(this.fight);
  final Fight fight;
  DodgeValues get values => fight.values.dodge;

  /// The seconds since the last one began, and those since a press that waits,
  /// or -1.
  double since = 9, _press = -1;

  /// The dodges so far.
  int count = 0;

  /// The direction of the last one, and the way in which the body lies in it.
  double _dx = 0, _dz = 1, _yaw = 0;

  /// Whether the body rolls to its left side.
  bool _left = true;

  /// The step of this frame.
  double stepX = 0, stepZ = 0;

  /// The enemies whose blow was about to land as it began.
  final _missed = <Foe>[];

  /// Whether the player moves, and whether nothing harms the player.
  bool get moves => since < values.time;
  bool get isSafe => since < values.safe;

  /// Set in the first frame after the way.
  bool ends = false;

  /// The share of the pose of the clip in the body.
  double get share {
    final k = values;
    final a = moves ? since / k.begins : 1 - (since - k.time) / k.fades;
    final t = math.min(1.0, math.max(0.0, a));
    return t * t * (3 - 2 * t);
  }

  /// The turn of a body that stands along [hips].
  double turned(double hips) => hips + wrapAngle(_yaw - hips) * share;

  void press() => _press = 0;

  /// Goes on by [dt] seconds.
  void update(double dt) {
    final k = values, f = fight, had = moves;
    since = math.min(9, since + dt);
    ends = had && !moves;
    if (_press >= 0) {
      final free = since >= k.again && !f.feet.inAir && !f.stamina.tired;
      if (free) {
        _begin();
      } else {
        _press += dt;
        if (_press > k.early) _press = -1;
      }
    }
    _open();
    stepX = stepZ = 0;
    if (since - dt < k.time) {
      final way = k.way * (_done(since) - _done(since - dt));
      stepX = _dx * way;
      stepZ = _dz * way;
    }
    _pose(dt);
  }

  /// The share of the way after [t] seconds. It is the fastest at the beginning.
  double _done(double t) {
    final left = 1 - math.min(1, math.max(0, t / values.time));
    return 1 - left * math.sqrt(left);
  }

  /// Gives the body the clip, which goes on while the body leaves it.
  void _pose(double dt) {
    final k = values, over = since - k.time;
    if (over - dt > k.fades || !k.hasClips) return;
    final c = _left ? k.left : k.right;
    final at = over < 0
        ? c.from + (c.to - c.from) * since / k.time
        : c.to + (c.ends - c.to) * math.min(1, over / k.fades);
    fight.body
      ..covered = share
      ..cover(_left ? 0 : 1, at, share)
      ..cover(_left ? 1 : 0, 0, 0);
  }

  // alloc-cold: once per dodge
  void _begin() {
    final f = fight, c = f.controls, k = values;
    _press = -1;
    since = 0;
    count++;
    final still = c.right * c.right + c.forward * c.forward < 0.1;
    final off = still ? math.pi : libm.atan2(-c.right, c.forward);
    final way = f.follow.yaw + off;
    _dx = libm.sin(way);
    _dz = libm.cos(way);
    _left = off >= 0;
    _yaw = wrapAngle(way - (_left ? k.left : k.right).goes);
    f
      ..stamina.use(f.values.stamina.dodge)
      ..sprinting = false
      ..attack.cancel()
      ..hands.cancel()
      ..impact.plays(k.sounds);
    _missed.clear();
    for (final o in f.foes) {
      final press = o.values.manner == Manner.press;
      if (!o.alive || o.striking < 0 || !press) continue;
      final left = leftOf(o);
      if (left > 0 && left <= k.late && o.away < o.values.begin + 0.5) {
        _missed.add(o);
      }
    }
  }

  /// The seconds until the blow of [o] lands, or 0 without one. The arm needs
  /// some time from the start of the blow to the body.
  static double leftOf(Foe o) {
    final v = o.values, to = o.landsIn;
    if (to < 0) return 0;
    final half = (v.strikeEnd - v.strike) / 2;
    return to > 0
        ? to + half / v.rate
        : (v.strike + half - o.striking) / v.rate;
  }

  /// Opens the enemies whose blow has gone past the player.
  void _open() {
    for (var i = _missed.length - 1; i >= 0; i--) {
      final o = _missed[i];
      if (o.alive && o.striking >= 0 && leftOf(o) > 0) continue;
      _missed.removeAt(i);
      if (!o.alive) continue;
      // It stumbles on in the way of its blow.
      final to = o.gait.trunk;
      fight.openings.open(o, values.opens, libm.sin(to), libm.cos(to), 0.5);
    }
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([since, _press, _dx, _dz, _yaw])
    ..int_(count)
    ..boolean(_left)
    ..list(_missed, (o) => w.int_(fight.foes.indexOf(o)));

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    _press = d[1];
    _dx = d[2];
    _dz = d[3];
    _yaw = d[4];
    count = r.int_();
    _left = r.boolean();
    final at = <int>[];
    r.listInto(at, r.int_);
    _missed
      ..clear()
      ..addAll([
        for (final i in at)
          if (i >= 0) fight.foes[i],
      ]);
  }
}

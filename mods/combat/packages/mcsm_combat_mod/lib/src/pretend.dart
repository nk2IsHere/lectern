// What an enemy does while another one attacks. A crowd that only waits looks
// harmless, thus each of them does something every few seconds.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'dice.dart';
import 'impact.dart' show SoundPick;
import 'values.dart';

/// The things that an enemy does without harm.
enum Act {
  none,

  /// Some quick steps along the arc.
  aside,

  /// A step to the player and back.
  lean,

  /// The beginning of a blow or of a shot, which it breaks off out of reach.
  feint,

  /// A voice.
  groan,
}

/// The values of what a kind of enemies pretends.
final class PretendValues {
  PretendValues(ValueMap v)
    : from = v.number('from', 1.5),
      to = v.number('to', 3),
      circles = v.number('circles', 0.45),
      sways = v.number('sways', 0.2),
      aside = v.number('aside', 1.1),
      lean = v.number('lean', 0.6),
      chore = v.text('chore'),
      feint = v.number('feint', 0.3),
      rate = v.number('rate', 0.6),
      away = v.number('away', 2.4),
      voices = SoundPick.list(v, 'voices') {
    v.check();
  }

  /// The seconds between two acts.
  final double from, to;

  /// The speed with which it goes around the player all the time, and the way by
  /// which it comes nearer and goes back meanwhile.
  final double circles, sways;

  /// The ways of the steps to a side and to the player.
  final double aside, lean;

  /// The chore of its attack, of which it plays the first [feint] seconds at the
  /// speed [rate], no nearer to the player than [away].
  final String chore;
  final double feint, rate, away;

  /// The sounds of its voice.
  final List<SoundPick> voices;
}

/// What one enemy pretends now.
final class Pretence {
  Pretence(this.values);
  final PretendValues values;

  Act act = Act.none, _last = Act.none;

  /// The seconds in the act and those until the next one.
  double _time = 0, wait = 1;

  /// How far it is from its place in the crowd, to the side in metres and to the
  /// player.
  double side = 0, near = 0;

  /// The way of its circle, 1 or -1, the seconds until it turns, and the time of
  /// its sway.
  double _way = 1, _turns = 2, _sway = 0, _goal = 0;

  /// The chore of a feint.
  Controller? _chore;

  /// Whether the fight has still to play its chore or its voice.
  bool begins = false;

  /// The least distance to the player in the act that runs, or 0.
  double get keeps => act == Act.feint ? values.away : 0;

  /// Its speed in the act against the usual one.
  double get haste => act == Act.aside || act == Act.lean ? 1.3 : 1;

  // alloc-cold: once per enemy
  void begin(Dice dice) {
    wait = dice.between(0.2, values.to);
    _way = dice.roll() < 0.5 ? -1 : 1;
    _turns = dice.between(1, 4);
    _sway = dice.between(0, 6);
  }

  /// Whether [a] may follow the last one.
  bool may(Act a) => a != _last && (a != Act.feint || values.chore.isNotEmpty);

  // alloc-cold: once per act
  void starts(Act a, Dice dice) {
    act = _last = a;
    _time = 0;
    wait = dice.between(values.from, values.to);
    begins = a == Act.feint || a == Act.groan;
    if (a == Act.aside) {
      _way = side > 0 ? -1 : 1;
      _goal = side + _way * values.aside;
    }
  }

  // alloc-cold: once per feint
  /// The chore [c] of the feint plays.
  void plays(Controller? c) => _chore = c?..timeScale = values.rate;

  // alloc-cold: once per act
  /// Ends the act at once, for its turn or after a hit.
  void stop() {
    _chore?.fadeOut(0.1);
    _chore = null;
    act = Act.none;
    begins = false;
  }

  /// Goes on by [dt] seconds.
  void update(double dt, Dice dice) {
    wait -= dt;
    _time += dt;
    _sway += dt;
    _turns -= dt;
    if (_turns <= 0 || side.abs() > 1.4 && side * _way > 0) {
      _way = side.abs() > 1 ? -side.sign : -_way;
      _turns = dice.between(2, 4);
    }
    side += act == Act.aside
        ? clampDouble(_goal - side, -2.6 * dt, 2.6 * dt)
        : _way * values.circles * dt;
    // alloc: no box in the compiled code
    var to = values.sways * math.sin(_sway * 1.7);
    switch (act) {
      case Act.aside:
        if ((_goal - side).abs() < 0.05 || _time > 1) act = Act.none;
      case Act.lean:
        to += _time < 0.4 ? values.lean : 0.0;
        if (_time > 0.8) act = Act.none;
      case Act.feint:
        to += values.lean;
        final c = _chore;
        if (_time > 1.2 || c != null && c.time >= values.feint) {
          _chore?.fadeOut(0.3);
          _chore = null;
          act = Act.none;
        }
      case Act.groan:
        if (_time > 0.5) act = Act.none;
      case Act.none:
    }
    near += clampDouble(to - near, -2.2 * dt, 2.2 * dt);
  }

  void snapWrite(SnapWriter w) => w
    ..uint(act.index)
    ..uint(_last.index)
    ..doubles([_time, wait, side, near, _way, _turns, _sway, _goal])
    ..ref(_chore);

  void snapRead(SnapReader r) {
    act = Act.values[r.uint()];
    _last = Act.values[r.uint()];
    final d = r.doubles();
    _time = d[0];
    wait = d[1];
    side = d[2];
    near = d[3];
    _way = d[4];
    _turns = d[5];
    _sway = d[6];
    _goal = d[7];
    _chore = r.ref<Controller?>();
  }
}

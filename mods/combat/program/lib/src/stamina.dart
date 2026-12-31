import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'values_fight.dart';

/// The player's stamina in points. It comes back some time after the last use,
/// by the seconds and not by the frames.
final class Stamina {
  Stamina(this.values) : left = values.most;
  final StaminaValues values;

  double left;
  double _since = 9;

  /// Whether all of it was used. It ends as some of it is back.
  bool tired = false;

  double get share => left / values.most;

  /// Whether the last use was a [light] one, after which it comes back slowly at
  /// once.
  bool _light = false;

  /// Uses [points], also less than there are.
  void use(double points, {bool light = false}) {
    if (points <= 0) return;
    left = math.max(0.0, left - points);
    _since = 0;
    _light = light;
    if (left <= 0) tired = true;
  }

  /// Takes [points] without a pause of what comes back, as for an answer to a
  /// blow.
  void take(double points) {
    left = math.max(0.0, left - points);
    if (left <= 0) tired = true;
  }

  /// A use without points, such as the swing of a tired player.
  void hold() {
    _since = 0;
    _light = false;
  }

  /// Goes on by [dt] seconds. While the player [runs] near enemies it costs, and
  /// only a part comes back.
  void update(double dt, {bool runs = false}) {
    if (runs) take(values.sprint * dt);
    _since += dt;
    final whole = clampDouble(_since - values.wait, 0, dt);
    final back = whole + (_light ? values.slow * (dt - whole) : 0.0);
    final speed = values.back * (runs ? values.run : 1.0);
    left = math.min(values.most, left + speed * back);
    if (left >= values.again) tired = false;
  }

  void snapWrite(SnapWriter w) => w
    ..f64(left)
    ..f64(_since)
    ..boolean(_light)
    ..boolean(tired);

  void snapRead(SnapReader r) {
    left = r.f64();
    _since = r.f64();
    _light = r.boolean();
    tired = r.boolean();
  }
}

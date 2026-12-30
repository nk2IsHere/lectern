import 'dart:math' as math;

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

  /// Uses [points], also less than there are.
  void use(double points) {
    if (points <= 0) return;
    left = math.max(0.0, left - points);
    _since = 0;
    if (left <= 0) tired = true;
  }

  /// A use without points, such as the swing of a tired player.
  void hold() => _since = 0;

  void update(double dt) {
    _since += dt;
    final back = math.min(dt, _since - values.wait);
    if (back > 0) left = math.min(values.most, left + values.back * back);
    if (left >= values.again) tired = false;
  }

  void snapWrite(SnapWriter w) => w
    ..f64(left)
    ..f64(_since)
    ..boolean(tired);

  void snapRead(SnapReader r) {
    left = r.f64();
    _since = r.f64();
    tired = r.boolean();
  }
}

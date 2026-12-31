import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

/// The push of a hit. It is fast at first and ends on the ground after a small
/// hop.
final class Push {
  double _x = 0, _z = 0, _time = 0, _length = 0, _hop = 0, _slows = _usual;

  /// The step of this frame and the height over the ground.
  double stepX = 0, stepZ = 0, height = 0;

  bool get on => _time < _length;

  /// The share of a second in which most of the way is done.
  static const _usual = 0.11;

  /// Begins a push over [way] metres along [dx], [dz], a direction of length 1,
  /// in [seconds], with a hop of [hop] metres. A body that [flies] is slower in
  /// the end only by a little.
  void start(
    double dx,
    double dz,
    double way,
    double seconds,
    double hop, {
    bool flies = false,
  }) {
    _slows = flies ? seconds : _usual;
    final all = 1 - libm.exp(-seconds / _slows);
    _x = dx * way / all;
    _z = dz * way / all;
    _time = 0;
    _length = seconds;
    _hop = hop;
  }

  void stop() {
    _time = _length;
    stepX = stepZ = height = 0;
  }

  void update(double dt) {
    if (!on) return stop();
    final from = _done(_time);
    _time += dt;
    if (_time > _length) _time = _length;
    final k = _done(_time) - from, t = _time / _length;
    stepX = _x * k;
    stepZ = _z * k;
    height = 4 * _hop * t * (1 - t);
  }

  /// The share of the way after [t] seconds.
  double _done(double t) => 1 - libm.exp(-t / _slows);

  void snapWrite(SnapWriter w) =>
      w.doubles([_x, _z, _time, _length, _hop, height, _slows, stepX, stepZ]);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _x = d[0];
    _z = d[1];
    _time = d[2];
    _length = d[3];
    _hop = d[4];
    height = d[5];
    _slows = d[6];
    // Others run into the body by the step of the last frame.
    stepX = d[7];
    stepZ = d[8];
  }
}

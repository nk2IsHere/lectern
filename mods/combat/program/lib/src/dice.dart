import 'package:prismarine_snap/prismarine_snap.dart';

/// The chance of a fight. The same seed gives the same numbers on every
/// computer.
final class Dice {
  Dice(int seed) : _state = (seed ^ 0x2545f491) & 0xffffffff | 1;
  int _state;

  /// A number from 0 up to 1.
  double roll() {
    var x = _state;
    x ^= x << 13 & 0xffffffff;
    x ^= x >> 17;
    x ^= x << 5 & 0xffffffff;
    _state = x &= 0xffffffff;
    return x / 0x100000000;
  }

  /// A number from [from] up to [to].
  double between(double from, double to) => from + (to - from) * roll();

  void snapWrite(SnapWriter w) => w.int_(_state);
  void snapRead(SnapReader r) => _state = r.int_();
}

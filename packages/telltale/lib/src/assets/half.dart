import 'dart:math';

/// IEEE 754 binary16 → double.
double halfToDouble(int h) {
  final s = (h >> 15) & 1, e = (h >> 10) & 0x1f, m = h & 0x3ff;
  final double v;
  if (e == 0) {
    v = m * pow(2, -24).toDouble();
  } else if (e == 31) {
    v = m == 0 ? double.infinity : double.nan;
  } else {
    v = (1 + m / 1024) * pow(2, e - 15).toDouble();
  }
  return s == 1 ? -v : v;
}

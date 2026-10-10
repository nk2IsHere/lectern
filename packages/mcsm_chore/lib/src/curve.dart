/// One `KeyframedValue` sample: [tangent] is Telltale's mode (1 stepped, 2 linear,
/// 3 smooth, 4 flat).
class Key<T> {
  const Key(this.time, this.value, this.tangent);
  final double time;
  final T value;
  final int tangent;
}

/// A `KeyframedValue<T>` curve (REPORT-chores §9, GameApp.exe 0x5bd1c0/0x5bd090).
class Curve<T> {
  Curve(List<Key<T>> keys) : keys = List.unmodifiable(keys);
  final List<Key<T>> keys;

  bool get isEmpty => keys.isEmpty;

  /// Index of the last key with time ≤ [t]; −1 before the first key. With equal
  /// times, the later key.
  int indexAt(double t) => _at(t);

  int _at(double t) {
    var lo = 0, hi = keys.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (keys[mid].time <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }

  /// Non-numeric values step: the value of the last key at or before [t]; the
  /// first value before the first key. An empty curve has no value (it
  /// contributes nothing, 0x5bd1d0): check [isEmpty] first.
  T step(double t) {
    final i = _at(t);
    return keys[i < 0 ? 0 : i].value;
  }
}

extension FloatCurve on Curve<double> {
  /// Evaluates a float curve. The value holds before the first and after the last
  /// key. Inside a segment it's Catmull-Rom with one control point per side:
  /// - smooth (3): the neighbouring key's value (the segment's own end value at
  ///   the curve's ends);
  /// - linear (2): `2v0 − v1` (or `2v1 − v0`), which gives the chord slope;
  /// - flat (4): the far end's value, which gives a zero tangent.
  /// A stepped (1) start key holds its value across the segment. A stepped end
  /// key counts as linear on that side (INFERRED).
  ///
  /// An empty curve evaluates to 0 (0x5bd1d0). Bindings match by name only
  /// (0x568c80), so an empty `Time` holds its resource at t = 0 and an empty
  /// `contribution` mutes it.
  double evalFloat(double t) {
    if (keys.isEmpty) return 0;
    final i = _at(t);
    if (i < 0) return keys.first.value;
    if (i >= keys.length - 1) return keys.last.value;
    final k0 = keys[i], k1 = keys[i + 1];
    final span = k1.time - k0.time;
    if (span <= 0) return k1.value;
    final v0 = k0.value, v1 = k1.value;
    if (k0.tangent == 1) return v0;
    final s = (t - k0.time) / span;
    final p0 = switch (k0.tangent) {
      3 => i > 0 ? keys[i - 1].value : v0,
      4 => v1,
      _ => 2 * v0 - v1,
    };
    final p3 = switch (k1.tangent) {
      3 => i + 2 < keys.length ? keys[i + 2].value : v1,
      4 => v0,
      _ => 2 * v1 - v0,
    };
    final s2 = s * s, s3 = s2 * s;
    return 0.5 *
        (2 * v0 +
            (-p0 + v1) * s +
            (2 * p0 - 5 * v0 + 4 * v1 - p3) * s2 +
            (-p0 + 3 * v0 - 3 * v1 + p3) * s3);
  }
}

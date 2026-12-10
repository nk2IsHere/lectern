import 'dart:typed_data';

/// One `KeyframedValue` sample: [tangent] is Telltale's mode (1 stepped, 2 linear,
/// 3 smooth, 4 flat).
class Key<T> {
  const Key(this.time, this.value, this.tangent);
  final double time;
  final T value;
  final int tangent;
}

/// A `KeyframedValue<T>` curve (see formats/telltale/chore-values.md,
/// "Keyframed values").
class Curve<T> {
  Curve(List<Key<T>> keys) : keys = List.unmodifiable(keys);
  final List<Key<T>> keys;

  // A float curve's keys as flat lists, made at its first evaluation
  // ([FloatCurve.evalFloat]; perf: no Key objects or boxed values per read).
  Float64List? _times, _values;
  Int8List? _tangents;

  /// The key times never decrease (and none is NaN).
  bool _sorted = false;

  /// The segment the last evaluation found.
  int _hint = 0;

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
  /// contributes nothing): check [isEmpty] first.
  T step(double t) {
    final i = _at(t);
    return keys[i < 0 ? 0 : i].value;
  }
}

extension FloatCurve on Curve<double> {
  Float64List _flatten() {
    final times = _times = Float64List.fromList([for (final k in keys) k.time]);
    _values = Float64List.fromList([for (final k in keys) k.value]);
    _tangents = Int8List.fromList([for (final k in keys) k.tangent]);
    var sorted = true;
    for (var k = 0; k < times.length; k++) {
      if (times[k].isNaN || (k > 0 && !(times[k - 1] <= times[k]))) {
        sorted = false;
      }
    }
    _sorted = sorted;
    return times;
  }

  /// Evaluates a float curve. The value holds before the first and after the last
  /// key. Inside a segment it's Catmull-Rom with one control point per side:
  /// - smooth (3): the neighbouring key's value (the segment's own end value at
  ///   the curve's ends);
  /// - linear (2): `2v0 − v1` (or `2v1 − v0`), which gives the chord slope;
  /// - flat (4): the far end's value, which gives a zero tangent.
  /// A stepped (1) start key holds its value across the segment. A stepped end
  /// key counts as linear on that side ([INF]).
  ///
  /// An empty curve evaluates to 0, and bindings match by name only, so an
  /// empty `Time` holds its resource at t = 0 and an empty `contribution`
  /// mutes it (see formats/telltale/chore.md, "Runtime basics").
  double evalFloat(double t) {
    final times = _times ?? _flatten();
    final values = _values!;
    final tangents = _tangents!;
    final n = times.length;
    if (n == 0) return 0;
    // [_at]: the last key with time ≤ t, −1 before the first. On keys in
    // time order, past the ends and the segment of the last call are the
    // binary search's answers without it (perf: bindings evaluate their
    // Time/contribution/additive curves every frame); NaN takes the search.
    var i = -1;
    if (_sorted) {
      if (t >= times[n - 1]) return values[n - 1];
      if (t < times[0]) return values[0];
      final h = _hint;
      if (h < n - 1 && times[h] <= t) {
        if (t < times[h + 1]) {
          i = h;
        } else if (h < n - 2 && t < times[h + 2]) {
          // The next segment, where a chore playing on moves to.
          i = _hint = h + 1;
        }
      }
    }
    if (i < 0) {
      var lo = 0, hi = n - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        if (times[mid] <= t) {
          i = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      if (i < 0) return values[0];
      if (i >= n - 1) return values[n - 1];
      _hint = i;
    }
    final t0 = times[i], t1 = times[i + 1];
    final span = t1 - t0;
    final v0 = values[i], v1 = values[i + 1];
    // A key's 1/(next − time) is 0 when the gap is at most 1e-4 s (computed
    // at load), so such a segment holds the earlier key until the next one
    // (see formats/telltale/chore-values.md, "Key gaps of at most 1e-4 s
    // hold") [ORACLE ep104 getOnHorse_20].
    if (span <= keyGapEpsilon) return v0;
    final tan0 = tangents[i];
    if (tan0 == 1) return v0;
    final s = (t - t0) / span;
    final p0 = switch (tan0) {
      3 => i > 0 ? values[i - 1] : v0,
      4 => v1,
      _ => 2 * v0 - v1,
    };
    final p3 = switch (tangents[i + 1]) {
      3 => i + 2 < n ? values[i + 2] : v1,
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

/// The smallest key gap a curve segment interpolates over, the exe's 1e-4
/// constant (float32); a shorter segment holds its first key.
const keyGapEpsilon = 9.999999747378752e-05;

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
/// "Keyframed values"). The keys are kept in flat lists. One [Float64List]
/// holds their times and, when every value is a double, their values after
/// the times. Read the keys by index ([timeAt], [valueAt], [tangentAt]).
class Curve<T> {
  // alloc-cold: a curve's load.
  factory Curve(List<Key<T>> keys) {
    final n = keys.length;
    final typed = keys.every((k) => k.value is double);
    final data = Float64List(typed ? 2 * n : n);
    final tangent = n == 0 ? 0 : keys[0].tangent;
    // A tangent mode that Lua gave may be outside a byte.
    final List<int>? tangents = keys.every((k) => k.tangent == tangent)
        ? null
        : keys.every((k) => k.tangent >= -128 && k.tangent < 128)
        ? Int8List(n)
        : Int64List(n);
    for (var i = 0; i < n; i++) {
      final k = keys[i];
      data[i] = k.time;
      tangents?[i] = k.tangent;
      if (typed) data[n + i] = k.value as double;
    }
    return Curve._(
      data,
      n,
      tangents,
      tangent,
      typed ? null : List<T>.generate(n, (i) => keys[i].value, growable: false),
      _ordered(data, n),
    );
  }

  Curve._(
    this._data,
    this._n,
    this._tangents,
    this._tangent,
    this._objects,
    this._sorted,
  );

  /// The times, then the values when [_objects] is null.
  final Float64List _data;
  final int _n;

  /// The tangent modes, null when every key has [_tangent].
  final List<int>? _tangents;
  final int _tangent;
  final List<T>? _objects;

  /// The key times never decrease (and none is NaN).
  final bool _sorted;

  /// The segment the last evaluation found.
  int _hint = 0;

  static bool _ordered(Float64List times, int n) {
    for (var k = 0; k < n; k++) {
      if (times[k].isNaN || (k > 0 && !(times[k - 1] <= times[k]))) {
        return false;
      }
    }
    return true;
  }

  // alloc-cold: a control's load.
  /// This curve as a `Curve<double>` over the same keys when every value is
  /// a double, else null.
  Curve<double>? asDoubles() {
    if (this is Curve<double>) return this as Curve<double>;
    return _objects != null
        ? null
        : Curve<double>._(_data, _n, _tangents, _tangent, null, _sorted);
  }

  /// The number of keys.
  int get length => _n;

  /// The key times, then the values when every value is a double.
  Float64List get keyData => _data;

  /// The tangent mode of each key, null when every key has [sharedTangent].
  List<int>? get keyTangents => _tangents;

  int get sharedTangent => _tangent;

  /// The key times never decrease and none is NaN.
  bool get sorted => _sorted;

  bool get isEmpty => _n == 0;

  /// Key [i]'s time.
  double timeAt(int i) => _data[i];

  /// Key [i]'s value.
  T valueAt(int i) {
    final o = _objects;
    return o != null ? o[i] : _data[_n + i] as T;
  }

  /// Key [i]'s tangent mode.
  int tangentAt(int i) {
    final t = _tangents;
    return t == null ? _tangent : t[i];
  }

  // alloc-cold: a curve's keys for an edit or a tool.
  /// The keys as [Key] objects, made anew at each call.
  List<Key<T>> get keys => List.unmodifiable([
    for (var i = 0; i < length; i++)
      Key<T>(timeAt(i), valueAt(i), tangentAt(i)),
  ]);

  /// Index of the last key with time ≤ [t]; −1 before the first key. With equal
  /// times, the later key.
  int indexAt(double t) => _at(t);

  int _at(double t) {
    final times = _data;
    var lo = 0, hi = _n - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (times[mid] <= t) {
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
    return valueAt(i < 0 ? 0 : i);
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
  /// key counts as linear on that side ([INF]).
  ///
  /// An empty curve evaluates to 0, and bindings match by name only, so an
  /// empty `Time` holds its resource at t = 0 and an empty `contribution`
  /// mutes it (see formats/telltale/chore.md, "Runtime basics").
  double evalFloat(double t) {
    final d = _data;
    final tangents = _tangents;
    final n = _n;
    if (n == 0) return 0;
    // [_at]: the last key with time ≤ t, −1 before the first. On keys in
    // time order, past the ends and the segment of the last call are the
    // binary search's answers without it (perf: bindings evaluate their
    // Time/contribution/additive curves every frame); NaN takes the search.
    var i = -1;
    if (_sorted) {
      if (t >= d[n - 1]) return d[2 * n - 1];
      if (t < d[0]) return d[n];
      final h = _hint;
      if (h < n - 1 && d[h] <= t) {
        if (t < d[h + 1]) {
          i = h;
        } else if (h < n - 2 && t < d[h + 2]) {
          // The next segment, where a chore playing on moves to.
          i = _hint = h + 1;
        }
      }
    }
    if (i < 0) {
      var lo = 0, hi = n - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        if (d[mid] <= t) {
          i = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      if (i < 0) return d[n];
      if (i >= n - 1) return d[2 * n - 1];
      _hint = i;
    }
    final t0 = d[i], t1 = d[i + 1];
    final span = t1 - t0;
    final v0 = d[n + i], v1 = d[n + i + 1];
    // A key's 1/(next − time) is 0 when the gap is at most 1e-4 s (computed
    // at load), so such a segment holds the earlier key until the next one
    // (see formats/telltale/chore-values.md, "Key gaps of at most 1e-4 s
    // hold") [ORACLE ep104 getOnHorse_20].
    if (span <= keyGapEpsilon) return v0;
    // A float curve's tangent modes count as bytes.
    final tan0 = (tangents == null ? _tangent : tangents[i]).toSigned(8);
    if (tan0 == 1) return v0;
    final s = (t - t0) / span;
    final p0 = switch (tan0) {
      3 => i > 0 ? d[n + i - 1] : v0,
      4 => v1,
      _ => 2 * v0 - v1,
    };
    final p3 = switch ((tangents == null ? _tangent : tangents[i + 1]).toSigned(
      8,
    )) {
      3 => i + 2 < n ? d[n + i + 2] : v1,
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

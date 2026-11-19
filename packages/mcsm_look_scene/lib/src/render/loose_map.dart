/// A cache of GPU objects by key whose entries can be let go once the scene
/// that wanted them closed: a loosened entry is held weakly, so it stays the
/// same object while a live draw holds it (no second copy is ever loaded)
/// and goes with the last draw. Each entry carries the [epoch] it was last
/// asked for in, so what the open scenes asked for since a close stays held.
class LooseMap<K extends Object, V extends Object> {
  final _held = <K, V>{};
  final _loose = <K, WeakReference<V>>{};
  final _asked = <K, int>{};

  /// Bumped at each scene close (RenderHost): entries asked for after it
  /// carry the new value.
  int epoch = 0;

  /// [k]'s value if held, or loosened and still alive (held again).
  V? operator [](K k) {
    final v = _held[k];
    if (v != null) {
      if (_asked[k] != epoch) _asked[k] = epoch;
      return v;
    }
    if (_loose.isEmpty) return null;
    return _revive(k);
  }

  // alloc-cold: a loosened entry asked for again.
  V? _revive(K k) {
    final v = _loose.remove(k)?.target;
    if (v != null) this[k] = v;
    return v;
  }

  void operator []=(K k, V v) {
    _held[k] = v;
    _asked[k] = epoch;
  }

  bool containsKey(K k) => this[k] != null;

  V? remove(K k) {
    _loose.remove(k);
    _asked.remove(k);
    return _held.remove(k);
  }

  int get length => _held.length;

  /// Calls [f] with every entry held, and every loosened one still alive.
  // alloc-cold: a shader's layout change (Assets.dropInput).
  void forEachAlive(void Function(V v) f) {
    _held.values.forEach(f);
    for (final w in _loose.values) {
      if (w.target case final v?) f(v);
    }
  }

  /// Loosens every held entry last asked for before [since] that [keep]
  /// doesn't name, and forgets loosened ones already gone; how many were
  /// loosened.
  // alloc-cold: at a scene close's release.
  int loosen(int since, {bool Function(K k)? keep}) {
    _loose.removeWhere((_, w) => w.target == null);
    var n = 0;
    _held.removeWhere((k, v) {
      if ((_asked[k] ?? 0) >= since || (keep?.call(k) ?? false)) return false;
      _asked.remove(k);
      _loose[k] = WeakReference(v);
      n++;
      return true;
    });
    return n;
  }
}
